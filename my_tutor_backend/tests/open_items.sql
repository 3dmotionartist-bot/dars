-- Open items of 18 Dec 2026 (security review of PR #62 + tester notes).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set tut2  '00000000-0000-0000-0000-0000000000c2'

-- other test files re-run older migrations; put this round's functions back first.
\ir ../supabase/migrations/20261218000048_open_items.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'stu', :'tut', :'tut2');
update lessons set status = 'cancelled', awaiting_tutor = false where tutor_id = :'tut' and starts_at > now() - interval '3 hours' and status in ('confirmed', 'pending_payment');
update tutor_profiles set instant_booking = true, trial_price = null where user_id = :'tut';
update app_settings set value = 'true' where key = 'bookable_without_hours';
select t_set_balance(:'stu', 100000);
select (date_trunc('hour', now()) + interval '25 days') as t0 \gset

\echo '--- 18 Dec (review 1) chat files: only known kinds, in the right bucket'
select id as cv from conversations where student_id = :'stu' and tutor_id = :'tut' \gset
select :'tut' || '/' || :'cv' || '/1734500000000' as base \gset
select t_as(:'tut'); set role authenticated;
select t_err(format('insert into messages (conversation_id, sender_id, kind, body, file_url) values (%L, %L, %L, %L, %L)',
  :'cv', :'tut', 'voice', '🎤', 'voice-notes/' || :'base' || '.exe'), 'This file type is not allowed', 'a "voice note" that is a program (.exe) is refused');
select t_err(format('insert into messages (conversation_id, sender_id, kind, body, file_url) values (%L, %L, %L, %L, %L)',
  :'cv', :'tut', 'file', 'run.bat', 'chat-files/' || :'base' || '.bat'), 'This file type is not allowed', 'a .bat file is refused');
select t_err(format('insert into messages (conversation_id, sender_id, kind, body, file_url) values (%L, %L, %L, %L, %L)',
  :'cv', :'tut', 'image', 'x.svg', 'chat-files/' || :'base' || '.svg'), 'This file type is not allowed', 'an SVG "picture" is refused');
select t_err(format('insert into messages (conversation_id, sender_id, kind, body, file_url) values (%L, %L, %L, %L, %L)',
  :'cv', :'tut', 'voice', '🎤', 'chat-files/' || :'base' || '.m4a'), 'This file type is not allowed', 'a voice note from the wrong bucket is refused');
insert into messages (conversation_id, sender_id, kind, body, file_url)
values (:'cv', :'tut', 'voice', '🎤', 'voice-notes/' || :'base' || '.m4a') returning id as v1 \gset
insert into messages (conversation_id, sender_id, kind, body, file_url)
values (:'cv', :'tut', 'image', 'a.jpg', 'chat-files/' || :'base' || '.jpg') returning id as i1 \gset
insert into messages (conversation_id, sender_id, kind, body, file_url)
values (:'cv', :'tut', 'file', 'Lesson 3.pdf', 'chat-files/' || :'base' || '.pdf') returning id as f1 \gset
insert into messages (conversation_id, sender_id, kind, body, file_url)
values (:'cv', :'tut', 'file', 'clip.mp4', 'chat-files/' || :'base' || '.mp4') returning id as m1 \gset
reset role;
select t_ok((select count(*) = 4 from messages where id in (:'v1', :'i1', :'f1', :'m1')), 'voice m4a, a jpg, a PDF and an mp4 video still go through');
select t_ok((select body = 'Lesson 3.pdf' from messages where id = :'f1'), '… and the PDF keeps its name');

