-- Batch 5 (16 Dec 2026): one-tap rating with badges, profile stats, reminders to rate and to write the summary.
\set QUIET on
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set s1    '00000000-0000-0000-0000-000000005a01'
\set s2    '00000000-0000-0000-0000-000000005a02'
\set s3    '00000000-0000-0000-0000-000000005a03'
\set t5    '00000000-0000-0000-0000-000000005a09'

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'s1', null, '+963900000501', '{"full_name":"Batch Five One","role":"student"}'),
  (:'s2', null, '+963900000502', '{"full_name":"Batch Five Two","role":"student"}'),
  (:'s3', null, '+963900000503', '{"full_name":"Batch Five Three","role":"student"}'),
  (:'t5', null, '+963900000509', '{"full_name":"Batch Five Tutor","role":"tutor"}');
update tutor_profiles set verification = 'approved', verified_at = now() - interval '90 days', hourly_price = 10 where user_id = :'t5';
select subject_id as subj from tutor_subjects where tutor_id = :'tut' order by subject_id limit 1 \gset

-- Lessons with the new tutor: ended ones (one still "confirmed"), one ahead, one cancelled by the tutor.
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission)
  values (:'s1', :'t5', :'subj', now() - interval '2 hours', 60, 'online', 'confirmed', 10, 1) returning id as a1 \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, delivered_at)
  values (:'s2', :'t5', :'subj', now() - interval '3 days', 60, 'online', 'delivered', 10, 1, now() - interval '3 days') returning id as a2 \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, delivered_at)
  values (:'s3', :'t5', :'subj', now() - interval '4 days', 60, 'online', 'delivered', 10, 1, now() - interval '4 days') returning id as a3 \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission)
  values (:'s1', :'t5', :'subj', now() + interval '2 days', 60, 'online', 'confirmed', 10, 1) returning id as ahead \gset

\echo '--- Batch 5 (6.3) one-tap rating'
select t_as(:'s1'); set role authenticated;
select t_err(format('select rate_lesson(%L, 5)', :'ahead'), 'after it ends', 'a lesson still ahead cannot be rated');
select t_err(format('select rate_lesson(%L, 6)', :'a1'), '1 to 5 stars', 'stars are 1 to 5');
select t_ok((rate_lesson(:'a1', 4)->>'stars')::int = 4, 'one tap: stars alone, as soon as the lesson ended (before "delivered")');
select t_ok((select comment is null and badges = '{}' from reviews where lesson_id = :'a1'), '… with no comment and no badges yet');
select t_ok((rate_lesson(:'a1', 5, array['clear', 'patient', 'clear'])->'badges') @> '["clear","patient"]'::jsonb,
  'badges later (a repeated one counts once)');
select t_ok((rate_lesson(:'a1', 5, null, 'Very clear explanation')->'badges') @> '["clear","patient"]'::jsonb, 'a comment later keeps the badges');
select t_ok((select comment = 'Very clear explanation' and stars = 5 from reviews where lesson_id = :'a1'), '… and the comment is saved');
select t_ok((rate_lesson(:'a1', 5)->>'comment') = 'Very clear explanation', 'stars again keep the comment');
select t_ok(my_lesson_review(:'a1')->>'comment' = 'Very clear explanation', 'the student can read back what they gave');
select t_err(format('select rate_lesson(%L, 5, array[''clear'',''patient'',''fun'',''on_time''])', :'a1'), 'at most 3', 'at most 3 badges');
select t_err(format('select rate_lesson(%L, 5, array[''genius''])', :'a1'), 'Invalid badge', 'only listed badges');
select t_err(format('select rate_lesson(%L, 5)', :'a2'), 'Lesson not found', 'nobody rates someone else''s lesson');
reset role;
select t_ok((select count(*) from notifications where user_id = :'t5' and title = 'New review received'
             and data->>'review_id' = (select id::text from reviews where lesson_id = :'a1')) = 1,
  'the tutor hears about the review once, not at every edit');
select t_ok((select tutor_id = :'t5'::uuid and student_lessons is not null from reviews where lesson_id = :'a1'), 'the review keeps the round H fields');
select t_err($$set role anon; select rate_lesson('00000000-0000-0000-0000-000000000000', 5)$$, 'permission denied', 'a visitor cannot rate');
reset role;
-- The old call (older builds) still works and leaves badges empty.
select t_as(:'s2'); set role authenticated;
select leave_review(:'a2', 5, 'Good') is not null;
select t_ok((select badges = '{}' and comment = 'Good' from reviews where lesson_id = :'a2'), 'leave_review (older builds) still works');
select t_ok((rate_lesson(:'a2', 5, array['clear'])->'badges') = '["clear"]'::jsonb, '… and the newer app can add badges to it');
reset role;

