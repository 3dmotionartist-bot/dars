-- 21 Dec 2026, feature 6: group lessons (2 to 6 students), asked for by the owner on 20 Dec.
-- Run AFTER 20261220000053_batch20dec_b.sql and BEFORE merging the PR. Safe to run more than once. Deletes no data.
-- Off until Admin -> Settings -> "Group lessons" is switched on (group_lessons_enabled = false here).
--
-- How it works
-- - A tutor publishes a group lesson (group_lessons): subject, optional level, time, length, seats (2-6),
--   the smallest number of students it needs (2) and a price per student.
-- - Each student who books takes a seat. A seat is an ordinary row in lessons with group_id set, so the rules a
--   one-to-one lesson already has work per seat with no change: paying (wallet or receipt), the student's cancel and
--   refund rule, the late-cancel rule, attendance, no-show, rating, the lesson summary, the parent's view, the weekly
--   report, the tutor's earning (price minus commission per seat) and Dars refunds.
-- - At the check time (group_cutoff_hours before the start, 6 by default) a job looks at the paid seats: fewer than
--   the group's minimum -> the group is cancelled and every seat is refunded in full; otherwise it goes ahead.
-- - The tutor cancels the whole group, never one student (every seat refunded in full). A seat's time can't be moved.
-- - Group room: chat (group_lesson_messages), board through the room's private live channel
--   ("dars-room-group-<id>"), and the group call through a media server (Cloudflare Realtime SFU, edge function
--   group-call). group_call_tracks lists who sends which video and sound.
--
-- Older app builds: they don't know group lessons, can't book them and don't show them as groups. A student on an
-- old build who has a seat would see it as an ordinary lesson and could not reach the group room. So raise
-- min_app_build to the first build with group lessons BEFORE switching group_lessons_enabled on.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Settings
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values
  ('group_lessons_enabled', 'false'::jsonb),
  ('group_min_students',    '2'::jsonb),
  ('group_max_students',    '6'::jsonb),
  ('group_cutoff_hours',    '6'::jsonb),
  ('group_open_max',        '20'::jsonb)      -- open group lessons one tutor may have at a time
on conflict (key) do nothing;