\echo '--- 18 Dec (review 7) a file name loses right-to-left marks'
select t_as(:'tut'); set role authenticated;
insert into messages (conversation_id, sender_id, kind, body, file_url)
values (:'cv', :'tut', 'file', 'photo' || chr(8238) || 'gpj.pdf', 'chat-files/' || :'base' || '1.pdf') returning id as f2 \gset
insert into messages (conversation_id, sender_id, kind, body, file_url)
values (:'cv', :'tut', 'file', chr(8294) || 'notes' || chr(8297) || '.pdf', 'chat-files/' || :'base' || '2.pdf') returning id as f3 \gset
reset role;
select t_ok((select body = 'photogpj.pdf' and position(chr(8238) in body) = 0 from messages where id = :'f2'),
  'U+202E is removed, so the name reads with its real ending (.pdf)');
select t_ok((select body = 'notes.pdf' from messages where id = :'f3'), 'U+2066 / U+2069 are removed too');
select t_ok(strip_bidi('a' || chr(8206) || chr(8207) || chr(8234) || chr(8235) || chr(8236) || chr(8237) || chr(1564) || 'b') = 'ab',
  'every direction mark is removed');

\echo '--- 18 Dec (review 1) storage refuses programs and unknown files in the chat buckets'
select t_ok(not storage_name_ok('voice-notes', :'tut' || '/c/1.exe'), 'storage: .exe in voice notes is refused');
select t_ok(not storage_name_ok('chat-files', :'tut' || '/c/1.js'), 'storage: .js in chat files is refused');
select t_ok(not storage_name_ok('homework', :'tut' || '/1.bat'), 'storage: a .bat is refused in every bucket');
select t_ok(not storage_name_ok('library', :'tut' || '/x/run.HTA'), 'storage: upper case does not get around it');
select t_ok(not storage_name_ok('chat-files', :'tut' || '/c/1'), 'storage: a chat file with no extension is refused');
select t_ok(storage_name_ok('voice-notes', :'tut' || '/c/1.m4a') and storage_name_ok('voice-notes', :'tut' || '/c/1.webm')
            and storage_name_ok('chat-files', :'tut' || '/c/1.pdf') and storage_name_ok('chat-files', :'tut' || '/c/1.heic')
            and storage_name_ok('receipts', :'tut' || '/1.jpg') and storage_name_ok('avatars', :'tut' || '/me'),
  'storage: voice m4a/webm, PDF, HEIC, a receipt picture and an avatar still go through');
select t_ok((select count(*) = 2 from pg_policies where schemaname = 'storage' and tablename = 'objects'
             and policyname in ('safe file names insert', 'safe file names update') and permissive = 'RESTRICTIVE'),
  'storage: the check is a restrictive policy on insert and update');
select t_as(:'tut'); set role authenticated;
select t_err(format('insert into storage.objects (bucket_id, name) values (%L, %L)', 'voice-notes', :'tut' || '/' || :'cv' || '/1734500000001.exe'),
  'row-level security', 'storage: the tutor cannot upload an .exe into voice notes');
insert into storage.objects (bucket_id, name) values ('voice-notes', :'tut' || '/' || :'cv' || '/1734500000001.m4a');
reset role;
select t_ok(exists (select 1 from storage.objects where name = :'tut' || '/' || :'cv' || '/1734500000001.m4a'), 'storage: a real voice note uploads');
delete from storage.objects where name = :'tut' || '/' || :'cv' || '/1734500000001.m4a';
select t_ok((select not ('image/*' = any (allowed_mime_types)) and 'image/png' = any (allowed_mime_types) and file_size_limit = 50 * 1024 * 1024
             from storage.buckets where id = 'chat-files'), 'chat files: named picture types (no SVG), 50 MB');
select t_ok((select file_size_limit = 5 * 1024 * 1024 from storage.buckets where id = 'voice-notes'), 'voice notes: 5 MB');

