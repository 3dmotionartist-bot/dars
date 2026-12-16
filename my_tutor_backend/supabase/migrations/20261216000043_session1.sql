-- Session 1 fixes (test session 1 on build 81, 16 Dec 2026).
--   2. "Request to book (I approve first)" is enforced by the server: a lesson booked with such a tutor, even
--      when paid in full from the balance (builds 69 to 81 included), waits for the tutor's answer.
--      The money stays held (taken from the balance at booking, as before) and comes back in full when the
--      tutor declines or does not answer in time (booking_request_hours, 24 h, and never after the start).
--   3. Private live channels: the app now opens the private channel under its own name "priv:<channel>",
--      because a private and a public channel with the same name on one connection replace each other on the
--      server (the second join closes the first), so only "public" stayed open. realtime_can_join accepts
--      both names and checks the same rules.
--   6. The start ring and the reminders are not sent for a lesson that still waits for the tutor.
--   7. The student gets a notice for their own booking, their own cancel and the refund.
-- Safe to run twice. Deletes no data. Older builds keep working (they see a waiting lesson as booked; the
-- server still waits for the tutor and refunds if the tutor declines).

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Booking requests
-- ─────────────────────────────────────────────────────────────────────────────
alter table lessons add column if not exists awaiting_tutor boolean not null default false;
alter table lessons add column if not exists approval_deadline timestamptz;
create index if not exists lessons_awaiting_tutor on lessons (approval_deadline) where awaiting_tutor;

insert into app_settings (key, value) values ('booking_request_hours', '24'::jsonb) on conflict (key) do nothing;

-- A lesson that becomes booked (inserted as confirmed, or paid later) with a tutor who approves first waits.
-- The tutor booking for themselves never does (a tutor cannot book themselves anyway).
create or replace function lessons_need_approval() returns trigger
language plpgsql security definer set search_path = public as $$
declare hrs numeric := coalesce(setting_num('booking_request_hours'), 24);
begin
  if new.status <> 'confirmed' or new.awaiting_tutor then return new; end if;
  if tg_op = 'UPDATE' and old.status is distinct from 'pending_payment' then return new; end if;
  if auth.uid() is not null and auth.uid() = new.tutor_id then return new; end if;
  if not exists (select 1 from tutor_profiles where user_id = new.tutor_id and instant_booking = false) then return new; end if;
  new.awaiting_tutor := true;
  new.approval_deadline := least(now() + make_interval(mins => (hrs * 60)::int), new.starts_at);
  return new;
end $$;
drop trigger if exists lessons_need_approval on lessons;
create trigger lessons_need_approval before insert or update of status on lessons
  for each row execute function lessons_need_approval();

-- "Tue 22 Dec, 17:00" in Damascus time (and the Arabic), for the answer-by time in the request notices.
create or replace function damascus_time_text(p_at timestamptz, p_ar boolean) returns text
language sql stable set search_path = public as $$
  select case when p_ar then to_char((p_at at time zone 'UTC') + interval '3 hours', 'DD/MM HH24:MI')
              else to_char((p_at at time zone 'UTC') + interval '3 hours', 'Dy DD Mon, HH24:MI') end
$$;