\echo '--- Batch 5 (9.2) badges'
select t_ok((select badges from tutor_stats where tutor_id = :'t5') @> '[{"code":"clear","n":2}]'::jsonb, 'badge counts follow the reviews at once');
select t_ok((select jsonb_array_length(badges) from tutor_extras(array[:'t5'::uuid])) = 1, 'only badges given by 2 students show (clear)');
select t_ok((select badges->0->>'code' from tutor_extras(array[:'t5'::uuid])) = 'clear', '… most given first');
update reviews set status = 'hidden' where lesson_id = :'a2';
select t_ok((select jsonb_array_length(badges) from tutor_extras(array[:'t5'::uuid])) = 0, 'a review the admin hides stops counting');
update reviews set status = 'visible' where lesson_id = :'a2';
update review_badges set active = false where code = 'clear';
select refresh_tutor_stats(:'t5');
select t_ok((select jsonb_array_length(badges) from tutor_stats where tutor_id = :'t5') = 1, 'a badge the admin switches off is not shown (patient stays counted)');
update review_badges set active = true where code = 'clear';
select refresh_tutor_stats(:'t5');
select t_ok((select count(*) from review_badges where active) = 7, 'the suggested list has 7 badges');
select t_err($$select t_as('00000000-0000-0000-0000-000000005a01'); set role authenticated; insert into review_badges (code, name_ar, name_en) values ('zz', 'x', 'x')$$,
  'row-level security', 'only the admin changes the badge list');
reset role;

\echo '--- Batch 5 (9.1) profile stats'
-- 3 delivered lessons (a2, a3 and one more), a student no-show, a tutor cancellation, a "tutor did not show up" report.
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, delivered_at)
  values (:'s2', :'t5', :'subj', now() - interval '5 days', 60, 'online', 'delivered', 10, 1, now() - interval '5 days');
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission)
  values (:'s3', :'t5', :'subj', now() - interval '6 days', 60, 'online', 'no_show', 10, 1);
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, cancelled_by)
  values (:'s1', :'t5', :'subj', now() - interval '7 days', 60, 'online', 'cancelled', 10, 1, :'t5');
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission)
  values (:'s1', :'t5', :'subj', now() - interval '8 days', 60, 'online', 'disputed', 10, 1) returning id as gone \gset
insert into reports (reporter_id, target_type, target_id, reason) values (:'s1', 'lesson', :'gone', 'Tutor did not show up');
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, cancelled_by)
  values (:'s1', :'t5', :'subj', now() - interval '9 days', 60, 'online', 'cancelled', 10, 1, :'s1');   -- the student cancelled: not counted
-- Chats: s1 answered in 10 minutes, s2 in 30, s3 in 50 (and a second turn in 5).
insert into conversations (student_id, tutor_id) values (:'s1', :'t5') returning id as c1 \gset
insert into conversations (student_id, tutor_id) values (:'s2', :'t5') returning id as c2 \gset
insert into conversations (student_id, tutor_id) values (:'s3', :'t5') returning id as c3 \gset
-- (the message trigger stamps the time, so it is set after)
insert into messages (conversation_id, sender_id, body) values (:'c1', :'s1', 'Hello') returning id as m0 \gset
update messages set created_at = now() - interval '3 days' + interval '0 minutes' where id = :m0;
insert into messages (conversation_id, sender_id, body) values (:'c1', :'s1', 'Are you free?') returning id as m1 \gset
update messages set created_at = now() - interval '3 days' + interval '2 minutes' where id = :m1;
insert into messages (conversation_id, sender_id, body) values (:'c1', :'t5', 'Yes') returning id as m2 \gset
update messages set created_at = now() - interval '3 days' + interval '10 minutes' where id = :m2;
insert into messages (conversation_id, sender_id, body) values (:'c2', :'s2', 'Hi') returning id as m3 \gset
update messages set created_at = now() - interval '2 days' + interval '0 minutes' where id = :m3;
insert into messages (conversation_id, sender_id, body) values (:'c2', :'t5', 'Hi!') returning id as m4 \gset
update messages set created_at = now() - interval '2 days' + interval '30 minutes' where id = :m4;
insert into messages (conversation_id, sender_id, body) values (:'c3', :'s3', 'Question') returning id as m5 \gset
update messages set created_at = now() - interval '1 day' + interval '0 minutes' where id = :m5;
insert into messages (conversation_id, sender_id, body) values (:'c3', :'t5', 'Answer') returning id as m6 \gset
update messages set created_at = now() - interval '1 day' + interval '50 minutes' where id = :m6;
insert into messages (conversation_id, sender_id, body) values (:'c3', :'s3', 'Thanks') returning id as m7 \gset
update messages set created_at = now() - interval '1 day' + interval '60 minutes' where id = :m7;
insert into messages (conversation_id, sender_id, body) values (:'c3', :'t5', 'Welcome') returning id as m8 \gset
update messages set created_at = now() - interval '1 day' + interval '65 minutes' where id = :m8;
select refresh_tutor_stats(:'t5');
-- kept: a1(confirmed, ended: not counted), a2, a3, +1 delivered, no-show = 4; missed: tutor cancel, tutor absent = 2 → 67 %
select t_ok((select attendance_pct = 67 and attendance_n = 6 from tutor_stats where tutor_id = :'t5'),
  'attendance: kept (delivered or student absent) of kept + tutor cancellations + "tutor did not show up"');
