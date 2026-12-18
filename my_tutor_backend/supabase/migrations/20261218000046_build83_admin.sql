-- Build 83 test (17 Dec 2026): admin dashboard fixes.
--   10.2 Settings: one call returns the last change (who, when, value) of every setting, so the page can show
--        "Last change: name · time" under each one (it showed it for three settings only).
--   3.5  The payment deadline field edited pending_payment_hours (it only closes credit top-ups that never got a
--        receipt); unpaid bookings are released after unpaid_hold_hours. The dashboard now edits both, each with its
--        own label. Nothing to change here: both keys already exist.
--   3a   Admins can close a package and refund its unused part to the student's Dars balance
--        (admin_packages lists them, admin_refund_package closes one). Lessons already booked from it stay booked;
--        if one of them is cancelled later, its share goes back to the student's balance (the package stays closed).
--   3b   The lesson refund box shows the lesson number and the amount that goes back (admin_lesson_refund_preview).
--   3d   The notice sent when the admin refunds a lesson carries its Arabic text too.
-- Safe to run twice. Deletes no data. Older app builds keep working (two columns added to packages, nothing renamed).

-- ─────────────────────────────────────────────────────────────────────────────
-- 10.2 the last change of every setting, in one call
-- ─────────────────────────────────────────────────────────────────────────────
create index if not exists audit_log_setting_idx on audit_log (target, created_at desc) where action = 'setting';