-- Notices when a lesson becomes booked: the request to the tutor and "request sent" to the student, or
-- "booking confirmed" to the student (item 7) when no card/transfer payment sends its own notice.
create or replace function lessons_booking_notices() returns trigger
language plpgsql security definer set search_path = public as $$
declare d_en text; d_ar text;
begin
  if new.status <> 'confirmed' then return null; end if;
  if tg_op = 'UPDATE' and old.status is distinct from 'pending_payment' then return null; end if;
  if new.awaiting_tutor then
    d_en := damascus_time_text(new.approval_deadline, false);
    d_ar := damascus_time_text(new.approval_deadline, true);
    perform ensure_conversation(new.student_id, new.tutor_id);
    perform push_notification(new.tutor_id, 'New booking request',
      'Lesson #' || new.number || ' waits for your answer. Accept or decline it in Lessons before ' || d_en || ' (Damascus time).',
      jsonb_build_object('lesson_id', new.id, 'type', 'booking_request', 'title_ar', 'طلب حجز جديد',
        'body_ar', 'الدرس رقم ' || new.number || ' ينتظر ردّك. اقبله أو ارفضه من «الدروس» قبل ' || d_ar || ' (بتوقيت دمشق).'));
    perform push_notification(new.student_id, 'Booking request sent',
      'Lesson #' || new.number || ' waits for the tutor''s answer. The amount is held and comes back in full if the tutor declines or does not answer by ' || d_en || '.',
      jsonb_build_object('lesson_id', new.id, 'type', 'booking_request', 'title_ar', 'تم إرسال طلب الحجز',
        'body_ar', 'الدرس رقم ' || new.number || ' ينتظر موافقة المعلّم. المبلغ محجوز ويعود كاملاً إن رفض المعلّم أو لم يردّ قبل ' || d_ar || '.'));
  elsif not exists (select 1 from payments p where p.lesson_id = new.id and p.status = 'paid' and p.method <> 'wallet') then
    perform push_notification(new.student_id, 'Booking confirmed',
      'Lesson #' || new.number || ' is booked.',
      jsonb_build_object('lesson_id', new.id, 'title_ar', 'تم تأكيد الحجز', 'body_ar', 'تم حجز الدرس رقم ' || new.number || '.'));
  end if;
  return null;
end $$;
drop trigger if exists lessons_booking_notices on lessons;
create trigger lessons_booking_notices after insert or update of status on lessons
  for each row execute function lessons_booking_notices();

-- The old "booked" notices are not sent for a waiting lesson (the request notices above replace them).
-- Named so that it runs before the other notification triggers (they run by name).
create or replace function notifications_skip_waiting() returns trigger
language plpgsql security definer set search_path = public as $$
declare lid uuid;
begin
  if new.title not in ('New lesson booked', 'New booking', 'Payment & booking confirmed') then return new; end if;
  lid := notification_lesson(new.data);
  if lid is not null and exists (select 1 from lessons where id = lid and awaiting_tutor and status = 'confirmed') then
    return null;
  end if;
  return new;
end $$;
drop trigger if exists notifications_0skip_waiting on notifications;
create trigger notifications_0skip_waiting before insert on notifications
  for each row execute function notifications_skip_waiting();

-- The tutor's answer. Accept: the lesson is booked. Decline: cancelled and the full amount goes back.
create or replace function answer_booking_request(p_lesson uuid, p_accept boolean, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype; refunded numeric := 0;
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  if l.status <> 'confirmed' or not l.awaiting_tutor then raise exception 'This booking is not waiting for your answer'; end if;
  if p_accept then
    if l.starts_at <= now() then raise exception 'This lesson time has passed'; end if;
    update lessons set awaiting_tutor = false, approval_deadline = null where id = l.id;
    perform ensure_conversation(l.student_id, l.tutor_id);
    perform push_notification(l.student_id, 'Booking accepted',
      'The tutor accepted lesson #' || l.number || '. It is booked.',
      jsonb_build_object('lesson_id', l.id, 'title_ar', 'قبل المعلّم الحجز', 'body_ar', 'قبل المعلّم الدرس رقم ' || l.number || '. الدرس محجوز.'));
    return jsonb_build_object('accepted', true);
  end if;
  refunded := refund_lesson_internal(l.id, 'Booking request #' || l.number || ' declined');
  update payments set status = 'failed' where lesson_id = l.id and status in ('pending', 'under_review');
  update lessons set status = 'cancelled', cancelled_by = u, cancel_reason = coalesce(nullif(btrim(p_reason), ''), 'Declined by the tutor'),
         awaiting_tutor = false where id = l.id;
  perform push_notification(l.student_id, 'Booking declined',
    'The tutor declined lesson #' || l.number || '.' || case when refunded > 0 then ' The full amount is back in your Dars balance.' else '' end,
    jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'title_ar', 'رفض المعلّم الحجز',
      'body_ar', 'رفض المعلّم الدرس رقم ' || l.number || '.' || case when refunded > 0 then ' عاد المبلغ كاملاً إلى رصيدك في درس.' else '' end));
  return jsonb_build_object('accepted', false, 'refunded', refunded);
end $$;
revoke execute on function answer_booking_request(uuid, boolean, text) from public, anon;
grant execute on function answer_booking_request(uuid, boolean, text) to authenticated;

