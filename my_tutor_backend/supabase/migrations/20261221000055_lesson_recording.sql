-- 21 Dec 2026, feature 7: lesson recording, board and voice only (no camera video), asked for by the owner on 21 Dec.
-- Run AFTER 20261221000054_group_lessons.sql and BEFORE merging the PR. Safe to run more than once. Deletes no data.
-- Off until Admin -> Settings -> "Lesson recording" is switched on (recording_enabled = false here).
--
-- How it works
-- - Only one-to-one lessons for now (a group lesson can't be recorded).
-- - Consent, every time: the tutor and the student each agree for THIS lesson (in the room). A student aged 13-17 with
--   an own account also needs the linked parent's standing yes ("Allow lesson recordings" for that child). A lesson
--   booked for a child profile is held by the parent's own account, so the parent is the one who agrees.
-- - Either side can stop at any moment; taking back the agreement stops a recording that is on.
-- - Each device records its OWN voice (and the board's changes) into short pieces of about 5 minutes and uploads
--   them to the private bucket "lesson-recordings" as "<recording id>/<my id>/<piece>". When the other side can't
--   record (the Windows app), a device may also record the voice it hears ("peer_voice").
-- - Only the lesson's student, the student's linked parent and the tutor can play it, inside the app, through
--   links that expire. The Dars team (admin) sees the list and can delete, but can't play.
-- - Kept recording_keep_days days after it stops (30 by default), then it can't be played any more and its files
--   are queued for deletion (recording_purge_queue -> edge function recording-cleanup removes them from Storage).
--   The student, the linked parent or the tutor can delete a recording earlier.
--
-- Older app builds don't know any of this: they can't agree, so a lesson with an older app on either side is
-- never recorded. No change to min_app_build is needed.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Settings
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values
  ('recording_enabled',     'false'::jsonb),
  ('recording_keep_days',   '30'::jsonb),
  ('recording_max_minutes', '120'::jsonb)
on conflict (key) do nothing;

create or replace function recording_setting_int(p_key text, p_default int) returns int
language sql stable security definer set search_path = public as $$
  select coalesce((select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::int
                               when jsonb_typeof(value) = 'string' and (value #>> '{}') ~ '^[0-9]+$' then (value #>> '{}')::int end
                   from app_settings where key = p_key), p_default);
$$;
revoke execute on function recording_setting_int(text, int) from public, anon, authenticated;

create or replace function recording_on() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (value #>> '{}')::boolean from app_settings where key = 'recording_enabled'), false);
$$;
revoke execute on function recording_on() from public, anon;
grant execute on function recording_on() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Tables (read and written only through the functions below)
-- ─────────────────────────────────────────────────────────────────────────────
-- The linked parent's standing yes for a 13-17 account.
create table if not exists recording_permissions (
  student_id  uuid primary key references profiles(id) on delete cascade,
  parent_id   uuid not null references profiles(id) on delete cascade,
  allowed     boolean not null default false,
  updated_at  timestamptz not null default now()
);
alter table recording_permissions enable row level security;
revoke all on recording_permissions from public, anon, authenticated;

-- The tutor's and the student's yes for one lesson.
create table if not exists lesson_recording_consents (
  lesson_id   uuid not null references lessons(id) on delete cascade,
  user_id     uuid not null references profiles(id) on delete cascade,
  agreed_at   timestamptz not null default now(),
  primary key (lesson_id, user_id)
);
alter table lesson_recording_consents enable row level security;
revoke all on lesson_recording_consents from public, anon, authenticated;

create table if not exists lesson_recordings (
  id            uuid primary key default gen_random_uuid(),
  lesson_id     uuid not null references lessons(id) on delete cascade,
  started_by    uuid references profiles(id) on delete set null,
  started_at    timestamptz not null default now(),
  stopped_at    timestamptz,
  stopped_by    uuid references profiles(id) on delete set null,
  stop_reason   text check (stop_reason in ('person', 'consent', 'time', 'lesson_end')),
  status        text not null default 'recording' check (status in ('recording', 'ready', 'deleted', 'expired')),
  expires_at    timestamptz,
  deleted_at    timestamptz,
  deleted_by    uuid references profiles(id) on delete set null,
  delete_note   text check (char_length(delete_note) <= 300),
  bytes         bigint not null default 0,
  created_at    timestamptz not null default now()
);
create index if not exists lesson_recordings_lesson on lesson_recordings (lesson_id, started_at);
create index if not exists lesson_recordings_live on lesson_recordings (status, expires_at) where status in ('recording', 'ready');
create unique index if not exists lesson_recordings_one_on on lesson_recordings (lesson_id) where status = 'recording';
alter table lesson_recordings enable row level security;
revoke all on lesson_recordings from public, anon, authenticated;

create table if not exists lesson_recording_parts (
  id            uuid primary key default gen_random_uuid(),
  recording_id  uuid not null references lesson_recordings(id) on delete cascade,
  user_id       uuid not null references profiles(id) on delete cascade,
  kind          text not null check (kind in ('voice', 'peer_voice', 'board')),
  seq           int not null check (seq between 0 and 999),
  path          text not null unique check (char_length(path) <= 300),   -- inside the bucket, no bucket name
  offset_ms     int not null check (offset_ms between -600000 and 86400000),
  duration_ms   int not null check (duration_ms between 0 and 3600000),
  bytes         int not null check (bytes between 1 and 10485760),
  mime          text not null check (mime in ('audio/webm', 'audio/ogg', 'audio/mp4', 'audio/aac', 'application/json')),
  created_at    timestamptz not null default now(),
  unique (recording_id, user_id, kind, seq)
);
create index if not exists lesson_recording_parts_rec on lesson_recording_parts (recording_id);
alter table lesson_recording_parts enable row level security;
revoke all on lesson_recording_parts from public, anon, authenticated;

-- Files to remove from Storage (edge function recording-cleanup, called by a database webhook on insert).
create table if not exists recording_purge_queue (
  id            bigint generated always as identity primary key,
  path          text not null,
  recording_id  uuid,
  status        text not null default 'waiting' check (status in ('waiting', 'working', 'done', 'failed')),
  tries         int not null default 0,
  claimed_at    timestamptz,
  error         text,
  created_at    timestamptz not null default now(),
  done_at       timestamptz
);
create index if not exists recording_purge_waiting on recording_purge_queue (id) where status in ('waiting', 'working', 'failed');
alter table recording_purge_queue enable row level security;
revoke all on recording_purge_queue from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Who is who
-- ─────────────────────────────────────────────────────────────────────────────
-- The approved parent of a student account (null if none).
create or replace function recording_parent_of(p_student uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select parent_id from parent_links where student_id = p_student and status = 'approved' and parent_id is not null;
$$;
revoke execute on function recording_parent_of(uuid) from public, anon, authenticated;

-- Does this lesson need a parent's yes, and is it there? (null = not needed)
create or replace function recording_parent_ok(l lessons) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare par uuid;
begin
  if l.child_id is not null or not is_minor(l.student_id) then return null; end if;
  par := recording_parent_of(l.student_id);
  if par is null then return false; end if;
  return exists (select 1 from recording_permissions where student_id = l.student_id and parent_id = par and allowed);
end $$;
revoke execute on function recording_parent_ok(lessons) from public, anon, authenticated;

-- May this person play the recording? Student, the student's linked parent, the tutor.
create or replace function recording_viewer(p_recording uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from lesson_recordings r join lessons l on l.id = r.lesson_id
    where r.id = p_recording and r.status in ('recording', 'ready')
      and (r.expires_at is null or r.expires_at > now())
      and (p_user in (l.student_id, l.tutor_id) or p_user = recording_parent_of(l.student_id)));
$$;
revoke execute on function recording_viewer(uuid, uuid) from public, anon, authenticated;

-- Storage folder names are text: "<recording id>/<user id>/<file>".
create or replace function recording_can_read(p_recording text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if p_recording is null or p_recording !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  return recording_viewer(p_recording::uuid, auth.uid());
end $$;
revoke execute on function recording_can_read(text) from public, anon;
grant execute on function recording_can_read(text) to authenticated;

-- May this person upload a piece now? Tutor or student of the lesson who agreed, while it records or up to 24 hours
-- after it stopped (pieces left on a phone go up later), never after it was deleted or expired.
create or replace function recording_can_upload(p_recording text, p_owner text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare r lesson_recordings; l lessons;
begin
  if p_recording is null or p_recording !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  if auth.uid() is null or p_owner is distinct from auth.uid()::text then return false; end if;
  select * into r from lesson_recordings where id = p_recording::uuid;
  if not found or r.status not in ('recording', 'ready') then return false; end if;
  if r.stopped_at is not null and r.stopped_at < now() - interval '24 hours' then return false; end if;
  select * into l from lessons where id = r.lesson_id;
  if auth.uid() not in (l.student_id, l.tutor_id) then return false; end if;
  return exists (select 1 from lesson_recording_consents where lesson_id = l.id and user_id = auth.uid());
end $$;
revoke execute on function recording_can_upload(text, text) from public, anon;
grant execute on function recording_can_upload(text, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Storage: private bucket, 10 MB a piece, sound and the board's JSON only. No update, no delete from the apps.
-- ─────────────────────────────────────────────────────────────────────────────
do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('lesson-recordings', 'lesson-recordings', false, 10 * 1024 * 1024,
          array['audio/webm', 'audio/ogg', 'audio/mp4', 'audio/aac', 'application/json'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                                 allowed_mime_types = excluded.allowed_mime_types;

  execute $p$drop policy if exists "lesson recordings write" on storage.objects$p$;
  execute $p$create policy "lesson recordings write" on storage.objects for insert to authenticated
    with check (bucket_id = 'lesson-recordings'
                and public.recording_can_upload((storage.foldername(name))[1], (storage.foldername(name))[2]))$p$;
  execute $p$drop policy if exists "lesson recordings read" on storage.objects$p$;
  execute $p$create policy "lesson recordings read" on storage.objects for select to authenticated
    using (bucket_id = 'lesson-recordings' and public.recording_can_read((storage.foldername(name))[1]))$p$;
  -- The general "own or admin read" policy lets admins read every bucket; recordings stay with the people of the
  -- lesson only (restrictive policies win over all the others), and nobody changes or deletes a piece from an app.
  execute $p$drop policy if exists "lesson recordings only viewers" on storage.objects$p$;
  execute $p$create policy "lesson recordings only viewers" on storage.objects as restrictive for select to authenticated
    using (bucket_id <> 'lesson-recordings' or public.recording_can_read((storage.foldername(name))[1]))$p$;
  execute $p$drop policy if exists "lesson recordings no update" on storage.objects$p$;
  execute $p$create policy "lesson recordings no update" on storage.objects as restrictive for update to authenticated
    using (bucket_id <> 'lesson-recordings')$p$;
  execute $p$drop policy if exists "lesson recordings no delete" on storage.objects$p$;
  execute $p$create policy "lesson recordings no delete" on storage.objects as restrictive for delete to authenticated
    using (bucket_id <> 'lesson-recordings')$p$;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. The lesson's recording state (the room asks this)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function lesson_recording_state(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  l lessons; me uuid := auth.uid(); tut_ok boolean; stu_ok boolean; par_ok boolean; why text; act lesson_recordings;
  in_time boolean;
begin
  if me is null then raise exception 'Sign in first'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or me not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
  tut_ok := exists (select 1 from lesson_recording_consents where lesson_id = l.id and user_id = l.tutor_id);
  stu_ok := exists (select 1 from lesson_recording_consents where lesson_id = l.id and user_id = l.student_id);
  par_ok := recording_parent_ok(l);
  in_time := l.status in ('confirmed', 'delivered')
             and now() between l.starts_at - interval '15 minutes' and l.starts_at + make_interval(mins => l.duration_min) + interval '60 minutes';
  select * into act from lesson_recordings where lesson_id = l.id and status = 'recording';
  why := case when not recording_on() then 'off'
              when l.group_id is not null then 'group'
              when not in_time then 'time'
              when par_ok is false then 'parent'
              when not tut_ok then 'tutor'
              when not stu_ok then 'student' end;
  return jsonb_build_object(
    'enabled', recording_on(),
    'server_now', now(),
    'i_am', case when me = l.tutor_id then 'tutor' else 'student' end,
    'tutor_ok', tut_ok,
    'student_ok', stu_ok,
    'parent_needed', par_ok is not null,
    'parent_ok', coalesce(par_ok, true),
    'can_record', why is null,
    'reason', why,
    'keep_days', recording_setting_int('recording_keep_days', 30),
    'max_minutes', recording_setting_int('recording_max_minutes', 120),
    'active', case when act.id is null then null
                   else jsonb_build_object('id', act.id, 'started_at', act.started_at, 'started_by', act.started_by) end);
end $$;
revoke execute on function lesson_recording_state(uuid) from public, anon;
grant execute on function lesson_recording_state(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Agreeing (tutor / student, this lesson) and the parent's standing yes
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function stop_recordings_of_lesson(p_lesson uuid, p_by uuid, p_reason text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  update lesson_recordings
     set status = 'ready', stopped_at = now(), stopped_by = p_by, stop_reason = p_reason,
         expires_at = now() + make_interval(days => greatest(1, recording_setting_int('recording_keep_days', 30)))
   where lesson_id = p_lesson and status = 'recording';
end $$;
revoke execute on function stop_recordings_of_lesson(uuid, uuid, text) from public, anon, authenticated;

create or replace function set_lesson_recording_consent(p_lesson uuid, p_agree boolean) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare l lessons; me uuid := auth.uid();
begin
  if me is null then raise exception 'Sign in first'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or me not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
  if p_agree then
    if not recording_on() then raise exception 'Lesson recording is not available yet'; end if;
    if l.group_id is not null then raise exception 'Group lessons can''t be recorded yet'; end if;
    insert into lesson_recording_consents (lesson_id, user_id) values (l.id, me)
    on conflict (lesson_id, user_id) do update set agreed_at = now();
  else
    delete from lesson_recording_consents where lesson_id = l.id and user_id = me;
    perform stop_recordings_of_lesson(l.id, me, 'consent');
  end if;
  return lesson_recording_state(l.id);
end $$;
revoke execute on function set_lesson_recording_consent(uuid, boolean) from public, anon;
grant execute on function set_lesson_recording_consent(uuid, boolean) to authenticated;

-- The parent: "Allow lesson recordings" for one linked child (13-17 account). Taking it back stops any recording
-- that is on for that child; recordings already made stay until they expire or are deleted.
create or replace function set_child_recording_permission(p_student uuid, p_allow boolean) returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); lid uuid;
begin
  if me is null then raise exception 'Sign in first'; end if;
  if recording_parent_of(p_student) is distinct from me then raise exception 'Only the linked parent can choose this'; end if;
  insert into recording_permissions (student_id, parent_id, allowed, updated_at) values (p_student, me, coalesce(p_allow, false), now())
  on conflict (student_id) do update set parent_id = me, allowed = coalesce(p_allow, false), updated_at = now();
  if not coalesce(p_allow, false) then
    for lid in select r.lesson_id from lesson_recordings r join lessons l on l.id = r.lesson_id
               where r.status = 'recording' and l.student_id = p_student loop
      perform stop_recordings_of_lesson(lid, me, 'consent');
    end loop;
  end if;
  return coalesce(p_allow, false);
end $$;
revoke execute on function set_child_recording_permission(uuid, boolean) from public, anon;
grant execute on function set_child_recording_permission(uuid, boolean) to authenticated;

-- The parent's choice for one linked child (false when none was made).
create or replace function child_recording_permission(p_student uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if recording_parent_of(p_student) is distinct from auth.uid() then raise exception 'Only the linked parent can see this'; end if;
  return coalesce((select allowed from recording_permissions where student_id = p_student and parent_id = auth.uid()), false);
end $$;
revoke execute on function child_recording_permission(uuid) from public, anon;
grant execute on function child_recording_permission(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. Start, stop, add a piece
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function start_lesson_recording(p_lesson uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare st jsonb; r lesson_recordings; me uuid := auth.uid();
begin
  perform pg_advisory_xact_lock(7, hashtext(p_lesson::text));
  st := lesson_recording_state(p_lesson);              -- checks the person and the lesson
  if st->'active' <> 'null'::jsonb then
    return jsonb_build_object('id', st->'active'->>'id', 'started_at', st->'active'->>'started_at', 'server_now', now());
  end if;
  case st->>'reason'
    when 'off' then raise exception 'Lesson recording is not available yet';
    when 'group' then raise exception 'Group lessons can''t be recorded yet';
    when 'time' then raise exception 'A lesson can be recorded only around its time';
    when 'parent' then raise exception 'The student''s parent has not allowed lesson recordings';
    when 'tutor' then raise exception 'The tutor has not agreed to record this lesson';
    when 'student' then raise exception 'The student has not agreed to record this lesson';
    else null;
  end case;
  if (select count(*) from lesson_recordings where lesson_id = p_lesson) >= 20 then
    raise exception 'This lesson has too many recordings';
  end if;
  insert into lesson_recordings (lesson_id, started_by) values (p_lesson, me) returning * into r;
  return jsonb_build_object('id', r.id, 'started_at', r.started_at, 'server_now', now());
end $$;
revoke execute on function start_lesson_recording(uuid) from public, anon;
grant execute on function start_lesson_recording(uuid) to authenticated;

create or replace function stop_lesson_recording(p_recording uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare r lesson_recordings; l lessons; me uuid := auth.uid();
begin
  if me is null then raise exception 'Sign in first'; end if;
  select * into r from lesson_recordings where id = p_recording;
  if not found then raise exception 'Recording not found'; end if;
  select * into l from lessons where id = r.lesson_id;
  if me not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
  if r.status = 'recording' then
    update lesson_recordings
       set status = 'ready', stopped_at = now(), stopped_by = me, stop_reason = 'person',
           expires_at = now() + make_interval(days => greatest(1, recording_setting_int('recording_keep_days', 30)))
     where id = r.id returning * into r;
  end if;
  return jsonb_build_object('id', r.id, 'status', r.status, 'started_at', r.started_at, 'stopped_at', r.stopped_at, 'expires_at', r.expires_at);
end $$;
revoke execute on function stop_lesson_recording(uuid) from public, anon;
grant execute on function stop_lesson_recording(uuid) to authenticated;

-- After a piece is uploaded: "<recording id>/<my id>/<file>". The file must already be in Storage.
create or replace function add_lesson_recording_part(p_recording uuid, p_kind text, p_seq int, p_path text,
  p_offset_ms int, p_duration_ms int, p_bytes int, p_mime text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); n int;
begin
  if me is null then raise exception 'Sign in first'; end if;
  if not recording_can_upload(p_recording::text, me::text) then raise exception 'This recording can''t take pieces now'; end if;
  if coalesce(p_path, '') not like p_recording::text || '/' || me::text || '/%' or p_path like '%..%' then
    raise exception 'Wrong file place';
  end if;
  if p_kind not in ('voice', 'peer_voice', 'board') then raise exception 'Unknown piece'; end if;
  if to_regclass('storage.objects') is not null
     and not exists (select 1 from storage.objects where bucket_id = 'lesson-recordings' and name = p_path) then
    raise exception 'Upload the file first';
  end if;
  select count(*) into n from lesson_recording_parts where recording_id = p_recording and user_id = me;
  if n >= 300 then raise exception 'Too many pieces'; end if;
  insert into lesson_recording_parts (recording_id, user_id, kind, seq, path, offset_ms, duration_ms, bytes, mime)
  values (p_recording, me, p_kind, p_seq, p_path, p_offset_ms, greatest(0, p_duration_ms), p_bytes, p_mime)
  on conflict (path) do nothing;
  get diagnostics n = row_count;
  if n > 0 then update lesson_recordings set bytes = bytes + p_bytes where id = p_recording; end if;
end $$;
revoke execute on function add_lesson_recording_part(uuid, text, int, text, int, int, int, text) from public, anon;
grant execute on function add_lesson_recording_part(uuid, text, int, text, int, int, int, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. Listing and playing
-- ─────────────────────────────────────────────────────────────────────────────
-- Recordings I may play (all my lessons, or one lesson), newest first. Includes my linked children's lessons.
create or replace function my_lesson_recordings(p_lesson uuid default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by x->>'started_at' desc), '[]'::jsonb) from (
    select jsonb_build_object(
      'id', r.id, 'lesson_id', l.id, 'lesson_number', l.number, 'subject_id', l.subject_id,
      'starts_at', l.starts_at, 'started_at', r.started_at, 'stopped_at', r.stopped_at, 'status', r.status,
      'expires_at', r.expires_at, 'bytes', r.bytes,
      'duration_s', greatest(0, extract(epoch from coalesce(r.stopped_at, now()) - r.started_at))::int,
      'pieces', (select count(*) from lesson_recording_parts p where p.recording_id = r.id),
      'tutor_name', (select full_name from profiles where id = l.tutor_id),
      'student_name', coalesce(l.child_name, (select full_name from profiles where id = l.student_id)),
      'i_am', case when auth.uid() = l.tutor_id then 'tutor' when auth.uid() = l.student_id then 'student' else 'parent' end) x
    from lesson_recordings r join lessons l on l.id = r.lesson_id
    where (p_lesson is null or l.id = p_lesson)
      and r.status in ('recording', 'ready') and (r.expires_at is null or r.expires_at > now())
      and (auth.uid() in (l.student_id, l.tutor_id) or auth.uid() = recording_parent_of(l.student_id))
    order by r.started_at desc limit 200) s;
$$;
revoke execute on function my_lesson_recordings(uuid) from public, anon;
grant execute on function my_lesson_recordings(uuid) to authenticated;

-- One recording's pieces for the player. role: who spoke ('tutor' / 'student').
create or replace function lesson_recording_parts(p_recording uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r lesson_recordings; l lessons;
begin
  if not recording_viewer(p_recording, auth.uid()) then raise exception 'You can''t play this recording'; end if;
  select * into r from lesson_recordings where id = p_recording;
  select * into l from lessons where id = r.lesson_id;
  return jsonb_build_object(
    'id', r.id, 'status', r.status, 'started_at', r.started_at, 'stopped_at', r.stopped_at, 'expires_at', r.expires_at,
    'parts', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', p.kind, 'seq', p.seq, 'path', p.path, 'offset_ms', p.offset_ms, 'duration_ms', p.duration_ms,
        'mime', p.mime, 'bytes', p.bytes,
        'role', case when p.user_id = l.tutor_id then 'tutor' else 'student' end) order by p.kind, p.user_id, p.seq)
      from lesson_recording_parts p where p.recording_id = r.id), '[]'::jsonb));
end $$;
revoke execute on function lesson_recording_parts(uuid) from public, anon;
grant execute on function lesson_recording_parts(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. Deleting (now, or when the keep days are over)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function purge_lesson_recording(p_recording uuid, p_status text, p_by uuid, p_note text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  update lesson_recordings
     set status = p_status, deleted_at = now(), deleted_by = p_by, delete_note = left(p_note, 300),
         stopped_at = coalesce(stopped_at, now())
   where id = p_recording and status in ('recording', 'ready');
  if not found then return; end if;
  insert into recording_purge_queue (path, recording_id)
  select p.path, p.recording_id from lesson_recording_parts p where p.recording_id = p_recording;
end $$;
revoke execute on function purge_lesson_recording(uuid, text, uuid, text) from public, anon, authenticated;

-- The student, the linked parent or the tutor deletes a recording at once.
create or replace function delete_lesson_recording(p_recording uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare r lesson_recordings; l lessons; me uuid := auth.uid();
begin
  if me is null then raise exception 'Sign in first'; end if;
  select * into r from lesson_recordings where id = p_recording;
  if not found then raise exception 'Recording not found'; end if;
  select * into l from lessons where id = r.lesson_id;
  if not (me in (l.student_id, l.tutor_id) or me is not distinct from recording_parent_of(l.student_id)) then
    raise exception 'You can''t delete this recording';
  end if;
  perform purge_lesson_recording(r.id, 'deleted', me, null);
end $$;
revoke execute on function delete_lesson_recording(uuid) from public, anon;
grant execute on function delete_lesson_recording(uuid) to authenticated;

-- Every 15 minutes: stop recordings that ran too long or past the lesson; expire the old ones.
create or replace function expire_lesson_recordings() returns int
language plpgsql volatile security definer set search_path = public as $$
declare n int := 0; rid uuid;
begin
  update lesson_recordings r
     set status = 'ready', stopped_at = now(), stop_reason = 'time',
         expires_at = now() + make_interval(days => greatest(1, recording_setting_int('recording_keep_days', 30)))
   where r.status = 'recording'
     and (r.started_at < now() - make_interval(mins => greatest(10, recording_setting_int('recording_max_minutes', 120)))
          or exists (select 1 from lessons l where l.id = r.lesson_id
                     and l.starts_at + make_interval(mins => l.duration_min) + interval '60 minutes' < now()));
  for rid in select id from lesson_recordings where status = 'ready' and expires_at <= now() loop
    perform purge_lesson_recording(rid, 'expired', null, null);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function expire_lesson_recordings() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('dars-lesson-recordings', '*/15 * * * *', 'select public.expire_lesson_recordings()');
  end if;
end $$;

-- For the edge function recording-cleanup (secret key only).
create or replace function recording_purge_claim(p_limit int default 100) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare out jsonb;
begin
  with c as (
    select id from recording_purge_queue
     where status = 'waiting'
        or (status = 'failed' and tries < 5 and claimed_at < now() - interval '10 minutes')
        or (status = 'working' and claimed_at < now() - interval '10 minutes')
     order by id limit greatest(1, least(coalesce(p_limit, 100), 500)) for update skip locked),
  u as (update recording_purge_queue q set tries = q.tries + 1, status = 'working', claimed_at = now()
          from c where q.id = c.id returning q.id, q.path)
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', path) order by id), '[]'::jsonb) into out from u;
  return out;
end $$;
revoke execute on function recording_purge_claim(int) from public, anon, authenticated;
grant execute on function recording_purge_claim(int) to service_role;

create or replace function recording_purge_done(p_ids bigint[], p_ok boolean, p_error text default null) returns void
language sql volatile security definer set search_path = public as $$
  update recording_purge_queue
     set status = case when p_ok then 'done' else 'failed' end, error = left(p_error, 500),
         done_at = case when p_ok then now() end
   where id = any(p_ids);
$$;
revoke execute on function recording_purge_done(bigint[], boolean, text) from public, anon, authenticated;
grant execute on function recording_purge_done(bigint[], boolean, text) to service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 10. Admin: the list (no playing) and delete
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_lesson_recordings() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Admins only'; end if;
  return coalesce((select jsonb_agg(x order by x->>'started_at' desc) from (
    select jsonb_build_object(
      'id', r.id, 'lesson_number', l.number, 'started_at', r.started_at, 'stopped_at', r.stopped_at,
      'status', r.status, 'expires_at', r.expires_at, 'bytes', r.bytes, 'stop_reason', r.stop_reason,
      'duration_s', greatest(0, extract(epoch from coalesce(r.stopped_at, now()) - r.started_at))::int,
      'pieces', (select count(*) from lesson_recording_parts p where p.recording_id = r.id),
      'tutor_name', (select full_name from profiles where id = l.tutor_id),
      'student_name', coalesce(l.child_name, (select full_name from profiles where id = l.student_id)),
      'waiting_files', (select count(*) from recording_purge_queue q where q.recording_id = r.id and q.status <> 'done')) x
    from lesson_recordings r join lessons l on l.id = r.lesson_id
    where r.created_at > now() - interval '120 days'
    order by r.started_at desc limit 500) s), '[]'::jsonb);
end $$;
revoke execute on function admin_lesson_recordings() from public, anon;
grant execute on function admin_lesson_recordings() to authenticated;

create or replace function admin_delete_lesson_recording(p_recording uuid, p_note text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Admins only'; end if;
  if not exists (select 1 from lesson_recordings where id = p_recording) then raise exception 'Recording not found'; end if;
  perform purge_lesson_recording(p_recording, 'deleted', auth.uid(), coalesce(p_note, 'admin'));
end $$;
revoke execute on function admin_delete_lesson_recording(uuid, text) from public, anon;
grant execute on function admin_delete_lesson_recording(uuid, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 11. Arabic for the new refusals
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2701, 'Lesson recording is not available yet', 'تسجيل الدروس غير متاح بعد'),
  (2702, 'Group lessons can''t be recorded yet', 'لا يمكن تسجيل الدروس الجماعية بعد'),
  (2703, 'A lesson can be recorded only around its time', 'يمكن تسجيل الدرس في وقته فقط'),
  (2704, 'The student''s parent has not allowed lesson recordings', 'وليّ أمر الطالب لم يسمح بتسجيل الدروس'),
  (2705, 'The tutor has not agreed to record this lesson', 'المعلّم لم يوافق على تسجيل هذا الدرس'),
  (2706, 'The student has not agreed to record this lesson', 'الطالب لم يوافق على تسجيل هذا الدرس'),
  (2707, 'This lesson has too many recordings', 'لهذا الدرس تسجيلات كثيرة'),
  (2708, 'Recording not found', 'التسجيل غير موجود'),
  (2709, 'This recording can''t take pieces now', 'لا يمكن إضافة أجزاء إلى هذا التسجيل الآن'),
  (2710, 'Unknown piece', 'جزء غير معروف'),
  (2711, 'Upload the file first', 'ارفع الملف أولاً'),
  (2712, 'Too many pieces', 'أجزاء كثيرة جداً'),
  (2713, 'You can''t play this recording', 'لا يمكنك تشغيل هذا التسجيل'),
  (2714, 'You can''t delete this recording', 'لا يمكنك حذف هذا التسجيل'),
  (2715, 'Only the linked parent can choose this', 'وليّ الأمر المرتبط فقط يمكنه اختيار هذا'),
  (2716, 'Only the linked parent can see this', 'وليّ الأمر المرتبط فقط يمكنه رؤية هذا')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
