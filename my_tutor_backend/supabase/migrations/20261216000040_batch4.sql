-- Batch 4 (16 Dec 2026): after booking and before the lesson.
--   04    emails: booking, move, cancel, reminder and a weekly summary for parents, with settings and an
--         unsubscribe link. Sending stays OFF (app setting 'email_enabled' = false) until the owner has a domain
--         and adds RESEND_API_KEY as a Supabase secret. Payment and payout emails are NOT built (postponed with
--         everything about bank accounts and payments, owner 15 Dec).
--   6.2   reminder settings: each person picks when reminders come (up to 4 times), both sides ring when the
--         lesson starts, and the sounds the app uses on the phone.
--   12.1  «نكز» nudge: ring the other person of a chat without a call.
--   12.3  booking notifications say the subject, the time, the length, the price and how it was paid.
--   (6.1 booked pop-up, 12.4 get-ready card and 12.5 camera / mic check are in the app only.)
-- Safe to run more than once; deletes no data. Old app versions keep working: my_notification_prefs and
-- set_notification_prefs keep their shapes, and everything else is new.

-- ─────────────────────────────────────────────────────────────────────────────
-- 0. Settings (Admin → Settings)
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values
  ('email_enabled', 'false'),                                   -- no email leaves until the owner turns this on
  ('email_from', '"Dars <no-reply@example.com>"'),              -- placeholder: the owner's domain, checked in Resend
  ('site_url', '"https://3dmotionartist-bot.github.io/dars"'),  -- links in the emails
  ('nudge_enabled', 'true')
on conflict (key) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Reminder, sound and email settings of each person (6.2, 04)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists notification_prefs (
  user_id    uuid primary key references profiles(id) on delete cascade,
  messages   boolean not null default true,
  calls      boolean not null default true,
  reminders  boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table notification_prefs add column if not exists reminder_minutes int[] not null default '{1440,60,10}';
alter table notification_prefs add column if not exists start_ring      boolean not null default true;
alter table notification_prefs add column if not exists alarm_on        boolean not null default true;
alter table notification_prefs add column if not exists alarm_sound     text not null default 'alarm';
alter table notification_prefs add column if not exists ring_sound      text not null default 'ringtone';
alter table notification_prefs add column if not exists email_lessons   boolean not null default true;
alter table notification_prefs add column if not exists email_reminders boolean not null default true;
alter table notification_prefs add column if not exists email_weekly    boolean not null default true;
alter table notification_prefs add column if not exists email_token     uuid not null default gen_random_uuid();
create unique index if not exists notification_prefs_email_token on notification_prefs (email_token);

-- The reminder times people can pick (minutes before the lesson) and the sounds the app knows.
create or replace function reminder_choices() returns int[] language sql immutable as $$ select '{5,10,15,30,60,120,1440}'::int[] $$;
create or replace function sound_choices() returns text[] language sql immutable as $$ select '{alarm,ringtone,notification}'::text[] $$;

-- My settings (a missing row = the defaults).
create or replace function my_reminder_settings() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); p notification_prefs%rowtype; mail text;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into p from notification_prefs where user_id = u;
  select nullif(btrim(email), '') into mail from profiles where id = u;
  return jsonb_build_object(
    'reminders', coalesce(p.reminders, true),
    'minutes', to_jsonb(coalesce(p.reminder_minutes, '{1440,60,10}'::int[])),
    'start_ring', coalesce(p.start_ring, true),
    'alarm_on', coalesce(p.alarm_on, true),
    'alarm_sound', coalesce(p.alarm_sound, 'alarm'),
    'ring_sound', coalesce(p.ring_sound, 'ringtone'),
    'email_lessons', coalesce(p.email_lessons, true),
    'email_reminders', coalesce(p.email_reminders, true),
    'email_weekly', coalesce(p.email_weekly, true),
    'has_email', mail is not null and mail not like '%@phone.%',
    'email_enabled', coalesce((select value = 'true'::jsonb from app_settings where key = 'email_enabled'), false),
    'choices', to_jsonb(reminder_choices()),
    'sounds', to_jsonb(sound_choices()));
end $$;
revoke execute on function my_reminder_settings() from public, anon;
grant execute on function my_reminder_settings() to authenticated;