\echo '--- 18 Dec (review 2) no-show: only a real stay inside the lesson time counts'
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz, 60, 'math') ->> 'lesson_id') as n1 \gset
select (book_lesson(:'tut', :'t0'::timestamptz + interval '2 hours', 60, 'math') ->> 'lesson_id') as n2 \gset
select (book_lesson(:'tut', :'t0'::timestamptz + interval '4 hours', 60, 'math') ->> 'lesson_id') as n3 \gset
select (book_lesson(:'tut', :'t0'::timestamptz + interval '6 hours', 60, 'math') ->> 'lesson_id') as n4 \gset
select (book_lesson(:'tut', :'t0'::timestamptz + interval '8 hours', 60, 'math') ->> 'lesson_id') as n5 \gset
reset role;
select now() - interval '30 minutes' as st \gset
update lessons set starts_at = :'st', awaiting_tutor = false where id in (:'n1', :'n2', :'n3', :'n4', :'n5');
-- n1: joined 50 minutes before the start for 10 minutes (outside the lesson time)
insert into lesson_attendance (lesson_id, user_id, event, at) values
  (:'n1', :'stu', 'join', :'st'::timestamptz - interval '50 minutes'), (:'n1', :'stu', 'leave', :'st'::timestamptz - interval '40 minutes');
-- n2: joined inside the lesson time and left after 40 seconds
insert into lesson_attendance (lesson_id, user_id, event, at) values
  (:'n2', :'stu', 'join', :'st'::timestamptz + interval '1 minute'), (:'n2', :'stu', 'leave', :'st'::timestamptz + interval '1 minute 40 seconds');
-- n3: an old build's join with no leave and no heartbeat
insert into lesson_attendance (lesson_id, user_id, event, at) values (:'n3', :'stu', 'join', :'st'::timestamptz + interval '2 minutes');
-- n4: joined 3 minutes before the start and stayed: heartbeats until 3 minutes after the start
insert into lesson_attendance (lesson_id, user_id, event, at, until) values
  (:'n4', :'stu', 'join', :'st'::timestamptz - interval '3 minutes', :'st'::timestamptz + interval '3 minutes');
-- n5: joined, left after 1 minute, came back for 2 minutes more (3 minutes in all)
insert into lesson_attendance (lesson_id, user_id, event, at) values
  (:'n5', :'stu', 'join', :'st'::timestamptz + interval '1 minute'), (:'n5', :'stu', 'leave', :'st'::timestamptz + interval '2 minutes'),
  (:'n5', :'stu', 'join', :'st'::timestamptz + interval '5 minutes'), (:'n5', :'stu', 'leave', :'st'::timestamptz + interval '7 minutes');
select t_ok(lesson_presence_seconds(:'n4', :'stu') = 360, 'presence counts from 5 minutes before the start: 6 minutes for n4');
select t_ok(lesson_presence_seconds(:'n5', :'stu') = 180, '… and adds the pieces of a stay that was cut: 3 minutes for n5');
select t_as(:'tut'); set role authenticated;
select report_student_no_show(:'n1');
select report_student_no_show(:'n2');
select report_student_no_show(:'n3');
select t_err(format('select report_student_no_show(%L)', :'n4'), 'The student joined this lesson', 'a student who stayed 6 minutes cannot be marked as a no-show');
select t_err(format('select report_student_no_show(%L)', :'n5'), 'The student joined this lesson', 'two short stays that add up to 3 minutes count too');
reset role;
select t_ok((select count(*) = 3 from lessons where id in (:'n1', :'n2', :'n3') and status = 'no_show'),
  'a join an hour early, a 40-second join, or a join with no heartbeat does not block "no-show"');
select t_ok((select value #>> '{}' = '2' from app_settings where key = 'attendance_min_minutes'), 'the minimum stay is a setting (2 minutes)');

\echo '--- 18 Dec (review 2) the app''s heartbeat moves the open join, with no new rows'
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '10 hours', 60, 'math') ->> 'lesson_id') as h1 \gset
reset role;
update lessons set starts_at = now() - interval '10 minutes', awaiting_tutor = false where id = :'h1';
select t_as(:'stu'); set role authenticated;
select log_lesson_attendance(:'h1', 'join', 'android');
reset role;
update lesson_attendance set at = now() - interval '4 minutes', until = now() - interval '4 minutes' where lesson_id = :'h1';
select t_as(:'stu'); set role authenticated;
select log_lesson_attendance(:'h1', 'here', 'android');
select log_lesson_attendance(:'h1', 'here', 'android');
reset role;
select t_ok((select count(*) = 1 and max(until) > now() - interval '5 seconds' from lesson_attendance where lesson_id = :'h1'),
  'a heartbeat updates the open join (still one row)');
