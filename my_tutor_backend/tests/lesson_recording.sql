-- 21 Dec 2026: feature 7, lesson recording (board and voice).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set tut   '00000000-0000-0000-0000-0000000000c2'
\set ra    '00000000-0000-0000-0000-00000021b1b1'
\set rm    '00000000-0000-0000-0000-00000021b2b2'
\set rp    '00000000-0000-0000-0000-00000021b3b3'
\set ro    '00000000-0000-0000-0000-00000021b4b4'

\ir ../supabase/migrations/20261221000055_lesson_recording.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'tut', :'admin');
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'ra', 'ra@test.dars', null, '{"full_name":"Adult Student","role":"student"}'),
  (:'rm', 'rm@test.dars', null, '{"full_name":"Teen Student","role":"student"}'),
  (:'rp', 'rp@test.dars', null, '{"full_name":"Teen Parent","role":"parent"}'),
  (:'ro', 'ro@test.dars', null, '{"full_name":"Someone Else","role":"student"}')
on conflict (id) do nothing;
update profiles set status = 'active' where id in (:'ra', :'rm', :'rp', :'ro');
update profiles set birth_year = extract(year from now())::int - 30 where id in (:'ra', :'rp', :'ro');
update profiles set birth_year = extract(year from now())::int - 15 where id = :'rm';
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'rm', :'rp', 'RECTEST1', 'approved', now())
on conflict (student_id) do update set parent_id = excluded.parent_id, status = 'approved';
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, status, price)
values (:'ra', :'tut', 'math', now() - interval '5 minutes', 60, 'confirmed', 10) returning id as la \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, status, price)
values (:'rm', :'tut', 'math', now() - interval '5 minutes', 60, 'confirmed', 10) returning id as lm \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, status, price)
values (:'ra', :'tut', 'math', now() + interval '3 days', 60, 'confirmed', 10) returning id as lf \gset

\echo '--- off until Admin switches it on'
update app_settings set value = 'false' where key = 'recording_enabled';
select t_ok((select value = 'false'::jsonb from app_settings where key = 'recording_enabled'), 'the switch starts off');
select t_as(:'tut'); set role authenticated;
select t_ok((lesson_recording_state(:'la')->>'reason') = 'off', 'switch off: the room shows no recording');
select t_err(format($$select set_lesson_recording_consent(%L, true)$$, :'la'), 'not available', 'switch off: nobody can agree');
select t_err(format($$select start_lesson_recording(%L)$$, :'la'), 'not available', 'switch off: nothing starts');
reset role;
update app_settings set value = 'true' where key = 'recording_enabled';

\echo '--- strangers'
select t_as(:'ro'); set role authenticated;
select t_err(format($$select lesson_recording_state(%L)$$, :'la'), 'Not your lesson', 'someone else can''t see the lesson''s recording state');
select t_err(format($$select set_lesson_recording_consent(%L, true)$$, :'la'), 'Not your lesson', '… or agree for it');
reset role;

\echo '--- both must agree, for this lesson'
select t_as(:'tut'); set role authenticated;
select t_ok((lesson_recording_state(:'la')->>'reason') = 'tutor', 'nobody agreed yet: the tutor''s yes is missing');
select t_err(format($$select start_lesson_recording(%L)$$, :'la'), 'tutor has not agreed', 'can''t start without the tutor');
select t_ok((set_lesson_recording_consent(:'la', true)->>'reason') = 'student', 'tutor agreed: the student''s yes is missing');
select t_err(format($$select start_lesson_recording(%L)$$, :'la'), 'student has not agreed', 'can''t start without the student');
reset role;
select t_as(:'ra'); set role authenticated;
select t_ok((set_lesson_recording_consent(:'la', true)->>'can_record')::boolean, 'student agreed: it can record');
select t_ok((lesson_recording_state(:'la')->>'parent_needed')::boolean = false, 'an adult needs no parent');
select t_ok((lesson_recording_state(:'lf')->>'reason') = 'time', 'a lesson three days away can''t be recorded now');
reset role;