-- Change any of them; keys left out stay as they are.
-- p = {"minutes":[1440,60,10], "start_ring":true, "alarm_on":true, "alarm_sound":"alarm", "ring_sound":"ringtone",
--      "email_lessons":true, "email_reminders":true, "email_weekly":true}
create or replace function set_reminder_settings(p jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); mins int[]; m int;
begin
  if u is null or not is_active_user() then raise exception 'Not allowed' using errcode = '42501'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Invalid settings'; end if;
  if p ? 'minutes' then
    if jsonb_typeof(p->'minutes') <> 'array' then raise exception 'Invalid settings'; end if;
    select coalesce(array_agg(distinct x::int order by x::int desc), '{}') into mins from jsonb_array_elements_text(p->'minutes') x;
    if cardinality(mins) > 4 then raise exception 'Pick at most 4 reminder times'; end if;
    foreach m in array mins loop
      if not m = any(reminder_choices()) then raise exception 'Invalid reminder time'; end if;
    end loop;
  end if;
  if (p ? 'alarm_sound' and not (p->>'alarm_sound') = any(sound_choices()))
     or (p ? 'ring_sound' and not (p->>'ring_sound') = any(sound_choices())) then
    raise exception 'Invalid sound';
  end if;
  insert into notification_prefs (user_id) values (u) on conflict (user_id) do nothing;
  update notification_prefs set
    reminder_minutes = coalesce(mins, reminder_minutes),
    start_ring      = coalesce((p->>'start_ring')::boolean, start_ring),
    alarm_on        = coalesce((p->>'alarm_on')::boolean, alarm_on),
    alarm_sound     = coalesce(p->>'alarm_sound', alarm_sound),
    ring_sound      = coalesce(p->>'ring_sound', ring_sound),
    email_lessons   = coalesce((p->>'email_lessons')::boolean, email_lessons),
    email_reminders = coalesce((p->>'email_reminders')::boolean, email_reminders),
    email_weekly    = coalesce((p->>'email_weekly')::boolean, email_weekly),
    updated_at = now()
  where user_id = u;
  return my_reminder_settings();
end $$;
revoke execute on function set_reminder_settings(jsonb) from public, anon;
grant execute on function set_reminder_settings(jsonb) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Reminders at each person's own times, and the ring at the start (6.2)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists lesson_reminder_log (
  lesson_id uuid not null references lessons(id) on delete cascade,
  user_id   uuid not null references profiles(id) on delete cascade,
  minutes   int not null,          -- 0 = the ring at the start
  sent_at   timestamptz not null default now(),
  primary key (lesson_id, user_id, minutes)
);
alter table lesson_reminder_log enable row level security;
revoke all on lesson_reminder_log from public, anon, authenticated;

-- Which reminder is due now for one person: the smallest of their times that the lesson is already inside
-- (so a lesson booked 30 minutes ahead gets the 10-minute one, not three at once). A time of an hour or more
-- is skipped when the lesson was booked inside it (as Round D did for 24 h and 1 h).
create or replace function reminder_due(p_starts timestamptz, p_created timestamptz, p_minutes int[], p_now timestamptz default now())
returns int language sql stable as $$
  select m from unnest(coalesce(p_minutes, '{}')) m
  where p_starts > p_now and p_starts <= p_now + make_interval(mins => m)
    and (m < 60 or p_created <= p_starts - make_interval(mins => (m * 0.85)::int))
  order by m asc limit 1
$$;

-- Reminders Round D already sent count as sent for both people, so nobody gets one twice when this runs.
insert into lesson_reminder_log (lesson_id, user_id, minutes, sent_at)
select o.lesson_id, p.uid, case o.kind when '24h' then 1440 when '1h' then 60 else 10 end, now()
from lesson_reminders o join lessons l on l.id = o.lesson_id
cross join lateral unnest(array[l.student_id, l.tutor_id]) p(uid)
where l.starts_at > now() - interval '1 day'
on conflict do nothing;

create or replace function send_lesson_reminders() returns int
language plpgsql volatile security definer set search_path = public as $$
declare
  r     record;
  n     int := 0;
  v_in  text;
  v_ar  text;
