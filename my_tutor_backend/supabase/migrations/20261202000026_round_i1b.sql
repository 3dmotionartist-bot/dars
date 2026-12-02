-- Round I1b (2 Dec 2026): pay a waiting booking from the balance, calls only during the lesson,
-- admin pages, small money fixes. Safe to run more than once; deletes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. "Pay from my balance" for a booking / package that is waiting for payment.
--    * only the person who booked; only while it is still waiting (not cancelled, expired,
--      or with a receipt being checked) and the lesson time has not passed;
--    * enough balance → paid in full and confirmed now;
--      not enough → the whole balance is used and the transfer amount drops to the rest;
--    * sent twice at the same moment → the second call waits for the first (row lock + the
--      same wallet lock book_lesson uses) and then finds it paid / the balance used, so money
--      is never taken twice.
--    A full balance payment leaves the payment row at 0 (paid, method wallet) so refunds and
--    revenue count the money once — from the wallet line, as book_lesson does.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function pay_pending_from_wallet(p_payment uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u uuid := me(); pay payments%rowtype; tutor uuid; st text; starts timestamptz; num int;
  bal numeric; use_wallet numeric; rest numeric;
begin
  if u is null then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into pay from payments where id = p_payment for update;         -- same order as confirm_payment
  if pay.id is null or pay.user_id <> u or pay.purpose <> 'booking' then raise exception 'Payment not found'; end if;
  perform pg_advisory_xact_lock(1, hashtext(u::text));                      -- my wallet
  if pay.status = 'paid' then
    return jsonb_build_object('payment_id', pay.id, 'paid', true, 'wallet_used', 0, 'amount_due', 0, 'already', true);
  end if;
  if pay.status = 'under_review' then raise exception 'Your transfer receipt is being checked. Wait for the answer before paying another way.'; end if;
  if pay.status <> 'pending' then raise exception 'This booking is no longer waiting for payment'; end if;

  if pay.lesson_id is not null then
    select status::text, tutor_id, starts_at, number into st, tutor, starts, num from lessons where id = pay.lesson_id for update;
  else
    select status::text, tutor_id, null, null into st, tutor, starts, num from packages where id = pay.package_id for update;
  end if;
  if st is distinct from 'pending_payment' then raise exception 'This booking is no longer waiting for payment'; end if;
  if starts is not null and starts <= now() then raise exception 'This lesson time has passed'; end if;

  bal := greatest(wallet_balance(u), 0);
  if bal <= 0 then raise exception 'Your Dars balance is empty'; end if;
  use_wallet := least(bal, pay.amount);
  rest := pay.amount - use_wallet;

  insert into wallet_transactions (user_id, amount, kind, lesson_id, package_id, payment_id, note)
  values (u, -use_wallet, 'booking', pay.lesson_id, pay.package_id, pay.id,
          case when num is not null then 'Lesson #' || num else 'Package ' || pay.package_id end || ' paid from balance');

  if rest > 0 then
    update payments set amount = rest where id = pay.id;
    return jsonb_build_object('payment_id', pay.id, 'paid', false, 'wallet_used', use_wallet, 'amount_due', rest);
  end if;

  update payments set amount = 0, status = 'paid', paid_at = now(), method = 'wallet', provider = 'wallet',
         fail_reason = null where id = pay.id;
  if pay.lesson_id is not null then
    update lessons set status = 'confirmed' where id = pay.lesson_id;
    perform ensure_conversation(u, tutor);
    perform push_notification(tutor, 'New lesson booked', 'Lesson #' || num || ' was booked and paid.',
      jsonb_build_object('lesson_id', pay.lesson_id));
  else
    update packages set status = 'active' where id = pay.package_id;
    perform ensure_conversation(u, tutor);
    perform push_notification(tutor, 'New package purchased', 'A student paid for a package.',
      jsonb_build_object('package_id', pay.package_id));
  end if;
  return jsonb_build_object('payment_id', pay.id, 'paid', true, 'wallet_used', use_wallet, 'amount_due', 0);
end $$;
revoke execute on function pay_pending_from_wallet(uuid) from public, anon;
grant execute on function pay_pending_from_wallet(uuid) to authenticated;

insert into server_texts (id, pattern, ar) values
  (1104, 'Your transfer receipt is being checked\. Wait for the answer before paying another way\.',
         'إيصال التحويل قيد المراجعة. انتظر الرد قبل الدفع بطريقة أخرى.'),
  (1105, 'This booking is no longer waiting for payment', 'هذا الحجز لم يعد بانتظار الدفع'),
  (1106, 'This lesson time has passed', 'انتهى موعد هذا الدرس'),
  (1107, 'Your Dars balance is empty', 'رصيدك في درس فارغ'),
  (1108, 'Lesson #(.+) was booked and paid\.', 'تم حجز الدرس رقم \1 ودفعه.'),
  (1109, 'A student paid for a package\.', 'دفع طالب ثمن باقة.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. (1.2) Calls in a chat only while a booked lesson between those two people is running
--    (start → end + grace). The admin can switch calls back on for any time (audited by
--    admin_set_setting). The server refuses a call message outside that time, so old app
--    versions follow the rule too.
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('chat_calls_anytime', 'false'), ('chat_call_grace_minutes', '10')
on conflict (key) do nothing;

-- The rule itself, for any two people in a chat (used by the trigger and by the app).
create or replace function chat_call_window(p_conversation uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c conversations%rowtype; anytime boolean; grace int; cur record; nxt timestamptz;
begin
  select * into c from conversations where id = p_conversation;
  if c.id is null then return jsonb_build_object('allowed', false); end if;
  anytime := coalesce((select (value #>> '{}')::boolean from app_settings where key = 'chat_calls_anytime'), false);
  grace := coalesce(setting_num('chat_call_grace_minutes')::int, 10);
  -- lessons of the chat's student, or of a student account linked to this parent
  select l.id, l.starts_at + make_interval(mins => l.duration_min) as ends_at into cur
  from lessons l
  where l.tutor_id = c.tutor_id
    and (l.student_id = c.student_id
         or l.student_id in (select pl.student_id from parent_links pl where pl.parent_id = c.student_id and pl.status = 'approved'))
    and l.status in ('confirmed', 'delivered')
    and l.starts_at <= now() and now() < l.starts_at + make_interval(mins => l.duration_min + grace)
  order by l.starts_at desc limit 1;
  select min(l.starts_at) into nxt
  from lessons l
  where l.tutor_id = c.tutor_id
    and (l.student_id = c.student_id
         or l.student_id in (select pl.student_id from parent_links pl where pl.parent_id = c.student_id and pl.status = 'approved'))
    and l.status = 'confirmed' and l.starts_at > now();
  return jsonb_build_object(
    'allowed', anytime or cur.id is not null,
    'anytime', anytime,
    'lesson_id', cur.id,
    'ends_at', cur.ends_at,
    'grace_minutes', grace,
    'next_starts_at', nxt);
end $$;
revoke execute on function chat_call_window(uuid) from public, anon, authenticated;

-- For the app: only the two people of the chat may ask.
create or replace function chat_call_allowed(p_conversation uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := me();
begin
  if not exists (select 1 from conversations where id = p_conversation and u in (student_id, tutor_id)) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  return chat_call_window(p_conversation);
end $$;
revoke execute on function chat_call_allowed(uuid) from public, anon;
grant execute on function chat_call_allowed(uuid) to authenticated;

create or replace function guard_chat_call() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'call' and new.sender_id is not null
     and not coalesce((chat_call_window(new.conversation_id) ->> 'allowed')::boolean, false) then
    raise exception 'Calls are available during your lesson time only.';
  end if;
  return new;
end $$;
drop trigger if exists messages_call_time on messages;
create trigger messages_call_time before insert on messages for each row execute function guard_chat_call();

insert into server_texts (id, pattern, ar) values
  (1110, 'Calls are available during your lesson time only\.', 'المكالمات متاحة في وقت درسك فقط.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;

-- Who changed a setting and when (the dashboard shows it under "Calls in chat").
create or replace function admin_setting_history(p_key text, p_limit int default 5)
returns table (changed_at timestamptz, changed_by text, value jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return query
    select a.created_at, coalesce(p.full_name, 'system'), a.data -> 'value'
    from audit_log a left join profiles p on p.id = a.actor_id
    where a.action = 'setting' and a.target = p_key
    order by a.created_at desc limit least(greatest(coalesce(p_limit, 5), 1), 50);
end $$;
revoke execute on function admin_setting_history(text, int) from public, anon;
grant execute on function admin_setting_history(text, int) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. (1.5) Admin → Students stayed empty. Second cause (live console, 2 Dec):
--    "permission denied for function wallet_balance". admin_account_deletions is an invoker view
--    that calls wallet_balance(), which signed-in users may not run; it fails only when a deletion
--    is waiting (so it passed on an empty copy), and one failing list emptied the whole page.
--    The balance now comes from an admin-only helper; the dashboard loads each panel on its own.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_wallet_balance(p_user uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select case when is_admin() then wallet_balance(p_user) end;
$$;
revoke execute on function admin_wallet_balance(uuid) from public, anon;
grant execute on function admin_wallet_balance(uuid) to authenticated;

create or replace view admin_account_deletions with (security_invoker = true) as
select d.*, p.full_name, p.role, p.phone, p.email,
       admin_wallet_balance(d.user_id) as balance,
       (select count(*) from lessons l where d.user_id in (l.student_id, l.tutor_id) and l.status in ('confirmed', 'pending_payment') and l.starts_at > now()) as upcoming_lessons,
       (select count(*) from payouts po where po.tutor_id = d.user_id and po.status in ('requested', 'approved')) as open_payouts
from account_deletions d join profiles p on p.id = d.user_id;
grant select on admin_account_deletions to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. (1.7) Small fixes from 1 Dec.
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('free_cancel_minutes', '10'), ('allow_admin_booking', 'false')
on conflict (key) do nothing;

-- 4a. Free cancel right after booking: for the first free_cancel_minutes after a booking the student may
--     cancel with a full refund, even inside the tutor's notice period (lesson #12) — unless the lesson
--     itself starts within those minutes. Otherwise unchanged.
create or replace function cancel_lesson(p_lesson uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u uuid := me(); l lessons%rowtype; hrs int; refunded numeric := 0; late boolean := false; fresh boolean;
  free_min int := coalesce(setting_num('free_cancel_minutes')::int, 10);
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or u not in (l.student_id, l.tutor_id) then raise exception 'Lesson not found'; end if;
  if l.status not in ('pending_payment', 'confirmed') then raise exception 'This lesson can no longer be cancelled'; end if;

  select cancel_hours into hrs from tutor_profiles where user_id = l.tutor_id;
  fresh := free_min > 0 and now() <= l.created_at + make_interval(mins => free_min)
           and l.starts_at > l.created_at + make_interval(mins => free_min);
  late := (u = l.student_id and l.status = 'confirmed' and now() > l.starts_at - make_interval(hours => hrs) and not fresh);

  if late then
    perform credit_tutor_internal(l.id);
  else
    refunded := refund_lesson_internal(l.id, 'Cancelled lesson #' || l.number);
  end if;
  update payments set status = 'failed' where lesson_id = l.id and status in ('pending', 'under_review');
  update lessons set status = 'cancelled', cancelled_by = u, cancel_reason = p_reason where id = l.id;

  perform push_notification(case when u = l.student_id then l.tutor_id else l.student_id end,
    'Lesson cancelled', 'Lesson #' || l.number || ' was cancelled.', jsonb_build_object('lesson_id', l.id));
  return jsonb_build_object('refunded', refunded, 'late_cancellation', late, 'free_after_booking', fresh and not late);
end $$;

-- 4b. Admin accounts do not book lessons or buy packages (owner's decision, 1 Dec), unless the
--     "allow_admin_booking" setting is switched on for testing. Checked on every way a lesson is made.
create or replace function guard_admin_booking() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from profiles where id = new.student_id and role = 'admin')
     and not coalesce((select (value #>> '{}')::boolean from app_settings where key = 'allow_admin_booking'), false) then
    raise exception 'Admin accounts cannot book lessons. Use a student account.';
  end if;
  return new;
end $$;
drop trigger if exists lessons_admin_booking on lessons;
create trigger lessons_admin_booking before insert on lessons for each row execute function guard_admin_booking();
drop trigger if exists packages_admin_booking on packages;
create trigger packages_admin_booking before insert on packages for each row execute function guard_admin_booking();

insert into server_texts (id, pattern, ar) values
  (1111, 'Admin accounts cannot book lessons\. Use a student account\.', 'حسابات الإدارة لا تحجز دروساً. استخدم حساب طالب.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