-- Requests nobody answered in time: cancelled, full refund, both told. Runs every 5 minutes.
create or replace function expire_booking_requests() returns int
language plpgsql volatile security definer set search_path = public as $$
declare l record; amt numeric; n int := 0;
begin
  for l in select id, number, student_id, tutor_id from lessons
           where awaiting_tutor and status = 'confirmed' and approval_deadline <= now() for update skip locked
  loop
    amt := refund_lesson_internal(l.id, 'Booking request #' || l.number || ' not answered in time');
    update payments set status = 'failed' where lesson_id = l.id and status in ('pending', 'under_review');
    update lessons set status = 'cancelled', cancel_reason = 'The tutor did not answer in time', awaiting_tutor = false where id = l.id;
    perform push_notification(l.student_id, 'Booking request expired',
      'The tutor did not answer lesson #' || l.number || ' in time.' || case when amt > 0 then ' The full amount is back in your Dars balance.' else '' end,
      jsonb_build_object('lesson_id', l.id, 'refunded', amt, 'title_ar', 'انتهت مهلة طلب الحجز',
        'body_ar', 'لم يردّ المعلّم على الدرس رقم ' || l.number || ' في الوقت.' || case when amt > 0 then ' عاد المبلغ كاملاً إلى رصيدك في درس.' else '' end));
    perform push_notification(l.tutor_id, 'Booking request expired',
      'You did not answer lesson #' || l.number || ' in time, so it was cancelled and the student was refunded.',
      jsonb_build_object('lesson_id', l.id, 'title_ar', 'انتهت مهلة طلب الحجز',
        'body_ar', 'لم تردّ على الدرس رقم ' || l.number || ' في الوقت، فأُلغي وأُعيد المبلغ للطالب.'));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function expire_booking_requests() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('dars-expire-booking-requests', '*/5 * * * *', 'select public.expire_booking_requests()');
  end if;
end $$;

-- Cancelling: a waiting lesson is never a late cancellation (the full amount comes back). The student who
-- cancels now gets a notice too, with the refund (item 7).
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
  late := (u = l.student_id and l.status = 'confirmed' and not l.awaiting_tutor
           and now() > l.starts_at - make_interval(hours => hrs) and not fresh);

  if late then
    perform credit_tutor_internal(l.id);
  else
    refunded := refund_lesson_internal(l.id, 'Cancelled lesson #' || l.number);
  end if;
  update payments set status = 'failed' where lesson_id = l.id and status in ('pending', 'under_review');
  update lessons set status = 'cancelled', cancelled_by = u, cancel_reason = p_reason, awaiting_tutor = false where id = l.id;

  perform push_notification(case when u = l.student_id then l.tutor_id else l.student_id end,
    'Lesson cancelled', 'Lesson #' || l.number || ' was cancelled.', jsonb_build_object('lesson_id', l.id));
  if u = l.student_id then
    perform push_notification(u, 'You cancelled a lesson',
      'Lesson #' || l.number || ' is cancelled.'
        || case when refunded > 0 then ' ' || round(refunded, 2) || ' is back in your Dars balance.'
                when late then ' It was cancelled late, so it is not refunded.' else '' end,
      jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'late', late, 'wallet', refunded > 0,
        'title_ar', 'ألغيت درساً',
        'body_ar', 'أُلغي الدرس رقم ' || l.number || '.'
          || case when refunded > 0 then ' عاد المبلغ إلى رصيدك في درس.'
                  when late then ' أُلغي متأخراً، فلا يُعاد المبلغ.' else '' end));
  end if;
  return jsonb_build_object('refunded', refunded, 'late_cancellation', late, 'free_after_booking', fresh and not late);
end $$;

-- Reminders and the start ring: never for a lesson that still waits for the tutor (item 6 / 2).
create or replace function send_lesson_reminders() returns int
language plpgsql volatile security definer set search_path = public as $$
declare
  r     record;
  n     int := 0;
  v_in  text;
  v_ar  text;
