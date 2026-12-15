-- Batch 10 (15 Dec 2026): after the lesson, and live help.
--   14.7  «ساعات المناوبة» duty hours for live help: a tutor sets weekly hours in which live-help requests reach
--         them by themselves (no need to switch "available" on). Do-not-disturb still pauses them.
--   14.6  participation meter: the tutor's room measures who talked and who wrote on the board and in the notes;
--         the totals of each lesson are saved for the tutor only (the student and the parent never see them).
--   14.5  the AI first draft of the lesson report: only the switches and places for it. It stays OFF
--         (app setting 'ai_report_enabled' = false) until the owner picks an AI provider that works from Syria,
--         sets a monthly limit and adds its key as a Supabase secret. Nothing is recorded or sent anywhere now.
-- Safe to run more than once; deletes no data. Old app versions keep working: create_live_request keeps its
-- arguments, and everything else is new.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Duty hours (14.7)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists tutor_duty_slots (
  id         uuid primary key default gen_random_uuid(),
  tutor_id   uuid not null references tutor_profiles(user_id) on delete cascade,
  weekday    int not null check (weekday between 0 and 6),   -- 0 = Sunday … 6 = Saturday, in the tutor's own time
  start_time time not null,
  end_time   time not null                                    -- 24:00 = the end of the day
);
create index if not exists tutor_duty_slots_tutor on tutor_duty_slots (tutor_id, weekday);
alter table tutor_duty_slots enable row level security;
drop policy if exists own_duty_read on tutor_duty_slots;
create policy own_duty_read on tutor_duty_slots for select to authenticated using (tutor_id = (select auth.uid()) or (select is_admin()));
revoke insert, update, delete on tutor_duty_slots from anon, authenticated;
grant select on tutor_duty_slots to authenticated;

-- Replace my weekly duty hours (same shape as set_working_hours). An empty list = no duty hours.
-- p_slots = [{"weekday":0..6, "start":"16:00", "end":"20:00"}, ...]
create or replace function set_duty_hours(p_tz_offset int, p_slots jsonb) returns void
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); e jsonb; s time; t time;
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not exists (select 1 from tutor_profiles where user_id = u) then raise exception 'Tutors only'; end if;
  if p_tz_offset is null or p_tz_offset < -720 or p_tz_offset > 840 then raise exception 'Invalid time zone'; end if;
  if jsonb_typeof(coalesce(p_slots, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_slots, '[]'::jsonb)) > 28 then
    raise exception 'Too many duty periods';
  end if;
  for e in select * from jsonb_array_elements(coalesce(p_slots, '[]'::jsonb)) loop
    if coalesce((e->>'weekday')::int, -1) not between 0 and 6 then raise exception 'Invalid day'; end if;
    s := (e->>'start')::time; t := (e->>'end')::time;
    if t <= s and (e->>'end') not in ('24:00', '24:00:00') then raise exception 'Each period must end after it starts'; end if;
  end loop;
  update tutor_profiles set tz_offset_min = p_tz_offset where user_id = u;
  delete from tutor_duty_slots where tutor_id = u;
  for e in select * from jsonb_array_elements(coalesce(p_slots, '[]'::jsonb)) loop
    insert into tutor_duty_slots (tutor_id, weekday, start_time, end_time)
    values (u, (e->>'weekday')::int, (e->>'start')::time, (e->>'end')::time);
  end loop;
end $$;
revoke execute on function set_duty_hours(int, jsonb) from public, anon;
grant execute on function set_duty_hours(int, jsonb) to authenticated;

-- Is this tutor inside one of their duty periods at p_at (their own time zone)?
create or replace function tutor_on_duty(p_tutor uuid, p_at timestamptz default now()) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from tutor_profiles tp join tutor_duty_slots d on d.tutor_id = tp.user_id
    where tp.user_id = p_tutor
      and d.weekday = extract(dow from (p_at at time zone 'UTC') + make_interval(mins => tp.tz_offset_min))::int
      and ((p_at at time zone 'UTC') + make_interval(mins => tp.tz_offset_min))::time >= d.start_time
      and ((p_at at time zone 'UTC') + make_interval(mins => tp.tz_offset_min))::time < d.end_time);  -- 24:00 ends the day
$$;
revoke execute on function tutor_on_duty(uuid, timestamptz) from public, anon;
grant execute on function tutor_on_duty(uuid, timestamptz) to authenticated;

