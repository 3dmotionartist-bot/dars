-- Build 83 full app test fixes (18 Dec 2026).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'

-- tests/batch5.sql and others re-run older migrations; put this round's functions back first.
\ir ../supabase/migrations/20261218000045_build83.sql

reset role;
update profiles set status = 'active' where id in (:'stu', :'tut');
update lessons set status = 'cancelled', awaiting_tutor = false where tutor_id = :'tut' and starts_at > now() - interval '3 hours' and status in ('confirmed', 'pending_payment');
update tutor_profiles set instant_booking = true, trial_price = null where user_id = :'tut';
delete from availability_slots where tutor_id = :'tut';
delete from tutor_level_prices where tutor_id = :'tut';
update app_settings set value = 'true' where key = 'bookable_without_hours';
select t_set_balance(:'stu', 100000);
select (date_trunc('hour', now()) + interval '20 days') as t0 \gset

\echo '--- Build 83 (9.2) no-show is refused when the student was in the lesson room'
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz, 60, 'math') ->> 'lesson_id') as n1 \gset
select (book_lesson(:'tut', :'t0'::timestamptz + interval '2 hours', 60, 'math') ->> 'lesson_id') as n2 \gset
reset role;
update lessons set starts_at = now() - interval '30 minutes', awaiting_tutor = false where id in (:'n1', :'n2');
insert into lesson_attendance (lesson_id, user_id, event) values (:'n1', :'stu', 'join');
select t_as(:'tut'); set role authenticated;
select t_err(format('select report_student_no_show(%L)', :'n1'), 'The student joined this lesson',
  'the student joined the room: "student no-show" is refused');
select report_student_no_show(:'n2');
reset role;
select t_ok((select status = 'confirmed' from lessons where id = :'n1'), '… and the lesson stays as it was, the student keeps the money');
select t_ok((select status = 'no_show' from lessons where id = :'n2'), 'a student who never joined can still be marked as a no-show');
select t_ok((select ar from server_texts where id = 2001) like 'دخل الطالب%', 'the refusal has Arabic');

\echo '--- Build 83 (4.4) a tutor cancels: full refund, the student is told why, and it counts in the record'
select t_set_balance(:'stu', 1000);
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '4 hours', 60, 'math') ->> 'lesson_id') as c1 \gset
reset role;
update lessons set awaiting_tutor = false where id = :'c1';
select t_as(:'tut'); set role authenticated;
select (cancel_lesson(:'c1', 'I am ill') ->> 'refunded')::numeric > 0 as refunded \gset
reset role;
select t_ok(:'refunded'::boolean and wallet_balance(:'stu') = 1000, 'the tutor cancels: the student gets the full amount back');
select t_ok((select status = 'cancelled' and cancelled_by = :'tut' and tutor_cancelled and cancel_reason = 'I am ill' from lessons where id = :'c1'),
  '… the lesson is marked as cancelled by the tutor, with the reason');
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'The tutor cancelled a lesson'
                    and data->>'lesson_id' = :'c1' and body like '%Reason: I am ill%' and data->>'body_ar' like '%السبب: I am ill%'
                    and data->>'title_ar' = 'ألغى المعلّم درساً'),
  '… the student is told the refund and the reason (Arabic too)');
select t_ok((select tutor_cancels >= 1 from tutor_stats where tutor_id = :'tut'), '… and it counts in the tutor''s record');

select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '6 hours', 60, 'math') ->> 'lesson_id') as c2 \gset
select cancel_lesson(:'c2', 'changed my mind') is null as x \gset
reset role;
select t_ok((select not tutor_cancelled from lessons where id = :'c2'), 'a student''s cancel does not count against the tutor');

\echo '--- Build 83 (3.6) a package keeps the subject the student picked'
select t_set_balance(:'stu', 100000);
select t_as(:'stu'); set role authenticated;
select t_err(format('select buy_package(p_tutor => %L, p_hours => 4, p_subject => %L)', :'tut', 'chemistry'),
  'does not teach this subject', 'a subject the tutor does not teach is refused');
select (buy_package(p_tutor => :'tut', p_hours => 4, p_subject => 'physics') ->> 'package_id') as pk \gset
select (buy_package(p_tutor => :'tut', p_hours => 4, p_level => null, p_use_wallet => true) ->> 'package_id') as pk_old \gset
select book_from_package(:'pk'::uuid, :'t0'::timestamptz + interval '8 hours', 60) as pl \gset
select book_from_package(:'pk'::uuid, :'t0'::timestamptz + interval '10 hours', 60, 'math') as pl2 \gset
reset role;
select t_ok((select subject_id = 'physics' and status = 'active' from packages where id = :'pk'), 'the package keeps physics and is active at once (paid from the balance)');
select t_ok((select subject_id is null from packages where id = :'pk_old'), 'older builds (no subject) still buy packages');
select t_ok((select subject_id = 'physics' from lessons where id = :'pl'), 'a lesson from the package is in its subject');
select t_ok((select subject_id = 'physics' from lessons where id = :'pl2'), '… even when an older build sends the tutor''s first subject');

\echo '--- Build 83 (3.1) the price filter uses the chosen level''s price'
insert into tutor_level_prices (tutor_id, level_id, price) values (:'tut', 'kids', 10), (:'tut', 'university', 90)
  on conflict do nothing;