begin
  -- reminders before the lesson, at each person's own times
  for r in
    insert into lesson_reminder_log (lesson_id, user_id, minutes)
    select x.lesson_id, x.user_id, x.due
    from (
      select l.id as lesson_id, p.uid as user_id,
             reminder_due(l.starts_at, l.created_at, coalesce(np.reminder_minutes, '{1440,60,10}'::int[])) as due
      from lessons l
      cross join lateral unnest(array[l.student_id, l.tutor_id]) p(uid)
      left join notification_prefs np on np.user_id = p.uid
      where l.status = 'confirmed' and l.starts_at > now() and l.starts_at <= now() + interval '25 hours'
    ) x
    where x.due is not null
    on conflict do nothing
    returning lesson_id, user_id, minutes
  loop
    -- the old record too (one row per lesson and time), so older reports keep working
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

  -- the ring when the lesson starts (both sides, each can switch it off)
  for r in
    insert into lesson_reminder_log (lesson_id, user_id, minutes)
    select l.id, p.uid, 0
    from lessons l
    cross join lateral unnest(array[l.student_id, l.tutor_id]) p(uid)
    left join notification_prefs np on np.user_id = p.uid
    where l.status = 'confirmed' and l.starts_at <= now() and l.starts_at > now() - interval '3 minutes'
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
-- 3. Nudge (12.1): ring the other person of a chat without a call
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists nudges (
  id      bigint generated always as identity primary key,
  from_id uuid not null references profiles(id) on delete cascade,
  to_id   uuid not null references profiles(id) on delete cascade,
  at      timestamptz not null default now()
);
create index if not exists nudges_from_at on nudges (from_id, at desc);
alter table nudges enable row level security;
revoke all on nudges from public, anon, authenticated;

create or replace function nudge(p_to uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); who text; c uuid; ring boolean;
begin
  if u is null or not is_active_user() then raise exception 'Not allowed' using errcode = '42501'; end if;
  if coalesce((select value = 'false'::jsonb from app_settings where key = 'nudge_enabled'), false) then
    raise exception 'Nudges are switched off';
  end if;
  if p_to is null or p_to = u then raise exception 'Not allowed' using errcode = '42501'; end if;
  select id into c from conversations
   where (student_id = u and tutor_id = p_to) or (student_id = p_to and tutor_id = u) limit 1;
  if c is null then raise exception 'You can only nudge people you chat with'; end if;
  if exists (select 1 from nudges where from_id = u and to_id = p_to and at > now() - interval '1 minute') then
    raise exception 'Wait a minute before nudging again';
  end if;
  if (select count(*) from nudges where from_id = u and at > now() - interval '1 hour') >= 20 then
    raise exception 'Too many nudges. Try again later';
  end if;
  insert into nudges (from_id, to_id) values (u, p_to);
  select coalesce(nullif(btrim(full_name), ''), 'Dars') into who from profiles where id = u;
  -- rings like a call unless the person switched call ringing off
  select coalesce((select calls from notification_prefs where user_id = p_to), true) into ring;
  perform push_notification(p_to, 'Nudge', who || ' nudged you.',
    jsonb_build_object('type', 'nudge', 'by_user', u, 'conversation_id', c, 'urgent', ring,
                       'title_ar', 'نكزة', 'body_ar', who || ' نكزك.'));
  return jsonb_build_object('ok', true, 'rings', ring);