-- Live-help requests reach a tutor who switched "available" on, or who is on duty right now; never during
-- do-not-disturb. (Arguments unchanged, so older apps call it as before.)
create or replace function create_live_request(
  p_subject text, p_level text default null, p_body text default null,
  p_voice_url text default null, p_voice_sec int default null, p_photo_url text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare u uuid := me(); q uuid; t record; body text := nullif(trim(p_body), '');
begin
  if (select count(*) from live_requests where student_id = u and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'You have reached the limit of live requests for now. Try again later.';
  end if;
  update live_requests set status = 'cancelled' where student_id = u and status = 'open';
  insert into live_requests (student_id, subject_id, level_id, body, voice_url, voice_sec, photo_url, expires_at)
  values (u, p_subject, coalesce(p_level, (select level_id from profiles where id = u)), mask_contacts(body),
          p_voice_url, p_voice_sec, p_photo_url, now() + make_interval(secs => setting_num('live_request_seconds')))
  returning id into q;
  if body is not null then perform flag_live_request_internal(q, u, body); end if;

  for t in
    select tp.user_id from tutor_profiles tp join profiles p on p.id = tp.user_id
    where tp.verification = 'approved' and p.status = 'active'
      and (tp.available_now or tutor_on_duty(tp.user_id))
      and (tp.dnd_until is null or tp.dnd_until < now())
      and (p_subject is null or exists (select 1 from tutor_subjects s where s.tutor_id = tp.user_id and s.subject_id = p_subject))
  loop
    perform push_notification(t.user_id, 'Real time request!', 'A student would like to connect with you.', jsonb_build_object('live_request_id', q, 'urgent', true));
  end loop;
  return q;
end $$;

-- For the student's live-help screen: how many tutors of this subject are ready now (switched on or on duty,
-- not in do-not-disturb), and when the next duty period of such a tutor starts (within a week).
create or replace function live_help_now(p_subject text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ready int; nxt timestamptz; r record; loc timestamp; d int; cand timestamptz;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select count(*) into ready from tutor_profiles tp join profiles p on p.id = tp.user_id
  where tp.verification = 'approved' and p.status = 'active'
    and (tp.available_now or tutor_on_duty(tp.user_id))
    and (tp.dnd_until is null or tp.dnd_until < now())
    and (p_subject is null or exists (select 1 from tutor_subjects s where s.tutor_id = tp.user_id and s.subject_id = p_subject));
  for r in
    select ds.weekday, ds.start_time, tp.tz_offset_min from tutor_duty_slots ds
    join tutor_profiles tp on tp.user_id = ds.tutor_id join profiles p on p.id = tp.user_id
    where tp.verification = 'approved' and p.status = 'active'
      and (p_subject is null or exists (select 1 from tutor_subjects s where s.tutor_id = tp.user_id and s.subject_id = p_subject))
  loop
    loc := (now() at time zone 'UTC') + make_interval(mins => r.tz_offset_min);
    for d in 0..7 loop
      if extract(dow from loc::date + d)::int = r.weekday then
        cand := ((loc::date + d) + r.start_time - make_interval(mins => r.tz_offset_min)) at time zone 'UTC';
        if cand > now() then
          if nxt is null or cand < nxt then nxt := cand; end if;
          exit;
        end if;
      end if;
    end loop;
  end loop;
  return jsonb_build_object('ready', ready, 'next_duty', nxt);
end $$;
revoke execute on function live_help_now(text) from public, anon;
grant execute on function live_help_now(text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Participation meter (14.6): tutor only
-- ─────────────────────────────────────────────────────────────────────────────
-- One row per time the tutor's app was in the lesson room (a new session after leaving and coming back), so the
-- totals add up without counting anything twice.
create table if not exists lesson_participation (
  lesson_id        uuid not null references lessons(id) on delete cascade,
  session_id       text not null check (char_length(session_id) between 4 and 64),
  tutor_talk_sec   int not null default 0 check (tutor_talk_sec between 0 and 21600),
  student_talk_sec int not null default 0 check (student_talk_sec between 0 and 21600),
  room_sec         int not null default 0 check (room_sec between 0 and 21600),
  tutor_board      int not null default 0 check (tutor_board between 0 and 100000),
  student_board    int not null default 0 check (student_board between 0 and 100000),
  tutor_chars      int not null default 0 check (tutor_chars between 0 and 1000000),
  student_chars    int not null default 0 check (student_chars between 0 and 1000000),
  updated_at       timestamptz not null default now(),
  primary key (lesson_id, session_id)
);
alter table lesson_participation enable row level security;   -- no policies: read and written only by the functions below
revoke all on lesson_participation from anon, authenticated;

-- The tutor's room saves this session's totals (every minute and when leaving).
create or replace function save_lesson_participation(p_lesson uuid, p_session text, p_data jsonb) returns void
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); l lessons%rowtype;
  cap constant int := 21600;   -- six hours
  ts int; ss int; rs int; tb int; sb int; tc int; sc int;
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  if l.status not in ('confirmed', 'delivered') then raise exception 'Lesson not found'; end if;
  if coalesce(char_length(p_session), 0) not between 4 and 64 then raise exception 'Invalid session'; end if;
  ts := least(greatest(coalesce((p_data->>'tutor_talk_sec')::int, 0), 0), cap);
  ss := least(greatest(coalesce((p_data->>'student_talk_sec')::int, 0), 0), cap);
  rs := least(greatest(coalesce((p_data->>'room_sec')::int, 0), 0), cap);
  tb := least(greatest(coalesce((p_data->>'tutor_board')::int, 0), 0), 100000);
  sb := least(greatest(coalesce((p_data->>'student_board')::int, 0), 0), 100000);
  tc := least(greatest(coalesce((p_data->>'tutor_chars')::int, 0), 0), 1000000);
  sc := least(greatest(coalesce((p_data->>'student_chars')::int, 0), 0), 1000000);
  insert into lesson_participation as x (lesson_id, session_id, tutor_talk_sec, student_talk_sec, room_sec,
                                         tutor_board, student_board, tutor_chars, student_chars, updated_at)
  values (l.id, p_session, ts, ss, rs, tb, sb, tc, sc, now())
  on conflict (lesson_id, session_id) do update set
    -- totals of one session only grow (a late, older save never lowers them)
    tutor_talk_sec = greatest(x.tutor_talk_sec, excluded.tutor_talk_sec),
    student_talk_sec = greatest(x.student_talk_sec, excluded.student_talk_sec),
    room_sec = greatest(x.room_sec, excluded.room_sec),
    tutor_board = greatest(x.tutor_board, excluded.tutor_board),
    student_board = greatest(x.student_board, excluded.student_board),
    tutor_chars = greatest(x.tutor_chars, excluded.tutor_chars),
    student_chars = greatest(x.student_chars, excluded.student_chars),
    updated_at = now();
end $$;
revoke execute on function save_lesson_participation(uuid, text, jsonb) from public, anon;
grant execute on function save_lesson_participation(uuid, text, jsonb) to authenticated;

-- The lesson's totals: only its tutor (and a Dars admin) may read them.
create or replace function lesson_participation_totals(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); l lessons%rowtype; j jsonb;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or (l.tutor_id <> u and not is_admin()) then raise exception 'Lesson not found'; end if;
  select jsonb_build_object(
           'tutor_talk_sec', coalesce(sum(tutor_talk_sec), 0), 'student_talk_sec', coalesce(sum(student_talk_sec), 0),
           'room_sec', coalesce(sum(room_sec), 0),
           'tutor_board', coalesce(sum(tutor_board), 0), 'student_board', coalesce(sum(student_board), 0),
           'tutor_chars', coalesce(sum(tutor_chars), 0), 'student_chars', coalesce(sum(student_chars), 0),
           'sessions', count(*))
    into j from lesson_participation where lesson_id = l.id;
  return j;
end $$;
revoke execute on function lesson_participation_totals(uuid) from public, anon;
grant execute on function lesson_participation_totals(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. AI first draft of the lesson report (14.5): places and switches only, OFF
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('ai_report_enabled', 'false'::jsonb) on conflict (key) do nothing;

-- Each person opts in for themselves; a draft may be made only when both people of a lesson said yes.
alter table profiles add column if not exists ai_report_ok boolean not null default false;
-- The draft lands here (written later by a server function with the provider's key); the tutor edits it in the
-- report screen, and only the tutor's own text is ever sent to the student (save_lesson_summary).
alter table lessons add column if not exists ai_draft text check (char_length(ai_draft) <= 4000);
alter table lessons add column if not exists ai_draft_at timestamptz;

-- The AI report is switched on by the Dars team ('ai_report_enabled' = true), never by the app.
create or replace function ai_report_enabled() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true'::jsonb from app_settings where key = 'ai_report_enabled'), false);
$$;
revoke execute on function ai_report_enabled() from public, anon;
grant execute on function ai_report_enabled() to authenticated;

create or replace function set_ai_report_ok(p_ok boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid();
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  update profiles set ai_report_ok = coalesce(p_ok, false) where id = u;
end $$;
revoke execute on function set_ai_report_ok(boolean) from public, anon;
grant execute on function set_ai_report_ok(boolean) to authenticated;

-- Everything the tutor's report screen needs about one lesson.
create or replace function lesson_report_info(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); l lessons%rowtype; on_ boolean := ai_report_enabled(); both_ok boolean;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  select coalesce(bool_and(ai_report_ok), false) and count(*) = 2 into both_ok
    from profiles where id in (l.tutor_id, l.student_id);
  return jsonb_build_object(
    'participation', lesson_participation_totals(l.id),
    'summary', l.summary,
    'ai_enabled', on_,
    'ai_both_ok', on_ and both_ok,
    'ai_draft', case when on_ and both_ok then l.ai_draft end,
    'ai_draft_at', case when on_ and both_ok then l.ai_draft_at end);
end $$;
revoke execute on function lesson_report_info(uuid) from public, anon;
grant execute on function lesson_report_info(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Arabic for the new refusals (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1501, 'Too many duty periods', 'فترات مناوبة كثيرة'),
  (1502, 'Invalid day', 'يوم غير صحيح'),
  (1503, 'Invalid session', 'جلسة غير صحيحة')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
