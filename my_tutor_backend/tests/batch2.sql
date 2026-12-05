-- Batch 2: tutors teach lessons from the computer (11.0).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

\echo '--- Batch 2 (11.0) tutors teach from the computer'
reset role;
update app_settings set value = 'true' where key = 'tutor_lessons_computer_only';
update app_settings set value = '[]' where key = 'tutor_phone_lesson_exceptions';
select t_as(:'tut'); set role authenticated;
select t_ok((my_teaching_rule() ->> 'computer_only')::boolean, 'switch on: the tutor must teach from the computer');
reset role;
select t_as(:'stu'); set role authenticated;
select t_ok(not (my_teaching_rule() ->> 'computer_only')::boolean, 'students are never limited');
reset role;
update app_settings set value = jsonb_build_array(:'tut'::text) where key = 'tutor_phone_lesson_exceptions';
select t_as(:'tut'); set role authenticated;
select t_ok(not (my_teaching_rule() ->> 'computer_only')::boolean, 'a tutor on the exception list may teach from the phone');
reset role;
update app_settings set value = '[]' where key = 'tutor_phone_lesson_exceptions';
update app_settings set value = 'false' where key = 'tutor_lessons_computer_only';
select t_as(:'tut'); set role authenticated;
select t_ok(not (my_teaching_rule() ->> 'computer_only')::boolean, 'switch off: no limit');
reset role;
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_err('select my_teaching_rule()', 'permission denied', 'a visitor cannot ask');
reset role;
update app_settings set value = 'true' where key = 'tutor_lessons_computer_only';

select t_as(:'stu'); set role authenticated;
select t_err('select admin_set_setting(''tutor_lessons_computer_only'', ''false'')', 'Admins only', 'a student cannot turn the rule off');
select t_err('select admin_set_setting(''tutor_phone_lesson_exceptions'', ''["x"]'')', 'Admins only', 'nor add an exception');
reset role;

-- which device joined
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() - interval '5 minutes', 60, 'online', 'confirmed', 10, 1.5) returning id as dl \gset
select t_as(:'tut'); set role authenticated;
select log_lesson_attendance(:'dl', 'join', 'windows');
reset role;
select t_as(:'stu'); set role authenticated;
select log_lesson_attendance(:'dl', 'join');
reset role;
select t_ok((select device from lesson_attendance where lesson_id = :'dl' and user_id = :'tut') = 'windows'
        and (select device from lesson_attendance where lesson_id = :'dl' and user_id = :'stu') is null,
  'the join records the device (old apps: none)');
select t_as(:'admin'); set role authenticated;
select t_ok((select attendance -> 0 ->> 'device' from admin_lessons where id = :'dl') is not null
        or (select attendance -> 1 ->> 'device' from admin_lessons where id = :'dl') is not null,
  'the admin lessons list shows the device');
reset role;
select t_as(:'admin'); set role authenticated;
select t_err(format('select log_lesson_attendance(%L, ''join'', ''android'')', :'dl'), 'Lesson not found', 'someone outside the lesson cannot write its log');
reset role;
update lessons set status = 'cancelled' where id = :'dl';