select t_ok(student_attended(:'h1'), '… so four minutes in the room counts as attended');
select t_as(:'stu'); set role authenticated;
select log_lesson_attendance(:'h1', 'leave', 'android');
select log_lesson_attendance(:'h1', 'here', 'android');
reset role;
select t_ok((select count(*) filter (where event = 'join') = 2 and count(*) = 3 from lesson_attendance where lesson_id = :'h1'),
  'a heartbeat after leaving starts a new join (the join was lost)');
select t_as(:'stu'); set role authenticated;
select t_err(format('select log_lesson_attendance(%L, %L, %L)', :'h1', 'party', 'x'), 'Unknown event', 'other events are refused');
select log_lesson_attendance(:'h1', 'join');
reset role;
select t_ok((select count(*) = 4 from lesson_attendance where lesson_id = :'h1'), 'old builds (two-argument call) still log a join');

\echo '--- 18 Dec (review 4) the tutor cannot cancel after the lesson started'
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '12 hours', 60, 'math') ->> 'lesson_id') as k1 \gset
select (book_lesson(:'tut', :'t0'::timestamptz + interval '14 hours', 60, 'math') ->> 'lesson_id') as k2 \gset
reset role;
update lessons set starts_at = now() - interval '5 minutes', awaiting_tutor = false where id = :'k1';
update lessons set awaiting_tutor = false where id = :'k2';
select t_as(:'tut'); set role authenticated;
select t_err(format('select cancel_lesson(%L, %L)', :'k1', 'late'), 'has started', 'a started lesson cannot be cancelled by the tutor');
select (cancel_lesson(:'k2', 'ill') ->> 'refunded')::numeric > 0 as k2ok \gset
reset role;
select t_ok((select status = 'confirmed' from lessons where id = :'k1'), '… it stays booked');
select t_ok(:'k2ok'::boolean, 'a lesson that has not started yet can still be cancelled by the tutor');
select t_ok((select ar like 'بدأ هذا الدرس%' from server_texts where id = 2202), 'the refusal has Arabic');

\echo '--- 18 Dec (review 5) closed-package refund: never more than paid minus what came back'
reset role;
insert into packages (student_id, tutor_id, total_hours, used_minutes, price, status)
values (:'stu', :'tut', 4, 0, 100, 'active') returning id as pk \gset
insert into wallet_transactions (user_id, amount, kind, package_id, note) values (:'stu', -100, 'booking', :'pk', 'open items package');
update packages set used_minutes = 120 where id = :'pk';
select t_as(:'admin'); set role authenticated;
select t_ok(admin_refund_package(:'pk', 'open items') = 50, 'closing it returns the unused half (50)');
reset role;
-- something else already gave 45 of the rest back (for example a manual refund)
insert into wallet_transactions (user_id, amount, kind, package_id, note) values (:'stu', 45, 'refund', :'pk', 'manual');
select wallet_balance(:'stu') as b0 \gset
update packages set used_minutes = 0 where id = :'pk';     -- both booked hours come back (50 worth)
select t_ok(wallet_balance(:'stu') = :b0 + 5, 'the lessons coming back return only the 5 that was still owed');
select t_ok((select sum(amount) = 100 from wallet_transactions where package_id = :'pk' and kind = 'refund'), 'in all, never more than the 100 paid');

\echo '--- 18 Dec (review 6) secret settings by a fixed list'
select t_ok(is_secret_setting('turn_credential') and is_secret_setting('gemini_api_key') and is_secret_setting('relay_token'),
  'the TURN password and keys are secret');