select t_ok((select lessons_per_student = 1.5 and students = 2 from tutor_stats where tutor_id = :'t5'), 'lessons per student: 3 delivered / 2 students');
select t_ok((select response_minutes = 20 and response_n = 4 from tutor_stats where tutor_id = :'t5'),
  'response time: the middle of 10, 30, 50 and 5 minutes, timed from the first unanswered message');
select t_ok((select stats from tutor_extras(array[:'t5'::uuid])) = '{"attendance_pct":67,"response_minutes":20}'::jsonb,
  'shown only with enough behind them (lessons per student waits for 3 students)');
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, delivered_at)
  values (:'s1', :'t5', :'subj', now() - interval '10 days', 60, 'online', 'delivered', 10, 1, now() - interval '10 days');
select refresh_all_tutor_stats() >= 1;
select t_ok((select (stats->>'lessons_per_student')::numeric = 1.3 from tutor_extras(array[:'t5'::uuid])), '… and appears with the third student');
select t_ok((select count(*) from tutor_extras(array[:'t5'::uuid, :'s1'::uuid])) = 1, 'tutor_extras only answers for approved tutors');
select t_err($$select t_as('00000000-0000-0000-0000-000000005a01'); set role authenticated; update tutor_stats set attendance_pct = 100$$,
  'permission denied', 'nobody changes their own stats');
reset role;
select t_err($$select t_as('00000000-0000-0000-0000-000000005a09'); set role authenticated; select refresh_tutor_stats('00000000-0000-0000-0000-000000005a09')$$,
  'permission denied', 'only the server refreshes stats');
reset role;

\echo '--- Batch 5 (6.3) reminders to rate and to write the summary'
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, delivered_at)
  values (:'s3', :'t5', :'subj', now() - interval '26 hours', 60, 'online', 'delivered', 10, 1, now() - interval '25 hours') returning id as r1 \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission)
  values (:'s2', :'t5', :'subj', now() - interval '100 minutes', 60, 'online', 'confirmed', 10, 1) returning id as r2 \gset
update lessons set summary = 'Done' where id = :'a1';
select send_lesson_followups() >= 2;
select t_ok(exists (select 1 from notifications where user_id = :'s3' and data->>'type' = 'rate_lesson' and data->>'lesson_id' = :'r1'
                    and body like 'Rate lesson #% with Batch Five Tutor in one tap.'),
  'the student who has not rated gets one reminder 24 hours after the lesson');
select t_ok((select data->>'body_ar' from notifications where user_id = :'s3' and data->>'lesson_id' = :'r1' and data->>'type' = 'rate_lesson')
            like 'قيّم الدرس رقم % مع Batch Five Tutor بلمسة واحدة.', 'it has Arabic');
select t_ok(not exists (select 1 from notifications where user_id = :'s2' and data->>'type' = 'rate_lesson' and data->>'lesson_id' = :'r2'),
  'no rating reminder before 24 hours');
select t_ok(exists (select 1 from notifications where user_id = :'t5' and data->>'type' = 'lesson_summary' and data->>'lesson_id' = :'r2'),
  'the tutor is asked for the summary 30 minutes after the lesson');
select t_ok(exists (select 1 from notifications where user_id = :'t5' and data->>'type' = 'lesson_summary' and data->>'lesson_id' = :'r1'),
  '… for each lesson without one');
select send_lesson_followups();
select t_ok((select count(*) from notifications where data->>'lesson_id' in (:'r1', :'r2') and data->>'type' in ('rate_lesson', 'lesson_summary')) = 3,
  'running again sends nothing twice');
select t_ok(not exists (select 1 from notifications where data->>'lesson_id' = :'a1' and data->>'type' in ('rate_lesson', 'lesson_summary')),
  'a rated lesson with a summary gets neither');
-- Installing the step again marks every lesson that has ended as done (no late reminders for old lessons).
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, delivered_at)
  values (:'s1', :'t5', :'subj', now() - interval '30 hours', 60, 'online', 'delivered', 10, 1, now() - interval '29 hours') returning id as old1 \gset
\set QUIET on
\ir ../supabase/migrations/20261216000041_batch5.sql
\pset format unaligned
\pset tuples_only on
select send_lesson_followups() >= 0;
select t_ok(not exists (select 1 from notifications where data->>'lesson_id' = :'old1' and data->>'type' in ('rate_lesson', 'lesson_summary')),
  'lessons that ended before the step was installed get no late reminder');
select t_err($$set role authenticated; select send_lesson_followups()$$, 'permission denied', 'only the server sends them');
reset role;
