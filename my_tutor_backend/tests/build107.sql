-- Build 107 fixes (25 Dec 2026): Mark delivered rules (17) and admin two-step sign-in (14).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set k1    '00000000-0000-0000-0000-000000107a01'
\set k2    '00000000-0000-0000-0000-000000107a02'

-- other test files re-run older migrations; put this round's functions back first.
\ir ../supabase/migrations/20261225000062_build107_fixes.sql

reset role;
select set_config('request.jwt.claims', '', false);
update app_settings set value = '75' where key = 'deliver_after_pct';
update app_settings set value = 'true' where key = 'deliver_needs_join';
update profiles set status = 'active' where id in (:'tut', :'admin');
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'k1', 'k1@test.dars', null, '{"full_name":"Hala Deliver","role":"student"}'),
  (:'k2', 'k2@test.dars', null, '{"full_name":"Fadi Deliver","role":"student"}')
on conflict (id) do nothing;
update profiles set status = 'active' where id in (:'k1', :'k2');
select subject_id as subj from tutor_subjects where tutor_id = :'tut' order by subject_id limit 1 \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'k1', :'tut', :'subj', now() - interval '7 minutes', 60, 'online', 'confirmed', 20, 3, now() - interval '2 days')
  returning id as l1 \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'k2', :'tut', :'subj', now() - interval '20 hours', 60, 'in_person', 'confirmed', 20, 3, now() - interval '2 days')
  returning id as l2 \gset

\echo '--- 17. Mark delivered: not before most of the lesson time, and only when the student joined'
select t_as(:'tut'); set role authenticated;
select t_err(format($$select mark_lesson_delivered(%L)$$, :'l1'), 'You can mark this lesson delivered 45 minutes after it starts',
  '7 minutes into a 60-minute lesson: refused, the tutor is told from when');
reset role;
update lessons set starts_at = now() - interval '50 minutes' where id = :'l1';
select t_as(:'tut'); set role authenticated;
select t_err(format($$select mark_lesson_delivered(%L)$$, :'l1'), 'The student did not join this lesson',
  '50 minutes in but nobody came into the room: refused, with the no-show hint');
reset role;
insert into lesson_attendance (lesson_id, user_id, event) values (:'l1', :'tut', 'join');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select mark_lesson_delivered(%L)$$, :'l1'), 'The student did not join this lesson',
  'the tutor alone in the room does not count');
reset role;
insert into lesson_attendance (lesson_id, user_id, event) values (:'l1', :'k1', 'join');
select t_as(:'tut'); set role authenticated;
select mark_lesson_delivered(:'l1') \g /dev/null
reset role;
select t_ok((select status from lessons where id = :'l1') = 'delivered', 'the student joined and most of the time passed: delivered');
select t_as(:'tut'); set role authenticated;
select mark_lesson_delivered(:'l2') \g /dev/null
reset role;
select t_ok((select status from lessons where id = :'l2') = 'delivered', 'an in-person lesson needs only the time rule (no room to join)');
select t_ok(server_text_ar('You can mark this lesson delivered 45 minutes after it starts') like '%45%', 'the time refusal has Arabic with the minutes');
select t_ok(server_text_ar('The student did not join this lesson, so it cannot be marked delivered. If they did not come, report a no-show') is not null, 'the join refusal has Arabic');

\echo '--- 17. Group lessons: same time rule; only the students who joined are delivered'
insert into group_lessons (tutor_id, subject_id, starts_at, duration_min, capacity, min_students, price, status, cutoff_at)
  values (:'tut', :'subj', now() - interval '10 minutes', 60, 4, 2, 10, 'confirmed', now() - interval '1 day')
  returning id as g \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at, group_id)
  values (:'k1', :'tut', :'subj', now() - interval '10 minutes', 60, 'online', 'confirmed', 10, 2, now() - interval '2 days', :'g'),
         (:'k2', :'tut', :'subj', now() - interval '10 minutes', 60, 'online', 'confirmed', 10, 2, now() - interval '2 days', :'g');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select mark_group_delivered(%L)$$, :'g'), 'You can mark this lesson delivered 45 minutes after it starts',
  'a group lesson 10 minutes in: refused');