\echo '--- start and pieces'
select t_as(:'tut'); set role authenticated;
select (start_lesson_recording(:'la')->>'id') as rec \gset
select t_ok((start_lesson_recording(:'la')->>'id') = :'rec', 'starting again gives the same recording (one at a time)');
select t_ok((lesson_recording_state(:'la')->'active'->>'id') = :'rec', 'the state shows it as on');
-- the tutor's piece goes into his own folder
insert into storage.objects (bucket_id, name) values ('lesson-recordings', :'rec' || '/' || :'tut' || '/0-voice.m4a');
select t_err(format($$insert into storage.objects (bucket_id, name) values ('lesson-recordings', %L)$$, :'rec' || '/' || :'ra' || '/0-voice.m4a'),
  'row-level security', 'nobody can put a file in the other person''s folder');
select add_lesson_recording_part(:'rec', 'voice', 0, :'rec' || '/' || :'tut' || '/0-voice.m4a', 120, 300000, 500000, 'audio/mp4');
select add_lesson_recording_part(:'rec', 'voice', 0, :'rec' || '/' || :'tut' || '/0-voice.m4a', 120, 300000, 500000, 'audio/mp4');
select t_err(format($$select add_lesson_recording_part(%L, 'voice', 1, %L, 0, 1000, 10, 'audio/mp4')$$, :'rec', :'rec' || '/' || :'tut' || '/1-voice.m4a'),
  'Upload the file first', 'a piece must be uploaded before it is listed');
select t_err(format($$select add_lesson_recording_part(%L, 'voice', 1, %L, 0, 1000, 10, 'audio/mp4')$$, :'rec', :'rec' || '/' || :'ra' || '/1-voice.m4a'),
  'Wrong file place', 'a piece can''t be listed in someone else''s folder');
select t_err(format($$select add_lesson_recording_part(%L, 'video', 1, %L, 0, 1000, 10, 'video/mp4')$$, :'rec', :'rec' || '/' || :'tut' || '/1-x.mp4'),
  'Unknown piece', 'video pieces are refused');
reset role;
select t_ok((select count(*) = 1 and sum(bytes) = 500000 from lesson_recording_parts where recording_id = :'rec'), 'the same piece listed twice counts once');
select t_ok((select bytes = 500000 from lesson_recordings where id = :'rec'), 'the recording''s size adds up');
select t_ok((select allowed_mime_types @> array['audio/webm', 'audio/mp4', 'application/json'] and not public and file_size_limit = 10485760
             from storage.buckets where id = 'lesson-recordings'), 'a private bucket, sound and board files, 10 MB a piece');
select t_as(:'ra'); set role authenticated;
insert into storage.objects (bucket_id, name) values ('lesson-recordings', :'rec' || '/' || :'ra' || '/0-voice.webm');
select add_lesson_recording_part(:'rec', 'voice', 0, :'rec' || '/' || :'ra' || '/0-voice.webm', 900, 290000, 400000, 'audio/webm');
insert into storage.objects (bucket_id, name) values ('lesson-recordings', :'rec' || '/' || :'ra' || '/0-board.json');
select add_lesson_recording_part(:'rec', 'board', 0, :'rec' || '/' || :'ra' || '/0-board.json', 0, 290000, 2000, 'application/json');
select t_ok(jsonb_array_length(lesson_recording_parts(:'rec')->'parts') = 3, 'the student plays it: 3 pieces');
select t_ok((select count(*) = 3 from storage.objects where bucket_id = 'lesson-recordings'), 'the student can read the 3 files (signed links)');
delete from storage.objects where bucket_id = 'lesson-recordings';
update storage.objects set name = name || 'x' where bucket_id = 'lesson-recordings';
select t_ok((select count(*) = 3 from storage.objects where bucket_id = 'lesson-recordings' and name not like '%x'), 'the student can''t delete or rename any piece');
select t_ok((select bool_and(p->>'role' = case when p->>'path' like '%' || :'tut' || '%' then 'tutor' else 'student' end)
             from jsonb_array_elements(lesson_recording_parts(:'rec')->'parts') p), 'each piece says who spoke');
reset role;
select t_as(:'ro'); set role authenticated;
select t_ok((select count(*) = 0 from storage.objects where bucket_id = 'lesson-recordings'), 'someone else can''t read the files');
select t_err(format($$select lesson_recording_parts(%L)$$, :'rec'), 'can''t play', '… or list the pieces');
select t_ok(my_lesson_recordings() = '[]'::jsonb, '… and sees no recordings');
select t_err(format($$select stop_lesson_recording(%L)$$, :'rec'), 'Not your lesson', '… and can''t stop it');
select t_err(format($$select delete_lesson_recording(%L)$$, :'rec'), 'can''t delete', '… or delete it');
reset role;