begin
  for r in
    insert into lesson_reminder_log (lesson_id, user_id, minutes)
    select x.lesson_id, x.user_id, x.due
    from (
      select l.id as lesson_id, p.uid as user_id,
             reminder_due(l.starts_at, l.created_at, coalesce(np.reminder_minutes, '{1440,60,10}'::int[])) as due
      from lessons l
      cross join lateral unnest(array[l.student_id, l.tutor_id]) p(uid)
      left join notification_prefs np on np.user_id = p.uid
      where l.status = 'confirmed' and not l.awaiting_tutor and l.starts_at > now() and l.starts_at <= now() + interval '25 hours'
    ) x
    where x.due is not null
    on conflict do nothing
    returning lesson_id, user_id, minutes
  loop
    if r.minutes in (1440, 60, 10) then
      insert into lesson_reminders (lesson_id, kind)
      values (r.lesson_id, case r.minutes when 1440 then '24h' when 60 then '1h' else '10m' end) on conflict do nothing;
    end if;
    v_in := case when r.minutes >= 1440 then '24 hours' when r.minutes >= 120 then (r.minutes / 60) || ' hours'
                 when r.minutes = 60 then '1 hour' else r.minutes || ' minutes' end;
    perform push_notification(r.user_id, 'Lesson reminder', 'Lesson #' || l.number || ' starts in ' || v_in || '.',
                              jsonb_build_object('type', 'reminder', 'lesson_id', l.id, 'kind', case r.minutes when 1440 then '24h' when 60 then '1h' when 10 then '10m' else r.minutes || 'm' end,
                                                 'minutes', r.minutes, 'starts_at', l.starts_at))
    from lessons l where l.id = r.lesson_id;
    n := n + 1;
  end loop;

  for r in
    insert into lesson_reminder_log (lesson_id, user_id, minutes)
    select l.id, p.uid, 0
    from lessons l
    cross join lateral unnest(array[l.student_id, l.tutor_id]) p(uid)
    left join notification_prefs np on np.user_id = p.uid
    where l.status = 'confirmed' and not l.awaiting_tutor and l.starts_at <= now() and l.starts_at > now() - interval '3 minutes'
      and coalesce(np.start_ring, true)
    on conflict do nothing
    returning lesson_id, user_id
  loop
    select 'الدرس رقم ' || l.number || ' يبدأ الآن. افتح درس للدخول.' into v_ar from lessons l where l.id = r.lesson_id;
    perform push_notification(r.user_id, 'Your lesson is starting', 'Lesson #' || l.number || ' starts now. Open Dars to join.',
                              jsonb_build_object('type', 'lesson_start', 'lesson_id', l.id, 'starts_at', l.starts_at,
                                                 'urgent', true, 'title_ar', 'درسك يبدأ الآن', 'body_ar', v_ar))
    from lessons l where l.id = r.lesson_id;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function send_lesson_reminders() from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Private channels under their own name ("priv:dars-room-lesson-…")
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function realtime_can_join(p_topic text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  t text := coalesce(p_topic, '');
  room text;
begin
  if t like 'priv:%' then t := substring(t from 6); end if;   -- session 1: the private channel's own name
  if me is null or t = '' or length(t) > 120 then return false; end if;
  if t = 'dars-' || me::text or t = 'dars-wallet-' || me::text then return true; end if;
  if t like 'dars-typing-%' then
    room := substring(t from 13);
    if room !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
    return exists (select 1 from conversations c where c.id = room::uuid and me in (c.student_id, c.tutor_id));
  end if;
  if t like 'dars-call-%' then
    room := substring(t from 11);
  elsif t like 'dars-room-%' then
    room := substring(t from 11);
  else
    return false;
  end if;
  if room like 'lesson-%' then
    return is_lesson_member(substring(room from 8));
  end if;
  if room !~ '^[a-zA-Z0-9-]{8,64}$' then return false; end if;
  return exists (
    select 1 from messages m join conversations c on c.id = m.conversation_id
     where m.kind = 'call' and m.body in ('video:' || room, 'voice:' || room, 'meet:' || room)
       and me in (c.student_id, c.tutor_id));
end $$;
revoke execute on function realtime_can_join(text) from public, anon;
grant execute on function realtime_can_join(text) to authenticated;

-- The lesson details line ("Math · Tue 22 Dec, 17:00 · 30 min · …") on the new booking notices too.
create or replace function notifications_add_details() returns trigger
language plpgsql set search_path = public as $$
declare lid uuid; en text; ar text;
begin
  if new.title not in ('New lesson booked', 'Payment & booking confirmed', 'New booking', 'Lesson rescheduled', 'Lesson cancelled',
                       'New booking request', 'Booking request sent', 'Booking confirmed', 'Booking accepted', 'Booking declined',
                       'Booking request expired', 'You cancelled a lesson')
     or coalesce(new.data, '{}'::jsonb) ? 'details' then
    return new;
  end if;
  lid := notification_lesson(new.data);
  if lid is null then return new; end if;
  en := lesson_details_text(lid, new.user_id, false);
  ar := lesson_details_text(lid, new.user_id, true);
  if en is null then return new; end if;
  new.body := coalesce(nullif(btrim(new.body), ''), new.title) || E'\n' || en;
  new.data := coalesce(new.data, '{}'::jsonb) || jsonb_build_object('details', en, 'details_ar', ar, 'lesson_id', lid,
    'body_ar', coalesce(new.data->>'body_ar', server_text_ar(new.title), new.title) || E'\n' || ar);
  return new;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2b. The cancel box tells the truth for a request the tutor has not answered: always a full refund
--     (same rule as cancel_lesson above). Otherwise unchanged from launch 1c.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function cancel_preview(p_lesson uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  u uuid := auth.uid(); l lessons%rowtype; hrs int; late boolean; fresh boolean; paid numeric; waiting numeric;
  free_min int := coalesce(setting_num('free_cancel_minutes')::int, 10);
begin
  select * into l from lessons where id = p_lesson;
  if l.id is null or u is null or u not in (l.student_id, l.tutor_id) then raise exception 'Lesson not found'; end if;
  if l.status not in ('pending_payment', 'confirmed') then raise exception 'This lesson can no longer be cancelled'; end if;
  select cancel_hours into hrs from tutor_profiles where user_id = l.tutor_id;
  hrs := coalesce(hrs, 0);
  fresh := free_min > 0 and now() <= l.created_at + make_interval(mins => free_min)
           and l.starts_at > l.created_at + make_interval(mins => free_min);
  late := (u = l.student_id and l.status = 'confirmed' and not l.awaiting_tutor
           and now() > l.starts_at - make_interval(hours => hrs) and not fresh);
  paid := coalesce((select -sum(amount) from wallet_transactions where lesson_id = l.id and kind = 'booking'), 0)
        + coalesce((select sum(amount) from payments where lesson_id = l.id and status = 'paid'), 0);
  waiting := coalesce((select sum(amount) from payments where lesson_id = l.id and status in ('pending', 'under_review')), 0);
  return jsonb_build_object(
    'outcome', case when late then 'no_refund'
                    when l.package_id is not null then 'package'
                    when paid > 0 then 'refund'
                    else 'nothing_paid' end,
    'refund', case when late or l.package_id is not null then 0 else greatest(paid, 0) end,
    'paid', greatest(paid, 0),
    'waiting_transfer', waiting,
    'package_minutes', case when l.package_id is not null and not late then l.duration_min else 0 end,
    'late', late,
    'free_after_booking', fresh,
    'free_minutes', free_min,
    'notice_hours', hrs,
    'by_tutor', u = l.tutor_id,
    'awaiting_tutor', l.awaiting_tutor,
    'starts_at', l.starts_at);
end $$;
revoke execute on function cancel_preview(uuid) from public, anon;
grant execute on function cancel_preview(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- Arabic for the new texts (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1901, 'This booking is not waiting for your answer', 'هذا الحجز لا ينتظر ردّك'),
  (1902, 'New booking request', 'طلب حجز جديد'),
  (1903, 'Booking request sent', 'تم إرسال طلب الحجز'),
  (1904, 'Booking confirmed', 'تم تأكيد الحجز'),
  (1905, 'Booking accepted', 'قبل المعلّم الحجز'),
  (1906, 'Booking declined', 'رفض المعلّم الحجز'),
  (1907, 'Booking request expired', 'انتهت مهلة طلب الحجز'),
  (1908, 'You cancelled a lesson', 'ألغيت درساً')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
