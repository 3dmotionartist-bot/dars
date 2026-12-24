-- 24 Dec 2026: fix round (money bugs from the dars-test server review + group lesson / weekly report findings).
-- 1. Group lesson cancelled after a student's late seat-cancel: that student gets a full refund and the tutor's
--    earning for the seat is taken back (the tutor's notice "everyone is refunded" is now true).
-- 2. Invite reward taken back when the friend's lesson is refunded after a dispute (disputed -> cancelled), not only
--    delivered -> cancelled.
-- 3. No balance below zero: the premium charge waits for the tutor's wallet lock (a payout at the same moment can no
--    longer pass too), and an invite reward take-back never takes more than the inviter's spendable balance
--    (the shortfall is written on the redemption and in the audit log).
-- 4. After a fully refunded discounted lesson the friend may use the invite discount again (the lesson never
--    happened): the redemption goes back to 'waiting'.
-- 6. Group seat: when part of the price must be paid by transfer and no transfer account is set up, the booking is
--    refused ("Payment is not available right now") and no seat is held.
-- 8. Weekly parent report: one per parent per week (the week starts Friday, Damascus time), and a delivered
--    in-person lesson counts as attended (it has no call data).
-- Old app builds keep working: no function signature changes.

-- 1 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
create or replace function group_cancel_internal(p_group uuid, p_why text, p_by uuid, p_reason text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record; amt numeric; n int := 0; had_paid boolean := false; paid_n int; earned numeric;
        en text; ar text;
begin
  select * into g from group_lessons where id = p_group for update;
  if g.id is null or g.status not in ('open', 'confirmed') then return 0; end if;
  paid_n := group_seats_paid(g.id);
  perform set_config('dars.group_op', '1', true);
  for s in select * from lessons where group_id = g.id and status in ('pending_payment', 'confirmed') for update loop
    amt := refund_lesson_internal(s.id, 'Group lesson #' || g.number || ' cancelled');
    update payments set status = 'failed' where lesson_id = s.id and status in ('pending', 'under_review');
    update lessons set status = 'cancelled', cancelled_by = p_by, awaiting_tutor = false,
           cancel_reason = coalesce(p_reason, case p_why when 'not_enough' then 'Not enough students booked' else 'Group lesson cancelled' end),
           tutor_cancelled = (p_why = 'tutor' and s.status = 'confirmed')
     where id = s.id;
    if s.status = 'confirmed' then had_paid := true; end if;
    en := case p_why when 'not_enough' then 'Group lesson #' || g.number || ' did not get enough students, so it is cancelled.'
                     when 'admin' then 'Dars cancelled group lesson #' || g.number || '.'
                     else 'The tutor cancelled group lesson #' || g.number || '.' end
          || case when amt > 0 then ' ' || money_text(amt, false) || ' is back in your Dars balance.' else '' end;
    ar := case p_why when 'not_enough' then 'لم يكتمل عدد الطلاب في الدرس الجماعي رقم ' || g.number || '، فأُلغي.'
                     when 'admin' then 'ألغى فريق درس الدرسَ الجماعي رقم ' || g.number || '.'
                     else 'ألغى المعلّم الدرس الجماعي رقم ' || g.number || '.' end
          || case when amt > 0 then ' عاد المبلغ كاملاً (' || money_text(amt, true) || ') إلى رصيدك في درس.' else '' end;
    perform push_notification(s.student_id, 'Group lesson cancelled', en,
      jsonb_build_object('type', 'group_cancelled', 'group_id', g.id, 'lesson_id', s.id, 'refunded', amt, 'wallet', amt > 0,
                         'title_ar', 'أُلغي الدرس الجماعي', 'body_ar', ar));
    n := n + 1;
  end loop;
  -- 24 Dec: seats cancelled late (paid, kept as the tutor's earning) are refunded in full too, since the lesson never
  -- happened, and the tutor's earning for them is taken back.
  for s in select * from lessons l where l.group_id = g.id and l.status = 'cancelled'
             and exists (select 1 from wallet_transactions w where w.lesson_id = l.id and w.kind = 'earning')
             and not exists (select 1 from wallet_transactions w where w.lesson_id = l.id and w.kind = 'refund')
           for update loop
    perform pg_advisory_xact_lock(1, hashtext(g.tutor_id::text));      -- the tutor's wallet
    amt := refund_lesson_internal(s.id, 'Group lesson #' || g.number || ' cancelled');
    select coalesce(sum(amount), 0) into earned from wallet_transactions
     where lesson_id = s.id and user_id = g.tutor_id and kind in ('earning', 'adjustment');
    if earned > 0 then
      insert into wallet_transactions (user_id, amount, kind, lesson_id, note)
      values (g.tutor_id, -earned, 'adjustment', s.id, 'Earning reversed: group lesson #' || g.number || ' cancelled');
    end if;
    if amt > 0 then
      perform push_notification(s.student_id, 'Group lesson cancelled',
        'Group lesson #' || g.number || ' is cancelled. ' || money_text(amt, false) || ' is back in your Dars balance.',
        jsonb_build_object('type', 'group_cancelled', 'group_id', g.id, 'lesson_id', s.id, 'refunded', amt, 'wallet', true,
                           'title_ar', 'أُلغي الدرس الجماعي',
                           'body_ar', 'أُلغي الدرس الجماعي رقم ' || g.number || '. عاد المبلغ كاملاً (' || money_text(amt, true) || ') إلى رصيدك في درس.'));
    end if;
  end loop;
  update group_lessons set status = 'cancelled', cancelled_at = now(), cancelled_by = p_by,
         cancel_reason = coalesce(p_reason, case p_why when 'not_enough' then 'Not enough students booked' end)
   where id = g.id;
  if p_why <> 'tutor' then
    perform push_notification(g.tutor_id, 'Group lesson cancelled',
      case when p_why = 'not_enough'
           then 'Group lesson #' || g.number || ' had ' || case when paid_n = 1 then '1 paid student' else paid_n || ' paid students' end || ' and needed ' || g.min_students || ' students, so it is cancelled and everyone is refunded.'
           else 'Dars cancelled group lesson #' || g.number || '.' end,
      jsonb_build_object('type', 'group_cancelled', 'group_id', g.id, 'title_ar', 'أُلغي الدرس الجماعي',
        'body_ar', case when p_why = 'not_enough'
                        then 'لم يبلغ الدرس الجماعي رقم ' || g.number || ' الحدّ الأدنى (' || g.min_students || ' طلاب)، فأُلغي وأُعيد المبلغ للجميع.'
                        else 'ألغى فريق درس الدرسَ الجماعي رقم ' || g.number || '.' end));
  end if;
  if had_paid and p_why = 'tutor' then perform refresh_tutor_stats(g.tutor_id); end if;
  perform set_config('dars.group_op', '', true);
  return n;
end $$;
revoke execute on function group_cancel_internal(uuid, text, uuid, text) from public, anon, authenticated;

-- 6 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
create or replace function book_group_seat(p_group uuid, p_use_wallet boolean default true, p_method payment_method default 'card')
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  u uuid := me(); g group_lessons%rowtype; own text;
  price numeric; comm numeric; use_wallet numeric := 0; due numeric;
  l uuid; pay uuid; st lesson_status; mx int := coalesce(setting_num('max_unpaid_bookings')::int, 2);
begin
  if not group_lessons_on() then raise exception 'Group lessons are not available yet'; end if;
  perform pg_advisory_xact_lock(1, hashtext(u::text));            -- my wallet
  select * into g from group_lessons where id = p_group for update;
  if g.id is null then raise exception 'Group lesson not found'; end if;
  if u = g.tutor_id then raise exception 'You cannot book yourself'; end if;
  if g.status not in ('open', 'confirmed') or now() >= g.starts_at or (g.status = 'open' and now() >= g.cutoff_at) then
    raise exception 'This group lesson is closed for booking';
  end if;
  perform assert_bookable_tutor(g.tutor_id);
  if exists (select 1 from lessons where group_id = g.id and student_id = u and status in ('pending_payment', 'confirmed')) then
    raise exception 'You already have a seat in this group lesson';
  end if;
  if group_seats_taken(g.id) >= g.capacity then raise exception 'This group lesson is full'; end if;
  select level_id into own from profiles where id = u;
  if g.level_id is not null and own is not null and own <> g.level_id then
    raise exception 'This group lesson is for another study level';
  end if;

  price := g.price;
  comm  := round(price * commission_for(g.tutor_id), 2);
  if p_use_wallet then use_wallet := least(greatest(wallet_balance(u), 0), price); end if;
  due := price - use_wallet;
  if due > 0 and unpaid_bookings_of(u) >= mx then
    raise exception 'You already have % bookings waiting for payment. Pay for them or cancel one before booking again.', mx;
  end if;
  -- 24 Dec (B.3): the rest is paid by transfer; with no account to pay to, refuse before a seat is held
  if due > 0 and (p_method::text not in ('sham_cash', 'syriatel_cash', 'mtn_cash', 'bank_transfer')
                  or coalesce(pay_to_account(p_method), '') = '') then
    raise exception 'Payment is not available right now';
  end if;
  st := case when due = 0 then 'confirmed' else 'pending_payment' end;

  insert into lessons (student_id, tutor_id, subject_id, level_id, starts_at, duration_min, mode, status, price, commission, group_id)
  values (u, g.tutor_id, g.subject_id, own, g.starts_at, g.duration_min, 'online', st, price, comm, g.id)
  returning id into l;
  if use_wallet > 0 then
    insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (u, -use_wallet, 'booking', l, 'Group lesson seat');
  end if;
  if due > 0 then
    insert into payments (user_id, lesson_id, amount, method) values (u, l, due, p_method) returning id into pay;
  else
    perform ensure_conversation(u, g.tutor_id);
    perform push_notification(g.tutor_id, 'New student in a group lesson',
      'A student booked a seat in group lesson #' || g.number || ' (' || group_seats_paid(g.id) || ' of ' || g.capacity || ' paid).',
      jsonb_build_object('type', 'group_seat', 'group_id', g.id, 'title_ar', 'طالب جديد في درس جماعي',
        'body_ar', 'حجز طالب مقعداً في الدرس الجماعي رقم ' || g.number || ' (' || group_seats_paid(g.id) || ' من ' || g.capacity || ' مدفوع).'));
  end if;
  return jsonb_build_object('lesson_id', l, 'group_id', g.id, 'status', st, 'price', price, 'wallet_used', use_wallet,
                            'amount_due', due, 'payment_id', pay);
end $$;
revoke execute on function book_group_seat(uuid, boolean, payment_method) from public, anon;
grant execute on function book_group_seat(uuid, boolean, payment_method) to authenticated;

-- 3a ─────────────────────────────────────────────────────────────────────────────────────────────────────────
create or replace function premium_charge_locked(p_tutor uuid, p_start timestamptz, p_now timestamptz) returns text
language plpgsql volatile security definer set search_path = public as $$
declare price numeric := premium_price(); pend timestamptz; day date := (p_now at time zone 'Asia/Damascus')::date; tx bigint;
begin
  if not premium_charges_on() then return 'off'; end if;
  perform pg_advisory_xact_lock(1, hashtext(p_tutor::text));        -- 24 Dec: the tutor's wallet (same lock as payouts)
  pend := p_start + make_interval(days => premium_period_days());
  if exists (select 1 from premium_charges where tutor_id = p_tutor and (charge_day = day or period_start = p_start)) then
    return 'already';
  end if;
  if price <= 0 then
    update premium_subscriptions set status = 'active', current_period_start = p_start, current_period_end = pend,
           grace_until = null, granted_by = null, ended_reason = null, short_notified_at = null, updated_at = p_now
     where tutor_id = p_tutor;
    return 'free';
  end if;
  -- the money the tutor can spend or withdraw now (held earnings excluded)
  if wallet_balance(p_tutor) < price then return 'short'; end if;
  insert into wallet_transactions (user_id, amount, kind, note)
  values (p_tutor, -price, 'premium'::wallet_kind, 'Premium plan') returning id into tx;
  insert into premium_charges (tutor_id, amount, period_start, period_end, charge_day, wallet_tx_id)
  values (p_tutor, price, p_start, pend, day, tx);
  update premium_subscriptions set status = 'active', current_period_start = p_start, current_period_end = pend,
         grace_until = null, granted_by = null, ended_reason = null, short_notified_at = null, updated_at = p_now
   where tutor_id = p_tutor;
  return 'charged';
end $$;
revoke execute on function premium_charge_locked(uuid, timestamptz, timestamptz) from public, anon, authenticated;

-- 2 / 3b / 4 ──────────────────────────────────────────────────────────────────────────────────────────────────
alter table invite_redemptions add column if not exists reward_short numeric(14,6);   -- what could not be taken back

-- A rewarded lesson that is refunded later: the reward is taken back, never below the inviter's spendable balance.
-- p_full_refund: the friend got all the money back, so the discount may be used again on another booking.
create or replace function invite_reverse_internal(p_lesson uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare r invite_redemptions%rowtype; take numeric; short numeric; full_refund boolean;
begin
  select * into r from invite_redemptions where lesson_id = p_lesson for update;
  if r.id is null then return; end if;
  -- refund_lesson_internal always returns everything that was paid (same rule as invite_discount_for)
  full_refund := exists (select 1 from wallet_transactions where lesson_id = p_lesson and kind = 'refund');
  if r.status = 'rewarded' and coalesce(r.reward, 0) > 0 then
    perform pg_advisory_xact_lock(1, hashtext(r.inviter_id::text));   -- the inviter's wallet (same lock as payouts)
    take := least(r.reward, greatest(wallet_balance(r.inviter_id), 0));
    short := r.reward - take;
    if take > 0 then
      insert into wallet_transactions (user_id, amount, kind, note)
      values (r.inviter_id, -take, 'referral', 'Invite reward taken back: the friend''s lesson was refunded');
    end if;
    update invite_redemptions
       set status = case when full_refund then 'waiting' else 'reversed' end, reversed_at = now(),
           lesson_id = case when full_refund then null else lesson_id end,
           reward_short = nullif(short, 0),
           flags = case when short > 0 then (select array_agg(distinct x) from unnest(flags || '{take_back_short}'::text[]) x) else flags end
     where id = r.id;
    if short > 0 then
      perform audit('invite_take_back_short', r.id::text,
                    jsonb_build_object('inviter', r.inviter_id, 'lesson', p_lesson, 'reward', r.reward, 'taken', take, 'short', short));
    end if;
  elsif r.status in ('discounted', 'no_reward') then
    update invite_redemptions
       set status = case when full_refund then 'waiting' else 'reversed' end, reversed_at = now(),
           lesson_id = case when full_refund then null else lesson_id end
     where id = r.id;
  end if;
end $$;
revoke execute on function invite_reverse_internal(uuid) from public, anon, authenticated;

create or replace function lessons_invite_status() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.invite_discount <= 0 then return null; end if;
  if new.status = 'delivered' and old.status is distinct from 'delivered' then
    perform invite_reward_internal(new.id);
  elsif new.status = 'cancelled' and old.status in ('delivered', 'disputed', 'no_show') then   -- 24 Dec: + after a dispute
    perform invite_reverse_internal(new.id);
  elsif new.status = 'cancelled' and old.status in ('pending_payment', 'confirmed') then
    -- cancelled before the lesson: money returned (or never paid) → the discount waits for the next booking;
    -- cancelled late (paid, not refunded) → the discount is used and there is no reward
    update invite_redemptions
       set status = case when lesson_paid_amount(new.id) > 0
                          and not exists (select 1 from wallet_transactions where lesson_id = new.id and kind = 'refund')
                         then 'no_reward' else 'waiting' end,
           flags = case when lesson_paid_amount(new.id) > 0
                          and not exists (select 1 from wallet_transactions where lesson_id = new.id and kind = 'refund')
                        then (select array_agg(distinct x) from unnest(flags || '{cancelled_late}'::text[]) x) else flags end
     where lesson_id = new.id and status = 'discounted';
  end if;
  return null;
end $$;
revoke execute on function lessons_invite_status() from public, anon, authenticated;

-- 8 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
create or replace function build_weekly_parent_reports(p_now timestamptz default now()) returns int
language plpgsql volatile security definer set search_path = public as $$
declare par record; d jsonb; rid uuid; n int := 0; wk date := (p_now at time zone 'Asia/Damascus')::date
          - ((extract(isodow from (p_now at time zone 'Asia/Damascus'))::int - 5 + 7) % 7);   -- 24 Dec: the week's Friday
        lessons_n int; next_n int; who_ar text; who_en text; mail_on boolean := emails_on(); sent boolean;
begin
  for par in
    select distinct x.parent_id, coalesce(np.weekly_report, true) as push_on,
           mail_on and coalesce(np.email_weekly, true) as mail_want
    from (
      select parent_id from parent_links where status = 'approved' and parent_id is not null
      union select parent_id from child_profiles
    ) x
    join profiles p on p.id = x.parent_id and p.status = 'active'
    left join notification_prefs np on np.user_id = x.parent_id
    where coalesce(np.weekly_report, true) or (mail_on and coalesce(np.email_weekly, true))
  loop
    d := weekly_report_data(par.parent_id, p_now);
    if jsonb_array_length(d->'children') = 0 then continue; end if;
    rid := null;
    insert into weekly_reports (parent_id, week_end, data) values (par.parent_id, wk, d)
    on conflict (parent_id, week_end) do nothing returning id into rid;
    if rid is null then continue; end if; -- already sent this Friday
    sent := false;
    if par.push_on then
      select coalesce(sum(jsonb_array_length(c->'past')), 0), coalesce(sum(jsonb_array_length(c->'next')), 0),
             string_agg(c->>'name', '، '), string_agg(c->>'name', ', ')
        into lessons_n, next_n, who_ar, who_en
      from jsonb_array_elements(d->'children') c;
      perform push_notification(par.parent_id, 'Weekly report',
        'Your week on Dars (' || who_en || '): ' || lessons_n || ' lesson(s) in the last 7 days, ' || next_n || ' coming. Tap to read the report.',
        jsonb_build_object('type', 'weekly_report', 'report_id', rid, 'title_ar', 'التقرير الأسبوعي',
          'body_ar', 'أسبوعكم في درس (' || who_ar || '): ' || lessons_n || ' درس في آخر 7 أيام، و' || next_n || ' قادم. اضغط لقراءة التقرير.'));
      sent := true;
    end if;
    if par.mail_want and queue_email(par.parent_id, 'weekly', 'تقرير الأسبوع في درس | Your week on Dars', weekly_report_email_text(d)) then
      sent := true;
    end if;
    if sent then n := n + 1; end if;
  end loop;
  return n;
end $$;
revoke execute on function build_weekly_parent_reports(timestamptz) from public, anon, authenticated;

create or replace function weekly_report_data(p_parent uuid, p_now timestamptz default now()) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare kids jsonb := '[]'; k record; past jsonb; nxt jsonb; hw jsonb; n_past int; n_att int;
begin
  for k in
    select pl.student_id as student, null::uuid as child, p.full_name as name
    from parent_links pl join profiles p on p.id = pl.student_id
    where pl.parent_id = p_parent and pl.status = 'approved' and p.status <> 'deleted'
    union all
    select p_parent, c.id, c.full_name from child_profiles c where c.parent_id = p_parent
    order by 3
  loop
    select coalesce(jsonb_agg(jsonb_build_object(
             'number', l.number, 'starts_at', l.starts_at, 'minutes', l.duration_min, 'status', l.status,
             'subject_ar', s.name_ar, 'subject_en', s.name_en, 'tutor', t.full_name,
             'attended', case when l.status in ('delivered', 'no_show') or l.starts_at + make_interval(mins => l.duration_min) < p_now
                              then (case when l.mode = 'in_person' then l.status = 'delivered' else student_attended(l.id) end) end,
             'summary', nullif(left(coalesce(l.summary, ''), 600), ''))
             order by l.starts_at), '[]'),
           count(*), count(*) filter (where (case when l.mode = 'in_person' then l.status = 'delivered' else student_attended(l.id) end))
      into past, n_past, n_att
    from lessons l left join subjects s on s.id = l.subject_id join profiles t on t.id = l.tutor_id
    where l.student_id = k.student and l.child_id is not distinct from k.child
      and l.status in ('confirmed', 'delivered', 'no_show', 'disputed')
      and l.starts_at >= p_now - interval '7 days' and l.starts_at < p_now;

    select coalesce(jsonb_agg(jsonb_build_object(
             'number', l.number, 'starts_at', l.starts_at, 'minutes', l.duration_min,
             'subject_ar', s.name_ar, 'subject_en', s.name_en, 'tutor', t.full_name) order by l.starts_at), '[]')
      into nxt
    from lessons l left join subjects s on s.id = l.subject_id join profiles t on t.id = l.tutor_id
    where l.student_id = k.student and l.child_id is not distinct from k.child
      and l.status = 'confirmed' and l.starts_at >= p_now and l.starts_at < p_now + interval '7 days';

    select coalesce(jsonb_agg(jsonb_build_object(
             'title', h.title, 'due_at', h.due_at, 'tutor', t.full_name,
             'status', case when h.reviewed_at is not null then 'reviewed'
                            when h.answered_at is not null then 'answered'
                            when h.due_at is not null and h.due_at < p_now then 'late'
                            else 'waiting' end) order by coalesce(h.due_at, h.created_at)), '[]')
      into hw
    from homework h join profiles t on t.id = h.tutor_id
    where h.cancelled_at is null
      and (case when k.child is null then h.student_id = k.student
                else h.lesson_id in (select id from lessons where student_id = k.student and child_id = k.child) end)
      and (h.created_at >= p_now - interval '7 days'
           or (h.due_at >= p_now - interval '7 days' and h.due_at < p_now + interval '7 days')
           or (h.answered_at >= p_now - interval '7 days') or (h.reviewed_at >= p_now - interval '7 days'));

    if jsonb_array_length(past) + jsonb_array_length(nxt) + jsonb_array_length(hw) > 0 then
      kids := kids || jsonb_build_array(jsonb_build_object('name', k.name, 'student_id', k.student, 'child_id', k.child,
        'past', past, 'next', nxt, 'homework', hw, 'lessons_done', n_past, 'attended', n_att));
    end if;
  end loop;
  return jsonb_build_object('from', p_now - interval '7 days', 'to', p_now + interval '7 days', 'children', kids);
end $$;
revoke execute on function weekly_report_data(uuid, timestamptz) from public, anon, authenticated;

insert into server_texts (id, pattern, ar) values
  (2826, 'Payment is not available right now', 'الدفع غير متاح حالياً، فلم يُحجز المقعد')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