reset role;
insert into group_lessons (tutor_id, subject_id, starts_at, duration_min, capacity, min_students, price, status, cutoff_at)
  values (:'tut', :'subj', now() - interval '3 hours', 60, 4, 2, 10, 'confirmed', now() - interval '1 day')
  returning id as g \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at, group_id)
  values (:'k1', :'tut', :'subj', now() - interval '3 hours', 60, 'online', 'confirmed', 10, 2, now() - interval '2 days', :'g'),
         (:'k2', :'tut', :'subj', now() - interval '3 hours', 60, 'online', 'confirmed', 10, 2, now() - interval '2 days', :'g');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select mark_group_delivered(%L)$$, :'g'), 'No student joined this group lesson',
  'nobody joined the group: refused');
reset role;
insert into lesson_attendance (lesson_id, user_id, event)
  select id, student_id, 'join' from lessons where group_id = :'g' and student_id = :'k1';
select t_as(:'tut'); set role authenticated;
select t_ok(mark_group_delivered(:'g') = 1, 'one of two students joined: one seat delivered');
reset role;
select t_ok((select status from lessons where group_id = :'g' and student_id = :'k1') = 'delivered'
        and (select status from lessons where group_id = :'g' and student_id = :'k2') = 'confirmed',
  'the student who joined is delivered; the other stays open for a no-show report');
select t_ok((select status from group_lessons where id = :'g') = 'confirmed', 'the group is not finished while a seat is open');

\echo '--- 14. Admin two-step sign-in'
select set_config('request.jwt.claims', json_build_object('sub', :'admin', 'role', 'authenticated', 'aal', 'aal1')::text, false);
set role authenticated;
select t_ok(not is_admin(), 'an admin signed in with the password only (aal1) is not an admin yet');
select t_ok(admin_mfa_state() = '{"admin": true, "required": true, "aal": "aal1"}'::jsonb, 'the dashboard is told the second step is still needed');
select t_err($$select admin_set_setting('support_whatsapp', '"+963900000000"')$$, 'Admins only', 'admin actions are refused without the second step');
select t_ok((select count(*) from audit_log) = 0, 'admin-only tables read empty without the second step');
reset role;
select set_config('request.jwt.claims', json_build_object('sub', :'admin', 'role', 'authenticated', 'aal', 'aal2')::text, false);
set role authenticated;
select t_ok(is_admin(), 'after the second step (aal2) the admin is an admin');
select t_ok(admin_mfa_state()->>'aal' = 'aal2', 'the dashboard sees the second step done');
reset role;
select set_config('request.jwt.claims', json_build_object('sub', :'stu', 'role', 'authenticated', 'aal', 'aal2')::text, false);
set role authenticated;
select t_ok(not is_admin() and admin_mfa_state()->>'admin' = 'false', 'a student is never an admin, whatever the step');
reset role;
update app_settings set value = 'false' where key = 'admin_mfa_required';
select set_config('request.jwt.claims', json_build_object('sub', :'admin', 'role', 'authenticated', 'aal', 'aal1')::text, false);
set role authenticated;
select t_ok(is_admin(), 'emergency switch off (SQL editor only): the password alone works again');
reset role;
update app_settings set value = 'true' where key = 'admin_mfa_required';
select set_config('request.jwt.claims', json_build_object('sub', :'admin', 'role', 'authenticated')::text, false);
set role authenticated;
select t_ok(not is_admin(), 'a token without "aal" counts as no second step');
reset role;
select set_config('request.jwt.claims', '', false);
-- put the relaxed delivered rules back for the files that run after this one
update app_settings set value = '0' where key = 'deliver_after_pct';
update app_settings set value = 'false' where key = 'deliver_needs_join';