create or replace function admin_settings_last_changes()
returns table (key text, changed_at timestamptz, changed_by text, value jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return query
    select distinct on (a.target) a.target, a.created_at, coalesce(nullif(p.full_name, ''), 'system'),
           -- a secret (the TURN password) is never sent back: only who changed it and when
           case when a.target ~ '(credential|secret|password|api_key)' then null else a.data -> 'value' end
    from audit_log a left join profiles p on p.id = a.actor_id
    where a.action = 'setting' and a.target is not null
    order by a.target, a.created_at desc, a.id desc;
end $$;
revoke execute on function admin_settings_last_changes() from public, anon;
grant execute on function admin_settings_last_changes() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3a packages: list, refund / close
-- ─────────────────────────────────────────────────────────────────────────────
alter table packages add column if not exists closed_at timestamptz;      -- when the Dars team closed it
alter table packages add column if not exists closed_refund boolean;      -- true = its unused part went back to the student

-- What closing the package now would return to the student: the unused share of the price, never more than
-- what was paid for it (wallet part + confirmed payments) minus what was already returned.
create or replace function package_refund_due(p_package uuid) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare pk packages%rowtype; paid numeric; back numeric; share numeric;
begin
  select * into pk from packages where id = p_package;
  if pk.id is null or pk.status = 'cancelled' then return 0; end if;
  paid := coalesce((select -sum(amount) from wallet_transactions where package_id = pk.id and kind = 'booking'), 0)
        + coalesce((select sum(amount) from payments where package_id = pk.id and status = 'paid'), 0);
  back := coalesce((select sum(amount) from wallet_transactions where package_id = pk.id and kind = 'refund'), 0);
  if pk.status = 'pending_payment' then
    share := paid;                                   -- not active yet: only the wallet part was taken
  else
    share := round(pk.price * greatest(pk.total_hours * 60 - pk.used_minutes, 0) / (pk.total_hours * 60.0), 6);
  end if;
  return greatest(least(share, paid - back), 0);
end $$;
revoke execute on function package_refund_due(uuid) from public, anon, authenticated;

create or replace function admin_packages(p_user uuid default null)
returns table (id uuid, student_id uuid, student_name text, student_phone text, tutor_id uuid, tutor_name text,
               total_hours int, used_minutes int, price numeric, status text, created_at timestamptz,
               closed_at timestamptz, closed_refund boolean, refund_amount numeric, booked_lessons int, receipt_waiting boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return query
    select pk.id, pk.student_id, s.full_name, s.phone, pk.tutor_id, t.full_name, pk.total_hours, pk.used_minutes, pk.price,
           pk.status::text, pk.created_at, pk.closed_at, pk.closed_refund, package_refund_due(pk.id),
           (select count(*) from lessons l where l.package_id = pk.id and l.status in ('confirmed', 'pending_payment', 'disputed'))::int,
           exists (select 1 from payments p where p.package_id = pk.id and p.status = 'under_review')
    from packages pk
    join profiles s on s.id = pk.student_id
    join profiles t on t.id = pk.tutor_id
    where p_user is null or pk.student_id = p_user
    order by (pk.status in ('active', 'pending_payment')) desc, pk.created_at desc
    limit 1000;
end $$;
revoke execute on function admin_packages(uuid) from public, anon;
grant execute on function admin_packages(uuid) to authenticated;

create or replace function admin_refund_package(p_package uuid, p_note text default null, p_refund boolean default true)
returns numeric language plpgsql security definer set search_path = public as $$
declare pk packages%rowtype; amt numeric := 0; note text := nullif(left(trim(coalesce(p_note, '')), 300), '');
  full_back boolean;
begin
  perform require_admin();
  select * into pk from packages where id = p_package for update;
  if pk.id is null then raise exception 'Package not found'; end if;
  if pk.status = 'cancelled' then raise exception 'This package is already closed'; end if;
  if exists (select 1 from payments where package_id = pk.id and status = 'under_review') then
    raise exception 'A receipt for this package is waiting for review: confirm or reject it first';
  end if;
  if coalesce(p_refund, true) then
    amt := package_refund_due(pk.id);
    if amt > 0 then
      insert into wallet_transactions (user_id, amount, kind, package_id, note)
      values (pk.student_id, amt, 'refund', pk.id, coalesce(note, 'Package refund by Dars'));
    end if;
  end if;
  full_back := coalesce(p_refund, true) and pk.used_minutes = 0 and amt > 0;
  update payments set status = 'failed', fail_reason = 'Package closed by Dars'
  where package_id = pk.id and status = 'pending';
  if full_back then
    update payments set status = 'refunded' where package_id = pk.id and status = 'paid';
  end if;
  update packages set status = 'cancelled', closed_at = now(), closed_refund = coalesce(p_refund, true) where id = pk.id;
  perform push_notification(pk.student_id, 'Package closed',
    'Your package of ' || pk.total_hours || ' hours was closed by Dars.'
      || case when amt > 0 then ' The unused part was returned to your balance.' else '' end,
    jsonb_build_object('package_id', pk.id, 'wallet', amt > 0, 'amount', amt,
      'title_ar', 'أُغلقت الباقة',
      'body_ar', 'أغلق فريق درس باقتك (' || pk.total_hours || ' ساعات).'
        || case when amt > 0 then ' أُعيد الجزء غير المستخدم إلى رصيدك.' else '' end));
  perform audit('refund_package', pk.id::text, jsonb_build_object('amount', amt, 'note', note, 'refund', coalesce(p_refund, true),
    'used_minutes', pk.used_minutes, 'status', pk.status));
  return amt;
end $$;
revoke execute on function admin_refund_package(uuid, text, boolean) from public, anon;
grant execute on function admin_refund_package(uuid, text, boolean) to authenticated;

-- A lesson booked from a package the Dars team closed with a refund: when it is cancelled later its minutes
-- come back to the (closed) package, so their share goes to the student's balance instead of being lost.
create or replace function packages_closed_lesson_refund() returns trigger
language plpgsql security definer set search_path = public as $$
declare amt numeric;
begin
  if old.status = 'cancelled' and new.status = 'cancelled' and coalesce(new.closed_refund, false)
     and new.used_minutes < old.used_minutes then
    amt := round(new.price * (old.used_minutes - new.used_minutes) / (new.total_hours * 60.0), 6);
    if amt > 0 then
      insert into wallet_transactions (user_id, amount, kind, package_id, note)
      values (new.student_id, amt, 'refund', new.id, 'Lesson from a closed package refunded');
    end if;
  end if;
  return new;
end $$;
revoke execute on function packages_closed_lesson_refund() from public, anon, authenticated;
drop trigger if exists packages_closed_lesson_refund on packages;
create trigger packages_closed_lesson_refund before update of used_minutes on packages
  for each row execute function packages_closed_lesson_refund();

-- ─────────────────────────────────────────────────────────────────────────────
-- 3b what a lesson refund would return (shown in the confirm box)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_lesson_refund_preview(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l lessons%rowtype; pk packages%rowtype; amt numeric := 0; mins int := 0;
begin
  perform require_admin();
  select * into l from lessons where id = p_lesson;
  if l.id is null then raise exception 'Lesson not found'; end if;
  if l.package_id is not null then
    select * into pk from packages where id = l.package_id;
    if pk.status = 'cancelled' and coalesce(pk.closed_refund, false) then
      amt := round(pk.price * l.duration_min / (pk.total_hours * 60.0), 6);
    else
      mins := l.duration_min;
    end if;
  else
    amt := coalesce((select -sum(amount) from wallet_transactions where lesson_id = l.id and kind = 'booking'), 0)
         + coalesce((select sum(amount) from payments where lesson_id = l.id and status = 'paid'), 0);
  end if;
  return jsonb_build_object('lesson_id', l.id, 'number', l.number, 'status', l.status, 'amount', greatest(amt, 0),
    'package_minutes', mins,
    'tutor_earning', coalesce((select sum(amount) from wallet_transactions where lesson_id = l.id and kind = 'earning'), 0));
end $$;
revoke execute on function admin_lesson_refund_preview(uuid) from public, anon;
grant execute on function admin_lesson_refund_preview(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3d the refund notice in Arabic too (same as 20261107000003_logic.sql otherwise)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_refund_lesson(p_lesson uuid, p_note text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare l lessons%rowtype; amt numeric; earned numeric;
begin
  perform require_admin();
  select * into l from lessons where id = p_lesson for update;
  if l.id is null then raise exception 'Lesson not found'; end if;
  if l.status = 'cancelled' then raise exception 'Lesson is already cancelled'; end if;
  amt := refund_lesson_internal(l.id, coalesce(p_note, 'Refund by Dars'));
  select coalesce(sum(amount), 0) into earned from wallet_transactions where lesson_id = l.id and kind = 'earning';
  if earned > 0 then
    insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (l.tutor_id, -earned, 'adjustment', l.id, 'Earning reversed: refund');
  end if;
  update lessons set status = 'cancelled', cancel_reason = coalesce(p_note, 'Refunded by Dars'), cancelled_by = auth.uid() where id = l.id;
  update reports set status = 'resolved', resolution_note = 'Refunded', resolved_by = auth.uid(), resolved_at = now()
  where target_type = 'lesson' and target_id = l.id::text and status = 'open';
  perform push_notification(l.student_id, 'Refund issued', 'The lesson amount was returned to your balance.',
    jsonb_build_object('lesson_id', l.id, 'title_ar', 'تم استرداد المبلغ لرصيدك', 'body_ar', 'أُعيد مبلغ الدرس إلى رصيدك.'));
  perform audit('refund_lesson', l.id::text, jsonb_build_object('amount', amt, 'note', p_note));
  return amt;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- Arabic for the new English texts (the app translates server texts with these)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2101, 'Package closed', 'أُغلقت الباقة'),
  (2102, 'Your package of (.+) hours was closed by Dars\. The unused part was returned to your balance\.',
         'أغلق فريق درس باقتك (\1 ساعات). أُعيد الجزء غير المستخدم إلى رصيدك.'),
  (2103, 'Your package of (.+) hours was closed by Dars\.', 'أغلق فريق درس باقتك (\1 ساعات).'),
  (2104, 'Package not found', 'الباقة غير موجودة'),
  (2105, 'This package is already closed', 'هذه الباقة مغلقة من قبل'),
  (2106, 'A receipt for this package is waiting for review: confirm or reject it first',
         'إيصال هذه الباقة بانتظار المراجعة: أكّده أو ارفضه أولاً'),
  (2107, 'Package refund by Dars', 'استرداد باقة من فريق درس'),
  (2108, 'Lesson from a closed package refunded', 'استرداد درس من باقة مغلقة'),
  (2109, 'Package closed by Dars', 'أغلق فريق درس الباقة')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