end $$;
revoke execute on function nudge(uuid) from public, anon;
grant execute on function nudge(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Booking details in the notification (12.3) — one text builder for the notice and the email
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function pay_method_text(p_method text, p_ar boolean) returns text language sql immutable as $$
  select case p_method
    when 'wallet' then case when p_ar then 'من رصيد درس' else 'from the Dars balance' end
    when 'sham_cash' then case when p_ar then 'شام كاش' else 'Sham Cash' end
    when 'syriatel_cash' then case when p_ar then 'سيرياتيل كاش' else 'Syriatel Cash' end
    when 'mtn_cash' then case when p_ar then 'MTN كاش' else 'MTN Cash' end
    when 'bank_transfer' then case when p_ar then 'تحويل بنكي' else 'bank transfer' end
    when 'card' then case when p_ar then 'بطاقة' else 'card' end
    else null end
$$;

-- "Math · Tue 22 Dec, 17:00 · 60 min · $8.00 · paid from the Dars balance" (for the person p_for: the time in
-- the tutor's own time zone for the tutor, Damascus time for everyone else).
create or replace function lesson_details_text(p_lesson uuid, p_for uuid, p_ar boolean) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  l lessons%rowtype; subj text; tz int := 180; at_ timestamp; how text; price text; rate numeric; cur text;
  days_ar text[] := '{الأحد,الاثنين,الثلاثاء,الأربعاء,الخميس,الجمعة,السبت}';
  months_ar text[] := '{كانون الثاني,شباط,آذار,نيسان,أيار,حزيران,تموز,آب,أيلول,تشرين الأول,تشرين الثاني,كانون الأول}';
begin
  select * into l from lessons where id = p_lesson;
  if l.id is null then return null; end if;
  select case when p_ar then name_ar else name_en end into subj from subjects where id = l.subject_id;
  if p_for = l.tutor_id then select coalesce(tz_offset_min, 180) into tz from tutor_profiles where user_id = l.tutor_id; end if;
  at_ := (l.starts_at at time zone 'UTC') + make_interval(mins => tz);
  select pay_method_text(p.method::text, p_ar) into how from payments p
   where p.lesson_id = l.id and p.status = 'paid' order by p.paid_at desc nulls last limit 1;
  if how is null and exists (select 1 from wallet_transactions w where w.lesson_id = l.id and w.kind = 'booking') then
    how := pay_method_text('wallet', p_ar);
  end if;
  if l.package_id is not null then how := case when p_ar then 'من الباقة' else 'from the package' end; end if;
  select (value #>> '{}')::numeric into rate from app_settings where key = 'usd_to_syp';
  select value #>> '{}' into cur from app_settings where key = 'display_currency';
  price := case when coalesce(cur, 'USD') = 'SYP' and coalesce(rate, 0) > 0
                then to_char(round(l.price * rate), 'FM999G999G999') || case when p_ar then ' ل.س' else ' SYP' end
                else '$' || to_char(l.price, 'FM9999990.00') end;
  if p_ar then
    return concat_ws(' · ', subj,
      days_ar[extract(dow from at_)::int + 1] || ' ' || extract(day from at_)::int || ' ' || months_ar[extract(month from at_)::int]
        || '، ' || to_char(at_, 'HH24:MI'),
      l.duration_min || ' دقيقة', price, case when how is not null then 'الدفع: ' || how end);
  end if;
  return concat_ws(' · ', subj, to_char(at_, 'Dy DD Mon, HH24:MI'), l.duration_min || ' min', price,
                   case when how is not null then 'paid ' || case when how like 'from%' then how else 'by ' || how end end);
end $$;
revoke execute on function lesson_details_text(uuid, uuid, boolean) from public, anon, authenticated;

-- The lesson a notification is about (its lesson_id, or the lesson of its payment).
create or replace function notification_lesson(p_data jsonb) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce(
    case when (p_data->>'lesson_id') ~ '^[0-9a-f-]{36}$' then (p_data->>'lesson_id')::uuid end,
    (select lesson_id from payments where (p_data->>'payment_id') ~ '^[0-9a-f-]{36}$' and id = (p_data->>'payment_id')::uuid))
$$;

-- Runs after notifications_ar (triggers run by name), so the Arabic is already there to add to.
create or replace function notifications_add_details() returns trigger
language plpgsql set search_path = public as $$
declare lid uuid; en text; ar text;
begin
  if new.title not in ('New lesson booked', 'Payment & booking confirmed', 'New booking', 'Lesson rescheduled', 'Lesson cancelled')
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
drop trigger if exists notifications_zdetails on notifications;
create trigger notifications_zdetails before insert on notifications for each row execute function notifications_add_details();

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Emails (04): a queue the send-emails function empties through Resend
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists email_outbox (
  id         bigint generated always as identity primary key,
  user_id    uuid references profiles(id) on delete set null,
  to_email   text not null,
  kind       text not null check (kind in ('lessons', 'reminders', 'weekly')),
  subject    text not null,
  body       text not null,        -- plain text, Arabic first then English
  token      uuid,                 -- the person's unsubscribe token
  status     text not null default 'queued' check (status in ('queued', 'sending', 'sent', 'failed')),
  tries      int not null default 0,
  error      text,
  created_at timestamptz not null default now(),
  sent_at    timestamptz
);
create index if not exists email_outbox_queued on email_outbox (created_at) where status in ('queued', 'sending');
alter table email_outbox enable row level security;
revoke all on email_outbox from public, anon, authenticated;
drop policy if exists admin_read on email_outbox;
create policy admin_read on email_outbox for select to authenticated using ((select is_admin()));
grant select on email_outbox to authenticated;

create or replace function emails_on() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true'::jsonb from app_settings where key = 'email_enabled'), false)
$$;

-- Put one email in the queue for a person, if emails are on, they have an address and want this kind.
create or replace function queue_email(p_user uuid, p_kind text, p_subject text, p_body text) returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare mail text; tok uuid; want boolean; site text;
begin
  if not emails_on() then return false; end if;
  select nullif(btrim(email), '') into mail from profiles where id = p_user;
  if mail is null or mail like '%@phone.%' or mail !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return false; end if;
  insert into notification_prefs (user_id) values (p_user) on conflict (user_id) do nothing;
  select email_token, case p_kind when 'lessons' then email_lessons when 'reminders' then email_reminders else email_weekly end
    into tok, want from notification_prefs where user_id = p_user;
  if not coalesce(want, true) then return false; end if;
  select value #>> '{}' into site from app_settings where key = 'site_url';
  insert into email_outbox (user_id, to_email, kind, subject, body, token)
  values (p_user, mail, p_kind, left(p_subject, 200),
          left(p_body, 8000) || E'\n\n' || coalesce(site, '') || E'\n', tok);
  return true;
end $$;
revoke execute on function queue_email(uuid, text, text, text) from public, anon, authenticated;

-- Booking, move, cancel and reminder notices also go by email. Payment, payout and refund notices do not.
create or replace function notifications_to_email() returns trigger
language plpgsql security definer set search_path = public as $$
declare kind text; t_ar text; b_ar text;
begin
  if not emails_on() then return null; end if;
  kind := case
    when new.title in ('New lesson booked', 'Payment & booking confirmed', 'New booking', 'Lesson rescheduled', 'Lesson cancelled') then 'lessons'
    when new.title = 'Lesson reminder' and coalesce((new.data->>'minutes')::int, 60) >= 60 then 'reminders'
  end;
  if kind is null then return null; end if;
  t_ar := coalesce(new.data->>'title_ar', server_text_ar(new.title), new.title);
  b_ar := coalesce(new.data->>'body_ar', server_text_ar(new.body), new.body);
  perform queue_email(new.user_id, kind, t_ar || ' | ' || new.title, b_ar || E'\n\n' || new.body);
  return null;
end $$;
drop trigger if exists notifications_email on notifications;
create trigger notifications_email after insert on notifications for each row execute function notifications_to_email();

-- The weekly summary for parents: lessons of the last 7 days and the next 7 days of each linked child
-- (and of the child profiles they book for), with the tutor's summary when there is one.
create or replace function queue_weekly_parent_summaries() returns int
language plpgsql volatile security definer set search_path = public as $$
declare par record; l record; body_ar text; body_en text; n int := 0; cnt int;
begin
  if not emails_on() then return 0; end if;
  for par in
    select distinct x.parent_id from (
      select parent_id from parent_links where status = 'approved' and parent_id is not null
      union select student_id from lessons where child_id is not null and starts_at > now() - interval '7 days'
    ) x
  loop
    body_ar := ''; body_en := ''; cnt := 0;
    for l in
      select ls.*, coalesce(ls.child_name, p.full_name) as who, s.name_ar, s.name_en
      from lessons ls
      join profiles p on p.id = ls.student_id
      left join subjects s on s.id = ls.subject_id
      where (ls.student_id in (select student_id from parent_links where parent_id = par.parent_id and status = 'approved')
             or (ls.student_id = par.parent_id and ls.child_id is not null))
        and ls.status in ('confirmed', 'delivered')
        and ls.starts_at > now() - interval '7 days' and ls.starts_at < now() + interval '7 days'
      order by ls.starts_at
    loop
      cnt := cnt + 1;
      body_ar := body_ar || '• ' || l.who || ': ' || coalesce(l.name_ar, '') || ' — '
        || to_char((l.starts_at at time zone 'UTC') + interval '180 minutes', 'YYYY-MM-DD HH24:MI')
        || case when l.starts_at < now() then ' (تم)' else ' (قادم)' end
        || case when l.summary is not null then E'\n  ملخص المعلّم: ' || left(l.summary, 300) else '' end || E'\n';
      body_en := body_en || '• ' || l.who || ': ' || coalesce(l.name_en, '') || ' — '
        || to_char((l.starts_at at time zone 'UTC') + interval '180 minutes', 'YYYY-MM-DD HH24:MI')
        || case when l.starts_at < now() then ' (done)' else ' (coming)' end
        || case when l.summary is not null then E'\n  Tutor''s summary: ' || left(l.summary, 300) else '' end || E'\n';
    end loop;
    if cnt > 0 and queue_email(par.parent_id, 'weekly', 'ملخص الأسبوع في درس | Your week on Dars',
         'دروس الأسبوع الماضي والقادم (بتوقيت دمشق):' || E'\n' || body_ar || E'\n'
         || 'Lessons of the past and coming week (Damascus time):' || E'\n' || body_en) then
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke execute on function queue_weekly_parent_summaries() from public, anon, authenticated;

-- Used by the send-emails function (service role only).
create or replace function email_claim(p_limit int default 20) returns setof email_outbox
language sql volatile security definer set search_path = public as $$
  update email_outbox set status = 'sending', tries = tries + 1
  where id in (select id from email_outbox
               where status = 'queued' or (status = 'sending' and tries < 3 and created_at < now() - interval '10 minutes')
               order by created_at limit greatest(1, least(p_limit, 50)) for update skip locked)
  returning *
$$;
revoke execute on function email_claim(int) from public, anon, authenticated;

create or replace function email_done(p_id bigint, p_ok boolean, p_error text default null) returns void
language sql volatile security definer set search_path = public as $$
  update email_outbox set status = case when p_ok then 'sent' when tries >= 3 then 'failed' else 'queued' end,
         sent_at = case when p_ok then now() end, error = left(p_error, 500)
  where id = p_id
$$;
revoke execute on function email_done(bigint, boolean, text) from public, anon, authenticated;

-- The link at the bottom of every email: stops that kind (or all, with 'all') for the person of the token.
create or replace function email_unsubscribe(p_token uuid, p_kind text default 'all') returns boolean
language plpgsql volatile security definer set search_path = public as $$
begin
  update notification_prefs set
    email_lessons   = case when p_kind in ('all', 'lessons') then false else email_lessons end,
    email_reminders = case when p_kind in ('all', 'reminders') then false else email_reminders end,
    email_weekly    = case when p_kind in ('all', 'weekly') then false else email_weekly end,
    updated_at = now()
  where email_token = p_token;
  return found;
end $$;
revoke execute on function email_unsubscribe(uuid, text) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    -- Fridays 18:00 Damascus (15:00 UTC)
    perform cron.schedule('dars-weekly-parent-summary', '0 15 * * 5', 'select public.queue_weekly_parent_summaries()');
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Arabic for the new texts (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1701, 'Pick at most 4 reminder times', 'اختر 4 أوقات تذكير على الأكثر'),
  (1702, 'Invalid reminder time', 'وقت تذكير غير صحيح'),
  (1703, 'Invalid sound', 'صوت غير صحيح'),
  (1704, 'Invalid settings', 'إعدادات غير صحيحة'),
  (1705, 'Nudges are switched off', 'النكز متوقف حالياً'),
  (1706, 'You can only nudge people you chat with', 'يمكنك نكز من تراسله فقط'),
  (1707, 'Wait a minute before nudging again', 'انتظر دقيقة قبل النكز مرة أخرى'),
  (1708, 'Too many nudges\. Try again later', 'نكزات كثيرة. حاول لاحقاً'),
  (1709, 'Nudge', 'نكزة'),
  (1710, '(.+) nudged you\.', '\1 نكزك.'),
  (1711, 'Your lesson is starting', 'درسك يبدأ الآن'),
  (1712, 'Lesson #(\d+) starts in (\d+) minutes\.', 'الدرس رقم \1 يبدأ بعد \2 دقيقة.'),
  (1713, 'Lesson #(\d+) starts in (\d+) hours\.', 'الدرس رقم \1 يبدأ بعد \2 ساعات.'),
  (1714, 'Lesson #(\d+) starts in 1 hour\.', 'الدرس رقم \1 يبدأ بعد ساعة.'),
  (1715, 'Lesson #(\d+) starts in 24 hours\.', 'الدرس رقم \1 يبدأ بعد 24 ساعة.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
