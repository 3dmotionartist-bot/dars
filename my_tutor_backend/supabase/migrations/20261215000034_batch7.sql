-- Batch 7 (15 Dec 2026): the lesson room, part A.
--   13.3  PDF and picture files to write on in the room: a private storage bucket "lesson-files" and a list
--         of each lesson's files that only the lesson's tutor and student can read.
--   13.2  photos from the phone on the board use the same bucket.
--   13.1  the lesson keeps the first time its room was opened (for the Dars team).
--         Setting "lesson_room" (true / false): the Dars team can turn the room off for everyone; the apps
--         then open the normal call for lessons, as before.
-- Limits (owner question 5, chosen for now): PDF up to 20 MB and 60 pages, pictures up to 10 MB.
-- Files are listed for 30 days after the lesson (owner question 6, chosen for now); after that the room no
-- longer shows them. Nothing is deleted by this migration or by a timer.
-- Safe to run more than once; deletes no data. Old app versions don't use any of it.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Is the signed-in person the tutor or the student of this lesson? (text in: storage folder names)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function is_lesson_member(p_lesson text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if p_lesson is null or p_lesson !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  return exists (select 1 from lessons l where l.id = p_lesson::uuid and auth.uid() in (l.student_id, l.tutor_id));
end $$;
revoke execute on function is_lesson_member(text) from public, anon;
grant execute on function is_lesson_member(text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Storage: "lesson-files/<my id>/<lesson id>/<file>" — I write my own folder for my own lessons; the other
--    person of that lesson can read it.
-- ─────────────────────────────────────────────────────────────────────────────
do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('lesson-files', 'lesson-files', false, 20 * 1024 * 1024,
          array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                                 allowed_mime_types = excluded.allowed_mime_types;

  execute $p$drop policy if exists "lesson files write" on storage.objects$p$;
  execute $p$create policy "lesson files write" on storage.objects for insert to authenticated
    with check (bucket_id = 'lesson-files'
                and (storage.foldername(name))[1] = (select auth.uid())::text
                and public.is_lesson_member((storage.foldername(name))[2]))$p$;
  execute $p$drop policy if exists "lesson files read" on storage.objects$p$;
  execute $p$create policy "lesson files read" on storage.objects for select to authenticated
    using (bucket_id = 'lesson-files' and public.is_lesson_member((storage.foldername(name))[2]))$p$;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The files of each lesson's room
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists lesson_files (
  id          uuid primary key default gen_random_uuid(),
  lesson_id   uuid not null references lessons(id) on delete cascade,
  uploaded_by uuid not null references profiles(id),
  path        text not null check (char_length(path) <= 300),   -- "lesson-files/<uploader>/<lesson>/<name>"
  name        text not null default '' check (char_length(name) <= 200),
  kind        text not null check (kind in ('pdf', 'image')),
  size_bytes  bigint not null check (size_bytes > 0),
  pages       int check (pages between 1 and 60),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);
create index if not exists lesson_files_lesson on lesson_files (lesson_id, created_at);
alter table lesson_files enable row level security;
drop policy if exists lesson_files_read on lesson_files;
create policy lesson_files_read on lesson_files for select to authenticated
  using ((select is_admin()) or is_lesson_member(lesson_id::text));
revoke insert, update, delete on lesson_files from anon, authenticated;
grant select on lesson_files to authenticated;

-- Adds an uploaded file to the lesson's room. Returns the new file's id.
create or replace function add_lesson_file(p_lesson uuid, p_path text, p_name text, p_kind text, p_size bigint, p_pages int default null)
returns uuid language plpgsql volatile security definer set search_path = public as $$
declare l lessons; new_id uuid;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or auth.uid() not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
  if p_kind not in ('pdf', 'image') then raise exception 'Only PDF files and pictures'; end if;
  if coalesce(p_path, '') not like 'lesson-files/' || auth.uid()::text || '/' || p_lesson::text || '/%'
     or p_path like '%..%' then
    raise exception 'Wrong file place';
  end if;
  if p_size is null or p_size <= 0 then raise exception 'The file is empty'; end if;
  if p_kind = 'pdf' and p_size > 20 * 1024 * 1024 then raise exception 'The PDF is larger than 20 MB'; end if;
  if p_kind = 'image' and p_size > 10 * 1024 * 1024 then raise exception 'The picture is larger than 10 MB'; end if;
  if p_kind = 'pdf' and p_pages is not null and p_pages > 60 then raise exception 'The PDF has more than 60 pages'; end if;
  if (select count(*) from lesson_files where lesson_id = p_lesson) >= 40 then raise exception 'Too many files in this lesson'; end if;
  insert into lesson_files (lesson_id, uploaded_by, path, name, kind, size_bytes, pages, expires_at)
  values (p_lesson, auth.uid(), p_path, left(coalesce(p_name, ''), 200), p_kind, p_size,
          case when p_kind = 'pdf' then p_pages end,
          l.starts_at + make_interval(mins => l.duration_min) + interval '30 days')
  returning id into new_id;
  return new_id;
end $$;
revoke execute on function add_lesson_file(uuid, text, text, text, bigint, int) from public, anon;
grant execute on function add_lesson_file(uuid, text, text, text, bigint, int) to authenticated;

-- The lesson's files still shown in the room (newest last).
create or replace function lesson_room_files(p_lesson uuid)
returns table (id uuid, path text, name text, kind text, size_bytes bigint, pages int, mine boolean, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select f.id, f.path, f.name, f.kind, f.size_bytes, f.pages, f.uploaded_by = auth.uid(), f.created_at
  from lesson_files f
  where f.lesson_id = p_lesson and f.expires_at > now() and is_lesson_member(p_lesson::text)
  order by f.created_at;
$$;
revoke execute on function lesson_room_files(uuid) from public, anon;
grant execute on function lesson_room_files(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. When the lesson room was first opened (13.1)
-- ─────────────────────────────────────────────────────────────────────────────
alter table lessons add column if not exists room_opened_at timestamptz;

create or replace function mark_lesson_room(p_lesson uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  update lessons set room_opened_at = now()
  where id = p_lesson and room_opened_at is null and auth.uid() in (student_id, tutor_id);
end $$;
revoke execute on function mark_lesson_room(uuid) from public, anon;
grant execute on function mark_lesson_room(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. The room is on unless the Dars team turns it off (Admin → settings table, key "lesson_room")
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('lesson_room', 'true'::jsonb) on conflict (key) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Arabic for the new refusals (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1301, 'Not your lesson', 'هذا ليس درسك'),
  (1302, 'Only PDF files and pictures', 'ملفات PDF والصور فقط'),
  (1303, 'Wrong file place', 'مكان الملف غير صحيح'),
  (1304, 'The file is empty', 'الملف فارغ'),
  (1305, 'The PDF is larger than 20 MB', 'ملف PDF أكبر من 20 ميغابايت'),
  (1306, 'The picture is larger than 10 MB', 'الصورة أكبر من 10 ميغابايت'),
  (1307, 'The PDF has more than 60 pages', 'ملف PDF فيه أكثر من 60 صفحة'),
  (1308, 'Too many files in this lesson', 'ملفات كثيرة في هذا الدرس')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