create or replace function group_setting_int(p_key text, p_default int) returns int
language sql stable security definer set search_path = public as $$
  select coalesce((select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::int
                               when jsonb_typeof(value) = 'string' and (value #>> '{}') ~ '^[0-9]+$' then (value #>> '{}')::int end
                   from app_settings where key = p_key), p_default);
$$;
revoke execute on function group_setting_int(text, int) from public, anon, authenticated;

create or replace function group_lessons_on() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (value #>> '{}')::boolean from app_settings where key = 'group_lessons_enabled'), false);
$$;
revoke execute on function group_lessons_on() from public, anon;
grant execute on function group_lessons_on() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Tables
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists group_lessons (
  id            uuid primary key default gen_random_uuid(),
  number        bigint generated always as identity unique,
  tutor_id      uuid not null references tutor_profiles(user_id),
  subject_id    text references subjects(id),
  level_id      text references study_levels(id),
  title         text check (char_length(title) <= 80),
  notes         text check (char_length(notes) <= 500),
  starts_at     timestamptz not null,
  duration_min  int not null check (duration_min between 20 and 180),
  capacity      int not null check (capacity between 2 and 12),
  min_students  int not null check (min_students >= 1),
  price         numeric(10,2) not null check (price > 0),      -- per student, same unit as lessons.price
  status        text not null default 'open' check (status in ('open', 'confirmed', 'cancelled', 'done')),
  cutoff_at     timestamptz not null,
  confirmed_at  timestamptz,
  cancelled_at  timestamptz,
  cancelled_by  uuid references profiles(id),
  cancel_reason text check (char_length(cancel_reason) <= 300),
  created_at    timestamptz not null default now(),
  check (min_students <= capacity)
);
create index if not exists group_lessons_tutor on group_lessons (tutor_id, starts_at);
create index if not exists group_lessons_open on group_lessons (starts_at) where status in ('open', 'confirmed');
alter table group_lessons enable row level security;          -- read and written only through the functions below
revoke all on group_lessons from public, anon, authenticated;

alter table lessons add column if not exists group_id uuid references group_lessons(id);
create index if not exists lessons_group on lessons (group_id) where group_id is not null;
-- One live seat per student per group.
create unique index if not exists lessons_group_seat on lessons (group_id, student_id)
  where group_id is not null and status in ('pending_payment', 'confirmed');

create table if not exists group_lesson_messages (
  id         bigint generated always as identity primary key,
  group_id   uuid not null references group_lessons(id) on delete cascade,
  sender_id  uuid not null references profiles(id),
  body       text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists group_lesson_messages_group on group_lesson_messages (group_id, id);
alter table group_lesson_messages enable row level security;
revoke all on group_lesson_messages from public, anon, authenticated;

-- Who sends video and sound in a group call: one media-server session per person, its track names.
create table if not exists group_call_tracks (
  group_id   uuid not null references group_lessons(id) on delete cascade,
  user_id    uuid not null references profiles(id),
  session_id text not null check (session_id ~ '^[A-Za-z0-9_-]{8,128}$'),
  tracks     jsonb not null default '[]',
  updated_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
alter table group_call_tracks enable row level security;
revoke all on group_call_tracks from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Guards on the lessons table
-- ─────────────────────────────────────────────────────────────────────────────
-- A seat keeps the group's time; the tutor cancels the whole group, never one student.
-- The group functions below set dars.group_op = '1' for their own changes.
create or replace function lessons_group_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.group_id is null or coalesce(current_setting('dars.group_op', true), '') = '1' then return new; end if;
  if new.starts_at is distinct from old.starts_at or new.duration_min is distinct from old.duration_min then
    raise exception 'A group lesson''s time can''t be moved. The tutor can cancel the group lesson instead';
  end if;
  if new.status = 'cancelled' and old.status in ('pending_payment', 'confirmed')
     and auth.uid() is not null and auth.uid() = old.tutor_id then
    raise exception 'Cancel the whole group lesson instead of one student';
  end if;
  return new;
end $$;
revoke execute on function lessons_group_guard() from public, anon, authenticated;
drop trigger if exists lessons_group_guard on lessons;
create trigger lessons_group_guard before update of starts_at, duration_min, status on lessons
  for each row execute function lessons_group_guard();

-- Seats never wait for the tutor's approval: the tutor published the group lesson.
create or replace function lessons_need_approval() returns trigger
language plpgsql security definer set search_path = public as $$
declare hrs numeric := coalesce(setting_num('booking_request_hours'), 24);
begin
  if new.status <> 'confirmed' or new.awaiting_tutor then return new; end if;
  if new.group_id is not null then return new; end if;
  if tg_op = 'UPDATE' and old.status is distinct from 'pending_payment' then return new; end if;
  if auth.uid() is not null and auth.uid() = new.tutor_id then return new; end if;
  if not exists (select 1 from tutor_profiles where user_id = new.tutor_id and instant_booking = false) then return new; end if;
  new.awaiting_tutor := true;
  new.approval_deadline := least(now() + make_interval(mins => (hrs * 60)::int), new.starts_at);
  return new;
end $$;

-- The tutor's calendar: a group lesson (open or going ahead) holds its time even before anyone books.
create or replace function assert_slot_free(p_tutor uuid, p_start timestamptz, p_minutes int) returns void
language plpgsql security definer set search_path = public as $$
declare off int; loc timestamp; loc_end timestamp; covered boolean;
begin
  perform pg_advisory_xact_lock(2, hashtext(p_tutor::text));
  if p_start is null or p_minutes is null or p_minutes <= 0 then raise exception 'Choose a time and a length'; end if;
  if p_start < now() then raise exception 'Choose a time in the future'; end if;
  if exists (select 1 from lessons
             where tutor_id = p_tutor and status in ('pending_payment', 'confirmed')
               and tstzrange(starts_at, starts_at + make_interval(mins => duration_min))
                && tstzrange(p_start, p_start + make_interval(mins => p_minutes))) then
    raise exception 'The tutor already has a lesson at this time';
  end if;
  if exists (select 1 from group_lessons
             where tutor_id = p_tutor and status in ('open', 'confirmed')
               and tstzrange(starts_at, starts_at + make_interval(mins => duration_min))
                && tstzrange(p_start, p_start + make_interval(mins => p_minutes))) then
    raise exception 'The tutor already has a lesson at this time';
  end if;
  if not exists (select 1 from availability_slots where tutor_id = p_tutor) then
    if coalesce((select (value #>> '{}')::boolean from app_settings where key = 'bookable_without_hours'), false) then return; end if;
    raise exception 'This tutor is not taking bookings yet';
  end if;
  select tz_offset_min into off from tutor_profiles where user_id = p_tutor;
  loc := (p_start at time zone 'UTC') + make_interval(mins => coalesce(off, 180));
  loc_end := loc + make_interval(mins => p_minutes);
  select coalesce(range_agg(tsrange(g.d + s.start_time, g.d + s.end_time)) @> tsrange(loc, loc_end), false) into covered
  from generate_series((loc::date - 1)::timestamp, loc_end::date::timestamp, interval '1 day') as g(d)
  join availability_slots s on s.tutor_id = p_tutor and s.weekday = extract(dow from g.d)::int;
  if not covered then raise exception 'This time is outside the tutor''s working hours'; end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Helpers
-- ─────────────────────────────────────────────────────────────────────────────
-- Seats that count: booked and paid (confirmed), or booked and waiting for payment.
create or replace function group_seats_taken(p_group uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from lessons where group_id = p_group and status in ('pending_payment', 'confirmed');
$$;
revoke execute on function group_seats_taken(uuid) from public, anon, authenticated;

create or replace function group_seats_paid(p_group uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from lessons where group_id = p_group and status = 'confirmed';
$$;
revoke execute on function group_seats_paid(uuid) from public, anon, authenticated;

-- In the group: its tutor, or a student whose seat is paid (or the lesson already happened).
create or replace function group_member_is(p_group uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_user is not null and (
         exists (select 1 from group_lessons g where g.id = p_group and g.tutor_id = p_user)
      or exists (select 1 from lessons l where l.group_id = p_group and l.student_id = p_user
                   and l.status in ('confirmed', 'delivered', 'no_show', 'disputed')));
$$;
revoke execute on function group_member_is(uuid, uuid) from public, anon, authenticated;

create or replace function is_group_member(p_group uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select group_member_is(p_group, auth.uid());
$$;
revoke execute on function is_group_member(uuid) from public, anon;
grant execute on function is_group_member(uuid) to authenticated;

-- The name other students see: first name only.
create or replace function group_first_name(p_name text) returns text
language sql immutable set search_path = public as $$
  select coalesce(nullif(split_part(btrim(coalesce(p_name, '')), ' ', 1), ''), '—');
$$;

-- One group lesson as the app shows it. p_full adds the list of students (first names) for members.
create or replace function group_lesson_json(p_group uuid, p_full boolean default false) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', g.id, 'number', g.number, 'tutor_id', g.tutor_id, 'tutor_name', p.full_name, 'tutor_photo', nullif(p.avatar_url, ''),
    'rating', t.rating_avg, 'reviews', t.rating_count,
    'subject_id', g.subject_id, 'subject_ar', s.name_ar, 'subject_en', s.name_en,
    'level_id', g.level_id, 'level_ar', lv.name_ar, 'level_en', lv.name_en,
    'title', g.title, 'notes', g.notes, 'starts_at', g.starts_at, 'duration_min', g.duration_min,
    'capacity', g.capacity, 'min_students', g.min_students, 'price', g.price,
    'status', g.status, 'cutoff_at', g.cutoff_at, 'cancel_reason', g.cancel_reason,
    'seats_taken', group_seats_taken(g.id), 'seats_paid', group_seats_paid(g.id),
    'going_ahead', g.status = 'confirmed' or group_seats_paid(g.id) >= g.min_students,
    'my_seat', (select jsonb_build_object('lesson_id', l.id, 'number', l.number, 'status', l.status)
                from lessons l where l.group_id = g.id and l.student_id = auth.uid()
                order by (l.status in ('pending_payment', 'confirmed')) desc, l.created_at desc limit 1),
    'is_tutor', g.tutor_id = auth.uid(),
    'students', case when p_full and is_group_member(g.id) then
       coalesce((select jsonb_agg(jsonb_build_object(
                  'id', l.student_id, 'name', case when g.tutor_id = auth.uid() then sp.full_name else group_first_name(sp.full_name) end,
                  'photo', case when g.tutor_id = auth.uid() then nullif(sp.avatar_url, '') end,
                  'lesson_id', case when g.tutor_id = auth.uid() or l.student_id = auth.uid() then l.id end,
                  'status', case when g.tutor_id = auth.uid() then l.status::text end)
                  order by l.created_at)
                 from lessons l join profiles sp on sp.id = l.student_id
                 where l.group_id = g.id and l.status in ('pending_payment', 'confirmed', 'delivered', 'no_show', 'disputed')
                   and (g.tutor_id = auth.uid() or l.status <> 'pending_payment')), '[]') end)
  from group_lessons g
  join tutor_profiles t on t.user_id = g.tutor_id
  join profiles p on p.id = g.tutor_id
  left join subjects s on s.id = g.subject_id
  left join study_levels lv on lv.id = g.level_id
  where g.id = p_group;
$$;
revoke execute on function group_lesson_json(uuid, boolean) from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Tutor: publish, list, cancel
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function create_group_lesson(
  p_subject text, p_starts_at timestamptz, p_duration int, p_capacity int, p_price numeric,
  p_level text default null, p_min_students int default null, p_title text default null, p_notes text default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  u uuid := me(); g uuid;
  lo int := greatest(group_setting_int('group_min_students', 2), 2);
  hi int := least(greatest(group_setting_int('group_max_students', 6), lo), 12);
  cut int := greatest(group_setting_int('group_cutoff_hours', 6), 0);
  mn int := coalesce(p_min_students, lo);
  tt text := nullif(btrim(coalesce(p_title, '')), '');
  nt text := nullif(btrim(coalesce(p_notes, '')), '');
begin
  if not group_lessons_on() then raise exception 'Group lessons are not available yet'; end if;
  perform assert_bookable_tutor(u);
  if p_subject is null or not exists (select 1 from tutor_subjects where tutor_id = u and subject_id = p_subject) then
    raise exception 'Choose a subject you teach';
  end if;
  if p_level is not null and not exists (select 1 from study_levels where id = p_level) then raise exception 'Unknown study level'; end if;
  if p_capacity is null or p_capacity < lo or p_capacity > hi then
    raise exception 'A group lesson has between % and % students', lo, hi;
  end if;
  if mn < lo or mn > p_capacity then
    raise exception 'The smallest number of students is between % and %', lo, p_capacity;
  end if;
  if p_price is null or p_price <= 0 then raise exception 'Set a price per student'; end if;
  if p_duration is null or p_duration < 20 or p_duration > 180 then raise exception 'A lesson lasts 20 to 180 minutes'; end if;
  if p_starts_at is null or p_starts_at - make_interval(hours => cut) < now() + interval '30 minutes' then
    raise exception 'Choose a time at least % hours from now, so students can book before the check', cut + 1;
  end if;
  if (select count(*) from group_lessons where tutor_id = u and status in ('open', 'confirmed') and starts_at > now())
     >= group_setting_int('group_open_max', 20) then
    raise exception 'You already have the most group lessons open at once. Wait for one to finish or cancel one';
  end if;
  if char_length(tt) > 80 or char_length(nt) > 500 then raise exception 'The title or the note is too long'; end if;
  perform assert_slot_free(u, p_starts_at, p_duration);
  tt := contact_guard(tt, u, 'group_lesson', null, 'in a group lesson title');
  nt := contact_guard(nt, u, 'group_lesson', null, 'in a group lesson note');

  insert into group_lessons (tutor_id, subject_id, level_id, title, notes, starts_at, duration_min, capacity,
                             min_students, price, cutoff_at)
  values (u, p_subject, p_level, tt, nt, p_starts_at, p_duration, p_capacity, mn, round(p_price, 2),
          p_starts_at - make_interval(hours => cut))
  returning id into g;
  return group_lesson_json(g, true);
end $$;
revoke execute on function create_group_lesson(text, timestamptz, int, int, numeric, text, int, text, text) from public, anon;
grant execute on function create_group_lesson(text, timestamptz, int, int, numeric, text, int, text, text) to authenticated;

-- The tutor's group lessons (coming first, then the last 30 days).
create or replace function my_group_lessons() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(group_lesson_json(x.id, true) order by x.upcoming desc, x.starts_at), '[]')
  from (select id, starts_at, starts_at + make_interval(mins => duration_min) > now() as upcoming
        from group_lessons
        where tutor_id = auth.uid() and starts_at > now() - interval '30 days'
        order by starts_at desc limit 100) x;
$$;
revoke execute on function my_group_lessons() from public, anon;
grant execute on function my_group_lessons() to authenticated;

-- Cancels a group and every live seat, refunding each student in full. p_why: 'tutor', 'not_enough' or 'admin'.
create or replace function group_cancel_internal(p_group uuid, p_why text, p_by uuid, p_reason text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record; amt numeric; n int := 0; had_paid boolean := false; paid_n int;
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

create or replace function cancel_group_lesson(p_group uuid, p_reason text default null) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := me(); g group_lessons%rowtype; n int; why text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or g.tutor_id <> u then raise exception 'Group lesson not found'; end if;
  if g.status not in ('open', 'confirmed') then raise exception 'This group lesson can no longer be cancelled'; end if;
  if now() >= g.starts_at then raise exception 'This lesson has started, so the tutor can no longer cancel it'; end if;
  if char_length(why) > 300 then raise exception 'The reason is too long'; end if;
  why := contact_guard(why, u, 'group_lesson', g.id::text, 'in a cancel reason');
  n := group_cancel_internal(g.id, 'tutor', u, why);
  return jsonb_build_object('cancelled_seats', n);
end $$;
revoke execute on function cancel_group_lesson(uuid, text) from public, anon;
grant execute on function cancel_group_lesson(uuid, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Students: find and book a seat
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function open_group_lessons(p_subject text default null, p_level text default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when not group_lessons_on() then '[]'::jsonb else
    coalesce((select jsonb_agg(group_lesson_json(x.id, false) order by x.starts_at)
              from (select g.id, g.starts_at from group_lessons g
                    join tutor_profiles t on t.user_id = g.tutor_id and t.verification = 'approved'
                    join profiles p on p.id = g.tutor_id and p.status = 'active'
                    where g.status in ('open', 'confirmed') and g.starts_at > now()
                      and (g.status = 'confirmed' or g.cutoff_at > now())
                      and (p_subject is null or g.subject_id = p_subject)
                      and (p_level is null or g.level_id is null or g.level_id = p_level)
                      and g.tutor_id <> coalesce(auth.uid(), '00000000-0000-0000-0000-000000000000'::uuid)
                    order by g.starts_at limit 100) x), '[]') end;
$$;
revoke execute on function open_group_lessons(text, text) from public, anon;
grant execute on function open_group_lessons(text, text) to authenticated;

-- One group: anyone signed in sees the card; members also see who is in it (first names).
create or replace function group_lesson(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g group_lessons%rowtype;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null then raise exception 'Group lesson not found'; end if;
  if g.tutor_id <> auth.uid() and not is_group_member(g.id)
     and not exists (select 1 from lessons where group_id = g.id and student_id = auth.uid())
     and (g.status not in ('open', 'confirmed') or not group_lessons_on()) then
    raise exception 'Group lesson not found';
  end if;
  return group_lesson_json(g.id, true);
end $$;
revoke execute on function group_lesson(uuid) from public, anon;
grant execute on function group_lesson(uuid) to authenticated;

-- Book one seat. Pays like book_lesson: Dars balance first, the rest by card or transfer receipt.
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

-- The student's group lessons (seat lesson ids included), for the lessons list.
create or replace function my_group_seats() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('lesson_id', l.id, 'group_id', l.group_id, 'group_number', g.number,
           'title', g.title, 'capacity', g.capacity, 'min_students', g.min_students, 'group_status', g.status,
           'seats_paid', group_seats_paid(g.id), 'cutoff_at', g.cutoff_at) order by l.starts_at), '[]')
  from lessons l join group_lessons g on g.id = l.group_id
  where l.student_id = auth.uid() and l.starts_at > now() - interval '60 days';
$$;
revoke execute on function my_group_seats() from public, anon;
grant execute on function my_group_seats() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. The check before the start, and closing finished groups (every 5 minutes)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function check_group_lessons(p_now timestamptz default now()) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g record; n int := 0; paid int;
begin
  for g in select * from group_lessons where status = 'open' and cutoff_at <= p_now order by cutoff_at for update skip locked loop
    paid := group_seats_paid(g.id);
    if paid < g.min_students then
      perform group_cancel_internal(g.id, 'not_enough', null, null);
    else
      update group_lessons set status = 'confirmed', confirmed_at = p_now where id = g.id;
      perform push_notification(g.tutor_id, 'Group lesson goes ahead',
        'Group lesson #' || g.number || ' has ' || paid || ' students and goes ahead.',
        jsonb_build_object('type', 'group_confirmed', 'group_id', g.id, 'title_ar', 'الدرس الجماعي قائم',
          'body_ar', 'في الدرس الجماعي رقم ' || g.number || ' ' || paid || ' طلاب، وهو قائم في موعده.'));
    end if;
    n := n + 1;
  end loop;
  -- Finished: a day after the end, when no seat is still open.
  update group_lessons gg set status = 'done'
   where gg.status = 'confirmed' and gg.starts_at + make_interval(mins => gg.duration_min) < p_now - interval '1 day'
     and not exists (select 1 from lessons l where l.group_id = gg.id and l.status in ('pending_payment', 'confirmed'));
  return n;
end $$;
revoke execute on function check_group_lessons(timestamptz) from public, anon, authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'dars-group-lessons';
    perform cron.schedule('dars-group-lessons', '*/5 * * * *', 'select public.check_group_lessons()');
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. In the lesson: room, attendance, chat, delivered, summary
-- ─────────────────────────────────────────────────────────────────────────────
-- What the room needs: the group, my seat (students), everyone's first name, and whether video is set up.
create or replace function group_room_info(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare g group_lessons%rowtype;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or not is_group_member(g.id) then raise exception 'Group lesson not found' using errcode = '42501'; end if;
  return group_lesson_json(g.id, true) || jsonb_build_object(
    'channel', 'dars-room-group-' || g.id::text,
    'members', (select coalesce(jsonb_agg(x), '[]') from (
        select jsonb_build_object('id', g.tutor_id, 'name', (select full_name from profiles where id = g.tutor_id), 'role', 'tutor') as x
        union all
        select jsonb_build_object('id', l.student_id,
                 'name', case when g.tutor_id = auth.uid() then p.full_name else group_first_name(p.full_name) end, 'role', 'student')
        from lessons l join profiles p on p.id = l.student_id
        where l.group_id = g.id and l.status in ('confirmed', 'delivered', 'no_show', 'disputed')) m));
end $$;
revoke execute on function group_room_info(uuid) from public, anon;
grant execute on function group_room_info(uuid) to authenticated;

-- Attendance: a student counts on their own seat; the tutor counts on every paid seat (the no-show rules).
create or replace function log_group_attendance(p_group uuid, p_event text, p_device text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or not is_group_member(g.id) then raise exception 'Group lesson not found' using errcode = '42501'; end if;
  for s in select id from lessons where group_id = g.id and status in ('confirmed', 'delivered', 'no_show', 'disputed')
             and (g.tutor_id = auth.uid() or student_id = auth.uid()) loop
    perform log_lesson_attendance(s.id, p_event, p_device);
  end loop;
end $$;
revoke execute on function log_group_attendance(uuid, text, text) from public, anon;
grant execute on function log_group_attendance(uuid, text, text) to authenticated;

-- Group chat: members only, the contact filter on every message, at most 20 messages a minute each.
create or replace function send_group_message(p_group uuid, p_body text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); b text := btrim(coalesce(p_body, '')); r group_lesson_messages%rowtype; g group_lessons%rowtype;
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into g from group_lessons where id = p_group;
  if g.id is null or not is_group_member(g.id) then raise exception 'Group lesson not found' using errcode = '42501'; end if;
  if g.status = 'cancelled' then raise exception 'This group lesson is cancelled'; end if;
  if char_length(b) = 0 or char_length(b) > 1000 then raise exception 'Write a message (up to 1000 characters)'; end if;
  if (select count(*) from group_lesson_messages where group_id = g.id and sender_id = u and created_at > now() - interval '1 minute') >= 20 then
    raise exception 'Too many messages. Wait a moment';
  end if;
  b := contact_guard(b, u, 'group_lesson', g.id::text, 'in a group lesson chat');
  insert into group_lesson_messages (group_id, sender_id, body) values (g.id, u, b) returning * into r;
  return jsonb_build_object('id', r.id, 'sender_id', r.sender_id, 'body', r.body, 'created_at', r.created_at);
end $$;
revoke execute on function send_group_message(uuid, text) from public, anon;
grant execute on function send_group_message(uuid, text) to authenticated;

create or replace function group_messages(p_group uuid, p_after bigint default 0) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_group_member(p_group) then raise exception 'Group lesson not found' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'sender_id', m.sender_id, 'body', m.body, 'created_at', m.created_at) order by m.id)
                   from (select * from group_lesson_messages where group_id = p_group and id > coalesce(p_after, 0)
                         order by id desc limit 200) m), '[]');
end $$;
revoke execute on function group_messages(uuid, bigint) from public, anon;
grant execute on function group_messages(uuid, bigint) to authenticated;

-- The tutor marks the whole group delivered (each paid seat, after the start).
create or replace function mark_group_delivered(p_group uuid) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record; n int := 0;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or g.tutor_id <> me() then raise exception 'Group lesson not found'; end if;
  if now() < g.starts_at then raise exception 'The lesson has not started yet'; end if;
  for s in select id from lessons where group_id = g.id and status = 'confirmed' loop
    perform mark_lesson_delivered(s.id);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function mark_group_delivered(uuid) from public, anon;
grant execute on function mark_group_delivered(uuid) to authenticated;

-- One summary for the whole group, saved on every seat (each student and parent gets it as usual).
create or replace function save_group_summary(p_group uuid, p_text text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record; n int := 0;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or g.tutor_id <> auth.uid() then raise exception 'Group lesson not found'; end if;
  for s in select id from lessons where group_id = g.id and status in ('confirmed', 'delivered') loop
    perform save_lesson_summary(s.id, p_text);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'You can write a summary after the lesson starts'; end if;
  return n;
end $$;
revoke execute on function save_group_summary(uuid, text) from public, anon;
grant execute on function save_group_summary(uuid, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. Group call (media server): who sends what
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function group_call_publish(p_group uuid, p_session text, p_tracks jsonb) returns void
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or not is_group_member(g.id) then raise exception 'Group lesson not found' using errcode = '42501'; end if;
  if g.status not in ('open', 'confirmed', 'done')
     or now() < g.starts_at - interval '15 minutes' or now() > g.starts_at + make_interval(mins => g.duration_min) + interval '2 hours' then
    raise exception 'The group room is open from 15 minutes before the start';
  end if;
  if p_session is null or p_session !~ '^[A-Za-z0-9_-]{8,128}$' then raise exception 'Bad session'; end if;
  if jsonb_typeof(coalesce(p_tracks, '[]')) <> 'array' or jsonb_array_length(coalesce(p_tracks, '[]')) > 4 then raise exception 'Bad tracks'; end if;
  insert into group_call_tracks (group_id, user_id, session_id, tracks, updated_at)
  values (g.id, auth.uid(), p_session, coalesce(p_tracks, '[]'), now())
  on conflict (group_id, user_id) do update set session_id = excluded.session_id, tracks = excluded.tracks, updated_at = now();
end $$;
revoke execute on function group_call_publish(uuid, text, jsonb) from public, anon;
grant execute on function group_call_publish(uuid, text, jsonb) to authenticated;

create or replace function group_call_leave(p_group uuid) returns void
language sql volatile security definer set search_path = public as $$
  delete from group_call_tracks where group_id = p_group and user_id = auth.uid();
$$;
revoke execute on function group_call_leave(uuid) from public, anon;
grant execute on function group_call_leave(uuid) to authenticated;

create or replace function group_call_peers(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_group_member(p_group) then raise exception 'Group lesson not found' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', c.user_id, 'session_id', c.session_id, 'tracks', c.tracks,
                    'updated_at', c.updated_at))
                   from group_call_tracks c
                   where c.group_id = p_group and c.user_id <> auth.uid() and c.updated_at > now() - interval '3 hours'
                     and group_member_is(p_group, c.user_id)), '[]');
end $$;
revoke execute on function group_call_peers(uuid) from public, anon;
grant execute on function group_call_peers(uuid) to authenticated;

-- The edge function asks before pulling someone's video: that session belongs to a member of the same group.
create or replace function group_call_session_ok(p_group uuid, p_session text) returns boolean
language sql stable security definer set search_path = public as $$
  select is_group_member(p_group)
     and exists (select 1 from group_call_tracks c where c.group_id = p_group and c.session_id = p_session
                   and group_member_is(p_group, c.user_id));
$$;
revoke execute on function group_call_session_ok(uuid, text) from public, anon;
grant execute on function group_call_session_ok(uuid, text) to authenticated;

-- The edge function group-call asks these with the caller's own sign-in before it talks to the media server.
-- Allowed: a member, the group not cancelled, from 15 minutes before the start until 2 hours after the end.
create or replace function group_call_allowed(p_group uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_group_member(p_group)
     and exists (select 1 from group_lessons g where g.id = p_group and g.status in ('open', 'confirmed', 'done')
                   and now() >= g.starts_at - interval '15 minutes'
                   and now() <= g.starts_at + make_interval(mins => g.duration_min) + interval '2 hours');
$$;
revoke execute on function group_call_allowed(uuid) from public, anon;
grant execute on function group_call_allowed(uuid) to authenticated;

-- The caller's own media-server session in this group (only its owner may add, change or close its tracks).
create or replace function group_call_owns(p_group uuid, p_session text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from group_call_tracks where group_id = p_group and user_id = auth.uid() and session_id = p_session);
$$;
revoke execute on function group_call_owns(uuid, text) from public, anon;
grant execute on function group_call_owns(uuid, text) to authenticated;

-- The room's private live channels: dars-room-group-<id> and dars-call-group-<id> for members.
create or replace function realtime_can_join(p_topic text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  t text := coalesce(p_topic, '');
  room text;
begin
  if t like 'priv:%' then t := substring(t from 6); end if;
  if me is null or t = '' or length(t) > 120 then return false; end if;
  if t = 'dars-' || me::text or t = 'dars-wallet-' || me::text then return true; end if;
  if t = 'admin-monitor' then return is_admin(); end if;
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
  if room like 'group-%' then
    room := substring(room from 7);
    if room !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
    return is_group_member(room::uuid);
  end if;
  if room !~ '^[a-zA-Z0-9-]{8,64}$' then return false; end if;
  return exists (
    select 1 from messages m join conversations c on c.id = m.conversation_id
     where m.kind = 'call' and m.body in ('video:' || room, 'voice:' || room, 'meet:' || room)
       and me in (c.student_id, c.tutor_id));
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 10. Notices: the tutor gets one reminder and one summary prompt per group, not one per student
-- ─────────────────────────────────────────────────────────────────────────────
-- The seat that speaks for the group to the tutor: the lowest-numbered paid seat.
create or replace function group_lead_seat(p_lesson uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select l.group_id is null
      or not exists (select 1 from lessons o where o.group_id = l.group_id and o.status in ('confirmed', 'delivered')
                       and not o.awaiting_tutor and o.number < l.number)
  from lessons l where l.id = p_lesson;
$$;
revoke execute on function group_lead_seat(uuid) from public, anon, authenticated;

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
        and (p.uid = l.student_id or group_lead_seat(l.id))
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
    perform push_notification(r.user_id, 'Lesson reminder',
                              case when g.id is not null then 'Group lesson #' || g.number else 'Lesson #' || l.number end
                                || ' starts in ' || v_in || '.',
                              jsonb_build_object('type', 'reminder', 'lesson_id', l.id, 'kind', case r.minutes when 1440 then '24h' when 60 then '1h' when 10 then '10m' else r.minutes || 'm' end,
                                                 'minutes', r.minutes, 'starts_at', l.starts_at)
                                || case when g.id is not null then jsonb_build_object('group_id', g.id) else '{}'::jsonb end)
    from lessons l left join group_lessons g on g.id = l.group_id where l.id = r.lesson_id;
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
      and (p.uid = l.student_id or group_lead_seat(l.id))
    on conflict do nothing
    returning lesson_id, user_id
  loop
    select case when g.id is not null then 'الدرس الجماعي رقم ' || g.number else 'الدرس رقم ' || l.number end
             || ' يبدأ الآن. افتح درس للدخول.' into v_ar
    from lessons l left join group_lessons g on g.id = l.group_id where l.id = r.lesson_id;
    perform push_notification(r.user_id, 'Your lesson is starting',
                              case when g.id is not null then 'Group lesson #' || g.number else 'Lesson #' || l.number end
                                || ' starts now. Open Dars to join.',
                              jsonb_build_object('type', 'lesson_start', 'lesson_id', l.id, 'starts_at', l.starts_at,
                                                 'urgent', true, 'title_ar', 'درسك يبدأ الآن', 'body_ar', v_ar)
                                || case when g.id is not null then jsonb_build_object('group_id', g.id) else '{}'::jsonb end)
    from lessons l left join group_lessons g on g.id = l.group_id where l.id = r.lesson_id;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function send_lesson_followups() returns int
language plpgsql security definer set search_path = public as $$
declare l record; n int := 0;
begin
  -- Student: 24 hours after the end, not rated yet.
  for l in
    select x.*, p.full_name as tutor_name from lessons x join profiles p on p.id = x.tutor_id
    where x.status in ('confirmed', 'delivered')
      and x.starts_at + make_interval(mins => x.duration_min) between now() - interval '72 hours' and now() - interval '24 hours'
      and not exists (select 1 from reviews r where r.lesson_id = x.id)
      and not exists (select 1 from lesson_followups f where f.lesson_id = x.id and f.kind = 'rate')
  loop
    insert into lesson_followups (lesson_id, kind) values (l.id, 'rate') on conflict do nothing;
    perform push_notification(l.student_id, 'How was your lesson?',
      'Rate lesson #' || l.number || ' with ' || coalesce(nullif(btrim(l.tutor_name), ''), 'your tutor') || ' in one tap.',
      jsonb_build_object('type', 'rate_lesson', 'lesson_id', l.id));
    n := n + 1;
  end loop;
  -- Tutor: 30 minutes after the end, no summary yet (a group: once, on its lead seat).
  for l in
    select x.*, g.number as group_number from lessons x left join group_lessons g on g.id = x.group_id
    where x.status in ('confirmed', 'delivered')
      and x.starts_at + make_interval(mins => x.duration_min) between now() - interval '72 hours' and now() - interval '30 minutes'
      and coalesce(btrim(x.summary), '') = ''
      and not exists (select 1 from lesson_followups f where f.lesson_id = x.id and f.kind = 'summary')
      and group_lead_seat(x.id)
  loop
    insert into lesson_followups (lesson_id, kind) values (l.id, 'summary') on conflict do nothing;
    perform push_notification(l.tutor_id, 'Write the lesson summary',
      case when l.group_id is not null
           then 'Group lesson #' || l.group_number || ': one short summary goes to every student in the group.'
           else 'Lesson #' || l.number || ': a short summary helps your student remember what to practise.' end,
      jsonb_build_object('type', 'lesson_summary', 'lesson_id', l.id)
        || case when l.group_id is not null then jsonb_build_object('group_id', l.group_id) else '{}'::jsonb end);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 11. Admin
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_group_lessons() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', g.id, 'number', g.number, 'tutor_id', g.tutor_id, 'tutor_name', p.full_name,
      'subject_id', g.subject_id, 'level_id', g.level_id, 'title', g.title,
      'starts_at', g.starts_at, 'duration_min', g.duration_min, 'capacity', g.capacity, 'min_students', g.min_students,
      'price', g.price, 'status', g.status, 'cutoff_at', g.cutoff_at, 'cancel_reason', g.cancel_reason,
      'seats_taken', group_seats_taken(g.id), 'seats_paid', group_seats_paid(g.id),
      'messages', (select count(*) from group_lesson_messages m where m.group_id = g.id))
      order by g.starts_at desc)
    from (select * from group_lessons order by starts_at desc limit 500) g
    join profiles p on p.id = g.tutor_id), '[]'::jsonb);
end $$;
revoke execute on function admin_group_lessons() from public, anon;
grant execute on function admin_group_lessons() to authenticated;

create or replace function admin_cancel_group_lesson(p_group uuid, p_note text default null) returns int
language plpgsql volatile security definer set search_path = public as $$
declare n int;
begin
  perform require_admin();
  if not exists (select 1 from group_lessons where id = p_group and status in ('open', 'confirmed')) then
    raise exception 'This group lesson can no longer be cancelled';
  end if;
  n := group_cancel_internal(p_group, 'admin', auth.uid(), nullif(btrim(coalesce(p_note, '')), ''));
  perform audit('cancel_group_lesson', p_group::text, jsonb_build_object('seats', n, 'note', p_note));
  return n;
end $$;
revoke execute on function admin_cancel_group_lesson(uuid, text) from public, anon;
grant execute on function admin_cancel_group_lesson(uuid, text) to authenticated;

-- The chat of one group (reports and disputes).
create or replace function admin_group_messages(p_group uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'sender', p.full_name, 'body', m.body, 'created_at', m.created_at) order by m.id)
                   from group_lesson_messages m join profiles p on p.id = m.sender_id where m.group_id = p_group), '[]');
end $$;
revoke execute on function admin_group_messages(uuid) from public, anon;
grant execute on function admin_group_messages(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 12. Arabic for the new server texts (refusals and notification titles)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2601, 'Group lessons are not available yet', 'الدروس الجماعية غير متاحة بعد'),
  (2602, 'Choose a subject you teach', 'اختر مادة تدرّسها'),
  (2603, 'Unknown study level', 'مرحلة دراسية غير معروفة'),
  (2604, 'A group lesson has between (.+) and (.+) students', 'يضم الدرس الجماعي بين \1 و\2 طلاب'),
  (2605, 'The smallest number of students is between (.+) and (.+)', 'أقل عدد من الطلاب بين \1 و\2'),
  (2606, 'Set a price per student', 'حدّد السعر لكل طالب'),
  (2607, 'A lesson lasts 20 to 180 minutes', 'مدة الدرس من 20 إلى 180 دقيقة'),
  (2608, 'Choose a time at least (.+) hours from now, so students can book before the check', 'اختر موعداً بعد \1 ساعات على الأقل من الآن، ليتمكن الطلاب من الحجز قبل موعد التحقق'),
  (2609, 'You already have the most group lessons open at once\. Wait for one to finish or cancel one', 'لديك أكبر عدد مسموح من الدروس الجماعية المفتوحة. انتظر انتهاء أحدها أو ألغِ واحداً'),
  (2610, 'The title or the note is too long', 'العنوان أو الملاحظة أطول من المسموح'),
  (2611, 'Group lesson not found', 'الدرس الجماعي غير موجود'),
  (2612, 'This group lesson can no longer be cancelled', 'لم يعد ممكناً إلغاء هذا الدرس الجماعي'),
  (2613, 'The reason is too long', 'السبب أطول من المسموح'),
  (2614, 'This group lesson is closed for booking', 'الحجز في هذا الدرس الجماعي مغلق'),
  (2615, 'You already have a seat in this group lesson', 'لديك مقعد في هذا الدرس الجماعي'),
  (2616, 'This group lesson is full', 'هذا الدرس الجماعي مكتمل'),
  (2617, 'This group lesson is for another study level', 'هذا الدرس الجماعي لمرحلة دراسية أخرى'),
  (2618, 'A group lesson''s time can''t be moved\. The tutor can cancel the group lesson instead', 'لا يمكن تغيير موعد الدرس الجماعي. يمكن للمعلّم إلغاء الدرس الجماعي بدلاً من ذلك'),
  (2619, 'Cancel the whole group lesson instead of one student', 'ألغِ الدرس الجماعي كله بدلاً من طالب واحد'),
  (2620, 'This group lesson is cancelled', 'هذا الدرس الجماعي ملغى'),
  (2621, 'Write a message \(up to 1000 characters\)', 'اكتب رسالة (حتى 1000 حرف)'),
  (2622, 'Too many messages\. Wait a moment', 'رسائل كثيرة. انتظر قليلاً'),
  (2623, 'The group room is open from 15 minutes before the start', 'تفتح غرفة الدرس الجماعي قبل البداية بـ15 دقيقة'),
  (2624, 'Bad session', 'جلسة غير صالحة'),
  (2625, 'Bad tracks', 'بيانات صوت وصورة غير صالحة'),
  (2626, 'New student in a group lesson', 'طالب جديد في درس جماعي'),
  (2627, 'Group lesson cancelled', 'أُلغي الدرس الجماعي'),
  (2628, 'Group lesson goes ahead', 'الدرس الجماعي قائم')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