insert into secret_settings (key) values ('call_relay_extra') on conflict do nothing;
select t_ok(is_secret_setting('call_relay_extra'), 'a listed key is secret whatever its name');
select t_ok(not is_secret_setting('attendance_min_minutes'), 'a normal setting is not');
select t_as(:'admin'); set role authenticated;
select admin_set_setting('call_relay_extra', '"s3cr3t-value"') is null as x \gset
select admin_set_setting('turn_credential', '"another-s3cr3t"') is null as x \gset
select admin_set_setting('attendance_min_minutes', '2') is null as x \gset
select t_ok((select value is null from admin_settings_last_changes() where key = 'call_relay_extra')
            and (select value is null from admin_settings_last_changes() where key = 'turn_credential'),
  'the settings history shows who and when, never the secret');
select t_ok((select value = '2'::jsonb from admin_settings_last_changes() where key = 'attendance_min_minutes'), '… a normal setting shows its value');
select t_ok((select bool_and(value is null) from admin_setting_history('turn_credential', 50)), 'the one-setting history hides it too');
reset role;
select t_ok(not exists (select 1 from audit_log where action = 'setting' and data::text like '%s3cr3t%'),
  'the secret value is not written to the audit log at all');
select t_ok((select data = '{"secret": true}'::jsonb from audit_log where action = 'setting' and target = 'call_relay_extra' order by id desc limit 1),
  '… only that it changed');
select t_ok(not has_table_privilege('authenticated', 'secret_settings', 'select'), 'the list itself is not readable by users');
delete from secret_settings where key = 'call_relay_extra';
select t_as(:'admin'); set role authenticated;
select admin_set_setting('turn_credential', '"x"') is null as x \gset
reset role;

\echo '--- 18 Dec (tester) delete a whole game or material'
select t_as(:'tut'); set role authenticated;
select save_teach_item('{"kind":"quiz","title":"delete me","body":{"questions":[{"t":"tf","q":"1 = 1","answer":true}]}}'::jsonb) as d1 \gset
select save_teach_item('{"kind":"quiz","title":"played","body":{"questions":[{"t":"tf","q":"2 = 2","answer":true}]}}'::jsonb) as d2 \gset
select save_teach_item('{"kind":"material","title":"notes","body":{"note":"read page 3"}}'::jsonb) as d3 \gset
reset role;
insert into quiz_results (student_id, item_id, kind, title) values (:'stu', :'d2', 'practice', 'played');
select t_as(:'tut2'); set role authenticated;
select t_err(format('select delete_teach_item(%L)', :'d1'), 'Item not found', 'another tutor cannot delete it');
select t_as(:'tut'); set role authenticated;
select (delete_teach_item(:'d1') ->> 'deleted')::boolean as del1 \gset
select (delete_teach_item(:'d2') ->> 'deleted')::boolean as del2 \gset
select (delete_teach_item(:'d3') ->> 'deleted')::boolean as del3 \gset
select t_ok(not exists (select 1 from jsonb_array_elements(my_teach_items(null)) e where e->>'id' in (:'d1', :'d2', :'d3')),
  'deleted items leave the tutor''s list');
reset role;
select t_ok(:'del1'::boolean and :'del3'::boolean and not exists (select 1 from teach_items where id in (:'d1', :'d3')),
  'a game and a material nobody used are deleted for good');
select t_ok(not :'del2'::boolean and (select archived_at is not null and library = 'no' from teach_items where id = :'d2'),
  'a game with results is hidden instead, so the results keep their title');
select t_ok((select count(*) = 1 from quiz_results where item_id = :'d2'), '… and the results stay');
select t_ok(not has_function_privilege('anon', 'delete_teach_item(uuid)', 'execute'), 'a signed-out caller cannot run it');
select t_ok(exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'library delete'),
  'the owner may remove the item''s own library file');