\echo '--- stop'
select t_as(:'ra'); set role authenticated;
select t_ok((stop_lesson_recording(:'rec')->>'status') = 'ready', 'the student can stop it');
select t_ok((lesson_recording_state(:'la')->'active') = 'null'::jsonb, 'nothing is on after the stop');
reset role;
select t_ok((select expires_at between now() + interval '29 days 23 hours' and now() + interval '30 days 1 hour' from lesson_recordings where id = :'rec'),
  'kept 30 days from the stop');
select t_as(:'tut'); set role authenticated;
-- a piece left on the phone can still go up after the stop
insert into storage.objects (bucket_id, name) values ('lesson-recordings', :'rec' || '/' || :'tut' || '/1-voice.m4a');
select add_lesson_recording_part(:'rec', 'voice', 1, :'rec' || '/' || :'tut' || '/1-voice.m4a', 300120, 100000, 160000, 'audio/mp4');
select t_ok(jsonb_array_length(my_lesson_recordings(:'la')) = 1 and (my_lesson_recordings(:'la')->0->>'pieces')::int = 4,
  'a piece uploaded after the stop is added (4 pieces)');
reset role;
update lesson_recordings set stopped_at = now() - interval '25 hours' where id = :'rec';
select t_as(:'tut'); set role authenticated;
select t_err(format($$insert into storage.objects (bucket_id, name) values ('lesson-recordings', %L)$$, :'rec' || '/' || :'tut' || '/2-voice.m4a'),
  'row-level security', 'no new pieces a day after the stop');
reset role;
update lesson_recordings set stopped_at = now() where id = :'rec';

\echo '--- taking the yes back stops it'
select t_as(:'tut'); set role authenticated;
select (start_lesson_recording(:'la')->>'id') as rec2 \gset
select t_ok((set_lesson_recording_consent(:'la', false)->>'reason') = 'tutor', 'the tutor takes back the yes');
reset role;
select t_ok((select status = 'ready' and stop_reason = 'consent' from lesson_recordings where id = :'rec2'), '… and the recording that was on stops');
select t_as(:'tut'); set role authenticated;
select t_err(format($$insert into storage.objects (bucket_id, name) values ('lesson-recordings', %L)$$, :'rec2' || '/' || :'tut' || '/0-voice.m4a'),
  'row-level security', 'after taking it back, the tutor can''t upload pieces');
reset role;

\echo '--- a 13-17 account needs the linked parent'
select t_as(:'tut'); set role authenticated;
select t_ok((set_lesson_recording_consent(:'lm', true)->>'reason') = 'parent', 'teen lesson: the parent''s yes is missing first');
reset role;
select t_as(:'rm'); set role authenticated;
select t_ok((set_lesson_recording_consent(:'lm', true)->>'reason') = 'parent', 'the teen agrees, still waiting for the parent');
select t_err(format($$select start_lesson_recording(%L)$$, :'lm'), 'parent has not allowed', 'can''t start without the parent');
select t_err(format($$select set_child_recording_permission(%L, true)$$, :'rm'), 'Only the linked parent', 'the teen can''t allow it for himself');
reset role;
select t_as(:'ro'); set role authenticated;
select t_err(format($$select set_child_recording_permission(%L, true)$$, :'rm'), 'Only the linked parent', 'another adult can''t allow it');
reset role;
select t_as(:'rp'); set role authenticated;
select t_ok(child_recording_permission(:'rm') = false, 'the parent''s choice starts as no');
select t_ok(set_child_recording_permission(:'rm', true), 'the parent allows lesson recordings');
reset role;
select t_as(:'rm'); set role authenticated;
select t_ok((lesson_recording_state(:'lm')->>'can_record')::boolean, 'now the teen''s lesson can record');
select (start_lesson_recording(:'lm')->>'id') as rec3 \gset
insert into storage.objects (bucket_id, name) values ('lesson-recordings', :'rec3' || '/' || :'rm' || '/0-voice.webm');
select add_lesson_recording_part(:'rec3', 'voice', 0, :'rec3' || '/' || :'rm' || '/0-voice.webm', 0, 1000, 100, 'audio/webm');
reset role;
select t_as(:'rp'); set role authenticated;
select t_ok(jsonb_array_length(my_lesson_recordings()) = 1 and (my_lesson_recordings()->0->>'i_am') = 'parent', 'the parent sees the child''s recording');
select t_ok(jsonb_array_length(lesson_recording_parts(:'rec3')->'parts') = 1, '… and can play it');
select t_ok(set_child_recording_permission(:'rm', false) = false, 'the parent takes it back');
reset role;
select t_ok((select status = 'ready' and stop_reason = 'consent' from lesson_recordings where id = :'rec3'), '… which stops the recording that was on');
select t_as(:'rp'); set role authenticated;
select delete_lesson_recording(:'rec3');
select t_ok(my_lesson_recordings() = '[]'::jsonb, 'the parent deletes it: gone from the list');
reset role;
select t_ok((select count(*) = 1 from recording_purge_queue where recording_id = :'rec3' and status = 'waiting'), '… and its file is queued for removal');