select t_ok(exists (select 1 from search_tutors(p_level => 'kids', p_price_max => 15) where id = :'tut'),
  'kids at 10 an hour: found with "up to 15"');
select t_ok(not exists (select 1 from search_tutors(p_level => 'university', p_price_max => 15) where id = :'tut'),
  'university at 90 an hour: not found with "up to 15"');
select t_ok(exists (select 1 from search_tutors(p_level => 'university', p_price_min => 80) where id = :'tut'),
  'university: found with "from 80"');
select t_ok((select level_price = 10 from search_tutors(p_level => 'kids') where id = :'tut'), 'the list shows the chosen level''s price');
delete from tutor_level_prices where tutor_id = :'tut';

\echo '--- Build 83 (11) the decline reason reaches the student'
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '12 hours', 60, 'math') ->> 'lesson_id') as d1 \gset
reset role;
update lessons set awaiting_tutor = true where id = :'d1';
select t_as(:'tut'); set role authenticated;
select answer_booking_request(:'d1', false, 'I travel that week') is null as x \gset
reset role;
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'Booking declined' and data->>'lesson_id' = :'d1'
                    and body like '%Reason: I travel that week%' and data->>'body_ar' like '%السبب: I travel that week%'),
  'the student''s notice says the tutor''s reason (Arabic too)');

\echo '--- Build 83 (chat) a PDF keeps its name'
select id as conv from conversations where student_id = :'stu' and tutor_id = :'tut' limit 1 \gset
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, kind, file_url, body)
  values (:'conv', :'stu', 'file', 'chat-files/' || :'stu' || '/' || :'conv' || '/1766000000001.pdf', 'Week 3 notes.pdf') returning id as f1 \gset
insert into messages (conversation_id, sender_id, kind, file_url, body)
  values (:'conv', :'stu', 'file', 'chat-files/' || :'stu' || '/' || :'conv' || '/1766000000002.pdf', 'call me 0991234567.pdf') returning id as f2 \gset
insert into messages (conversation_id, sender_id, kind, file_url, body)
  values (:'conv', :'stu', 'file', 'chat-files/' || :'stu' || '/' || :'conv' || '/1766000000003.pdf', 'something else.exe') returning id as f3 \gset
insert into messages (conversation_id, sender_id, kind, file_url, body)
  values (:'conv', :'stu', 'file', 'chat-files/' || :'stu' || '/' || :'conv' || '/1766000000004.mp4', 'clip.mp4') returning id as f4 \gset
reset role;
select t_ok((select body from messages where id = :'f1') = 'Week 3 notes.pdf', 'a PDF shows its own name');
select t_ok((select body from messages where id = :'f2') = '📎', 'a name with a phone number is not kept');
select t_ok((select body from messages where id = :'f3') = '📎', 'a name that does not match the file is not kept');
select t_ok((select body from messages where id = :'f4') = '🎬', 'a video keeps its mark');

\echo '--- Build 83 (remark) a trial never costs more a minute than a normal lesson'
update tutor_profiles set trial_price = 8 where user_id = :'tut';
insert into tutor_level_prices (tutor_id, level_id, price) values (:'tut', 'kids', 12) on conflict do nothing;
select set_config('dars.trial', '1', false) is null as x \gset
select t_ok(tutor_price(:'tut', 'kids') = 12, 'kids at 12 an hour: the 20-minute trial costs 4, not 8');
select t_ok(tutor_price(:'tut', 'high') = (select least(24, hourly_price) from tutor_profiles where user_id = :'tut'),
  'other levels: the trial price as set, at most the normal price');
select set_config('dars.trial', '', false) is null as x \gset
select t_ok(tutor_price(:'tut', 'kids') = 12, 'outside a trial the normal price is unchanged');
delete from tutor_level_prices where tutor_id = :'tut';
update tutor_profiles set trial_price = null where user_id = :'tut';

\echo '--- Build 83 (9) a call missed during "Do not disturb" is marked dnd'
select id as conv from conversations where student_id = :'stu' and tutor_id = :'tut' limit 1 \gset
update tutor_profiles set dnd_until = now() + interval '30 minutes' where user_id = :'tut';
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, kind, body) values (:'conv', :'stu', 'call', 'video:kqzpt-mwhra-bcdeg-xyzab');
select call_not_answered('kqzpt-mwhra-bcdeg-xyzab') as missed \gset
reset role;
select t_ok(:'missed'::boolean and (select (data->>'dnd')::boolean from notifications where user_id = :'tut' and data->>'room' = 'kqzpt-mwhra-bcdeg-xyzab'),
  'the tutor''s missed-call notice is marked dnd, so the phone shows it quietly');
update tutor_profiles set dnd_until = null where user_id = :'tut';
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, kind, body) values (:'conv', :'stu', 'call', 'voice:kqzpt-mwhra-bcdeg-xyzac');
select call_not_answered('kqzpt-mwhra-bcdeg-xyzac') as missed \gset
reset role;
select t_ok((select not (data ? 'dnd') from notifications where user_id = :'tut' and data->>'room' = 'kqzpt-mwhra-bcdeg-xyzac'),
  'without Do not disturb the notice is as before');
