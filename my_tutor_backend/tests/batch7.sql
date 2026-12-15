-- Batch 7 (15 Dec 2026): lesson room part A — lesson files, the room-opened mark, the "lesson_room" setting.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set stu2  '00000000-0000-0000-0000-0000000000b2'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

reset role;
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '1 hour', 60, 'online', 'confirmed', 20, 3, now() - interval '1 day') returning id as lr \gset

\echo '--- Batch 7 (13.1) the room switch and the room-opened mark'
select t_ok((select value = 'true'::jsonb from app_settings where key = 'lesson_room'), 'the lesson room is on by default');
select t_as(:'stu'); set role authenticated;
select t_ok((select value = 'true'::jsonb from app_settings where key = 'lesson_room'), 'a signed-in app can read the room switch');
select mark_lesson_room(:'lr');
reset role;
select room_opened_at as first_open from lessons where id = :'lr' \gset
select t_ok(:'first_open' <> '', 'opening the room marks the lesson');
select t_as(:'tut'); set role authenticated;
select mark_lesson_room(:'lr');
reset role;
select t_ok((select room_opened_at = :'first_open'::timestamptz from lessons where id = :'lr'), '… only the first time');
select t_as(:'stu2'); set role authenticated;
select mark_lesson_room(:'lr');
reset role;
select t_ok((select room_opened_at = :'first_open'::timestamptz from lessons where id = :'lr'), 'someone else''s app cannot mark the lesson');

\echo '--- Batch 7 (13.3) lesson files'
select t_ok((select not public and file_size_limit = 20 * 1024 * 1024 and 'application/pdf' = any(allowed_mime_types)
             from storage.buckets where id = 'lesson-files'), 'a private bucket for lesson files, 20 MB at most, PDFs and pictures');

-- storage: I write my own folder of my own lesson; the other person of the lesson reads it; nobody else does
select t_as(:'tut'); set role authenticated;
insert into storage.objects (bucket_id, name) values ('lesson-files', :'tut' || '/' || :'lr' || '/sheet.pdf');
select t_err(format($$insert into storage.objects (bucket_id, name) values ('lesson-files', %L)$$, :'stu' || '/' || :'lr' || '/x.pdf'),
  'row-level security', 'the tutor cannot write into the student''s folder');
reset role;
select t_as(:'stu2'); set role authenticated;
select t_err(format($$insert into storage.objects (bucket_id, name) values ('lesson-files', %L)$$, :'stu2' || '/' || :'lr' || '/x.pdf'),
  'row-level security', 'someone outside the lesson cannot add a file to it');
select t_ok((select count(*) = 0 from storage.objects where bucket_id = 'lesson-files'), '… nor see its files');
reset role;
select t_as(:'stu'); set role authenticated;
select t_ok((select count(*) = 1 from storage.objects where bucket_id = 'lesson-files' and name like '%/sheet.pdf'),
  'the student of the lesson can read the tutor''s file');
reset role;

select t_as(:'tut'); set role authenticated;
select add_lesson_file(:'lr', 'lesson-files/' || :'tut' || '/' || :'lr' || '/sheet.pdf', 'sheet.pdf', 'pdf', 300000, 4) as f1 \gset
select t_ok(:'f1' <> '', 'the tutor adds a PDF to the lesson''s room');
select t_err(format($$select add_lesson_file(%L, %L, 'big.pdf', 'pdf', %s, 4)$$, :'lr', 'lesson-files/' || :'tut' || '/' || :'lr' || '/big.pdf', 21 * 1024 * 1024),
  'larger than 20 MB', 'a PDF over 20 MB is refused');
select t_err(format($$select add_lesson_file(%L, %L, 'long.pdf', 'pdf', 1000, 61)$$, :'lr', 'lesson-files/' || :'tut' || '/' || :'lr' || '/long.pdf'),
  'more than 60 pages', 'a PDF over 60 pages is refused');
select t_err(format($$select add_lesson_file(%L, %L, 'big.jpg', 'image', %s)$$, :'lr', 'lesson-files/' || :'tut' || '/' || :'lr' || '/big.jpg', 11 * 1024 * 1024),
  'larger than 10 MB', 'a picture over 10 MB is refused');
select t_err(format($$select add_lesson_file(%L, %L, 'x.exe', 'program', 1000)$$, :'lr', 'lesson-files/' || :'tut' || '/' || :'lr' || '/x.exe'),
  'Only PDF files and pictures', 'only PDFs and pictures');
select t_err(format($$select add_lesson_file(%L, %L, 'x.pdf', 'pdf', 1000)$$, :'lr', 'lesson-files/' || :'stu' || '/' || :'lr' || '/x.pdf'),
  'Wrong file place', 'a file in someone else''s folder is refused');
select t_err(format($$select add_lesson_file(%L, %L, 'x.pdf', 'pdf', 1000)$$, :'lr', 'lesson-files/' || :'tut' || '/' || :'lr' || '/../x.pdf'),
  'Wrong file place', 'a path that climbs out of the lesson folder is refused');
reset role;
select t_ok((select expires_at = (select starts_at + interval '60 minutes' + interval '30 days' from lessons where id = :'lr')
             from lesson_files where id = :'f1'), 'the file is listed until 30 days after the lesson');

select t_as(:'stu'); set role authenticated;
select add_lesson_file(:'lr', 'lesson-files/' || :'stu' || '/' || :'lr' || '/photo.jpg', 'photo.jpg', 'image', 200000) as f2 \gset
select t_ok((select count(*) = 2 from lesson_room_files(:'lr')), 'the student adds a picture; the room lists both files');
select t_ok((select bool_and(mine = (name = 'photo.jpg')) from lesson_room_files(:'lr')), '… each side knows which files it added');
select t_ok((select pages is null from lesson_room_files(:'lr') where name = 'photo.jpg'), '… a picture has no page count');
select t_err($$insert into lesson_files (lesson_id, uploaded_by, path, kind, size_bytes, expires_at) values
  ('00000000-0000-0000-0000-000000000000', auth.uid(), 'x', 'pdf', 1, now())$$, 'permission denied', 'nobody writes the list directly');
reset role;

select t_as(:'stu2'); set role authenticated;
select t_ok((select count(*) = 0 from lesson_room_files(:'lr')), 'someone outside the lesson sees no files');
select t_ok((select count(*) = 0 from lesson_files), '… not even by reading the table');
select t_err(format($$select add_lesson_file(%L, %L, 'x.pdf', 'pdf', 1000)$$, :'lr', 'lesson-files/' || :'stu2' || '/' || :'lr' || '/x.pdf'),
  'Not your lesson', '… and cannot add one');
reset role;

select t_as(:'admin'); set role authenticated;
select t_ok((select count(*) = 2 from lesson_files where lesson_id = :'lr'), 'the Dars team can see a lesson''s files');
reset role;

-- After the 30 days the room no longer lists the file (nothing is deleted)
update lesson_files set expires_at = now() - interval '1 minute' where id = :'f1';
select t_as(:'tut'); set role authenticated;
select t_ok((select count(*) = 1 and bool_and(name = 'photo.jpg') from lesson_room_files(:'lr')), 'an expired file is no longer listed in the room');
reset role;
select t_ok((select count(*) = 2 from lesson_files where lesson_id = :'lr'), '… but its row is kept');

select t_ok(not is_lesson_member('not-a-uuid') and not is_lesson_member(null), 'a broken folder name is never a lesson');

-- clean up so later test files see the same data as before
delete from lesson_files where lesson_id = :'lr';
delete from storage.objects where bucket_id = 'lesson-files';
delete from lessons where id = :'lr';