\echo '--- group lessons are not recorded'
reset role;
select id as gid from group_lessons limit 1 \gset
update lessons set starts_at = now() where id = :'lf';
update lessons set group_id = :'gid' where id = :'lf';
select t_as(:'tut'); set role authenticated;
select t_ok((lesson_recording_state(:'lf')->>'reason') = 'group', 'a group seat can''t be recorded');
select t_err(format($$select set_lesson_recording_consent(%L, true)$$, :'lf'), 'Group lessons', '… nobody can agree for it');
reset role;
update lessons set group_id = null where id = :'lf';
update lessons set starts_at = now() + interval '3 days' where id = :'lf';

\echo '--- the timer: too long, then expired'
select t_as(:'tut'); set role authenticated;
select set_lesson_recording_consent(:'la', true);
select (start_lesson_recording(:'la')->>'id') as rec4 \gset
reset role;
update lesson_recordings set started_at = now() - interval '3 hours' where id = :'rec4';
select expire_lesson_recordings();
select t_ok((select status = 'ready' and stop_reason = 'time' from lesson_recordings where id = :'rec4'), 'a recording on for more than 2 hours stops by itself');
update lesson_recordings set expires_at = now() - interval '1 minute' where id = :'rec';
select t_ok(expire_lesson_recordings() >= 1, 'the timer expires recordings past their keep days');
select t_ok((select status = 'expired' from lesson_recordings where id = :'rec'), '… marked expired');
select t_ok((select count(*) = 4 from recording_purge_queue where recording_id = :'rec'), '… its 4 files queued for removal');
select t_as(:'tut'); set role authenticated;
select t_ok(not exists (select 1 from jsonb_array_elements(my_lesson_recordings()) x where x->>'id' = :'rec'), 'an expired recording is no longer listed');
select t_err(format($$select lesson_recording_parts(%L)$$, :'rec'), 'can''t play', '… and can''t be played');
select t_ok((select count(*) = 0 from storage.objects where bucket_id = 'lesson-recordings' and name like :'rec' || '/%'), '… and its files can''t be read');
reset role;

\echo '--- removal queue (edge function, secret key only)'
select t_as(:'tut'); set role authenticated;
select t_err($$select recording_purge_claim(10)$$, 'permission denied', 'app users can''t claim the removal queue');
reset role;
select t_service(); set role service_role;
select (recording_purge_claim(100)) as claimed \gset
select t_ok(jsonb_array_length(:'claimed'::jsonb) = 5, 'the function claims the 5 waiting files');
select t_ok(recording_purge_claim(100) = '[]'::jsonb, 'claimed files are not handed out twice');
select recording_purge_done(array(select (x->>'id')::bigint from jsonb_array_elements(:'claimed'::jsonb) x), true);
reset role;
select t_ok((select count(*) = 0 from recording_purge_queue where status <> 'done'), 'done files are marked done');

\echo '--- admin'
select t_as(:'tut'); set role authenticated;
select t_err($$select admin_lesson_recordings()$$, 'Admins only', 'a tutor can''t see the admin list');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok(jsonb_array_length(admin_lesson_recordings()) >= 4, 'admin sees the recordings list');
select t_err(format($$select lesson_recording_parts(%L)$$, :'rec4'), 'can''t play', 'admin can''t play a recording');
select t_ok((select count(*) = 0 from storage.objects where bucket_id = 'lesson-recordings'), '… or read its files');
select admin_delete_lesson_recording(:'rec4', 'test');
reset role;
select t_ok((select status = 'deleted' and delete_note = 'test' from lesson_recordings where id = :'rec4'), 'admin can delete a recording');
