-- Batch 10 (15 Dec 2026): duty hours for live help, the participation meter (tutor only), the AI report switches.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set kid   '00000000-0000-0000-0000-000000000a01'
\set par   '00000000-0000-0000-0000-000000000a02'
select extract(year from now())::int as yr \gset

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'kid', null, '+963900000101', '{"full_name":"Batch Ten Student","role":"student"}'),
  (:'par', null, '+963900000102', '{"full_name":"Batch Ten Parent","role":"parent"}');
update profiles set birth_year = :yr - 15 where id = :'kid';
update profiles set birth_year = :yr - 40 where id = :'par';
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'kid', :'par', 'BATCH10P', 'approved', now());
select subject_id as subj from tutor_subjects where tutor_id = :'tut' order by subject_id limit 1 \gset
-- the tutor is switched off and not in do-not-disturb; Damascus time
update tutor_profiles set available_now = false, dnd_until = null, tz_offset_min = 180 where user_id = :'tut';
-- the tutor's local weekday / time right now, and an hour around it
select extract(dow from (now() at time zone 'UTC') + interval '180 minutes')::int as dow,
       to_char((now() at time zone 'UTC') + interval '180 minutes' - interval '1 hour', 'HH24:MI') as s1,
       to_char((now() at time zone 'UTC') + interval '180 minutes' + interval '1 hour', 'HH24:MI') as e1 \gset

\echo '--- Batch 10 (14.7) duty hours'
select t_as(:'tut'); set role authenticated;
select set_duty_hours(180, '[]'::jsonb);
reset role;
select t_ok(not tutor_on_duty(:'tut'), 'with no duty hours the tutor is not on duty');
select t_as(:'kid'); set role authenticated;
select create_live_request(:'subj', null, 'help with this exercise') as q1 \gset
reset role;
select t_ok(not exists (select 1 from notifications where user_id = :'tut' and data->>'live_request_id' = :'q1'),
  'a switched-off tutor with no duty hours gets no live-help request (as before)');

-- a duty period around the current time, every day of the week (so midnight cases don't matter here)
select t_as(:'tut'); set role authenticated;
select set_duty_hours(180, (select jsonb_agg(jsonb_build_object('weekday', d, 'start', '00:00', 'end', '24:00')) from generate_series(0, 6) d));
reset role;
select t_ok((select count(*) = 7 from tutor_duty_slots where tutor_id = :'tut'), 'the tutor saves duty hours (24:00 is the end of the day)');
select t_ok(tutor_on_duty(:'tut'), 'inside a duty period the tutor is on duty');
select t_as(:'kid'); set role authenticated;
select create_live_request(:'subj', null, 'help again') as q2 \gset
select t_ok((live_help_now(:'subj')->>'ready')::int >= 1, 'the student''s screen counts the tutor on duty as ready now');
reset role;
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'live_request_id' = :'q2'),
  'a tutor on duty gets the live-help request without switching "available" on');

-- do-not-disturb pauses duty hours
update tutor_profiles set dnd_until = now() + interval '1 hour' where user_id = :'tut';
select t_as(:'kid'); set role authenticated;
select create_live_request(:'subj', null, 'help three') as q3 \gset
reset role;
select t_ok(not exists (select 1 from notifications where user_id = :'tut' and data->>'live_request_id' = :'q3'),
  'during do-not-disturb a tutor on duty gets no request');
update tutor_profiles set dnd_until = null where user_id = :'tut';

-- only the right day and hours count
select t_as(:'tut'); set role authenticated;
select set_duty_hours(180, jsonb_build_array(jsonb_build_object('weekday', (:dow + 1) % 7, 'start', '10:00', 'end', '12:00')));
reset role;
select t_ok(not tutor_on_duty(:'tut'), 'a period on another day does not count today');
select t_ok(tutor_on_duty(:'tut', ((((now() at time zone 'UTC') + interval '180 minutes')::date + 1) + time '11:30' - interval '180 minutes') at time zone 'UTC'),
  'it counts on its own day, in the tutor''s time (10:00–12:00, checked at 11:30)');
select t_ok(not tutor_on_duty(:'tut', ((((now() at time zone 'UTC') + interval '180 minutes')::date + 1) + time '12:30' - interval '180 minutes') at time zone 'UTC'),
  '… and not after its end (12:30)');
select t_as(:'kid'); set role authenticated;
select t_ok((live_help_now(:'subj')->>'next_duty')::timestamptz > now()
            and (live_help_now(:'subj')->>'next_duty')::timestamptz < now() + interval '2 days',
  'the student''s screen shows when the next duty period starts');
reset role;

-- refusals
select t_as(:'tut'); set role authenticated;
select t_err($$select set_duty_hours(180, '[{"weekday":2,"start":"18:00","end":"16:00"}]')$$, 'end after it starts', 'a period that ends before it starts is refused');
select t_err($$select set_duty_hours(180, '[{"weekday":9,"start":"10:00","end":"12:00"}]')$$, 'Invalid day', 'a wrong day is refused');
select t_err($$select set_duty_hours(180, (select jsonb_agg(jsonb_build_object('weekday', 1, 'start', '10:00', 'end', '11:00')) from generate_series(1, 29)))$$,
  'Too many duty periods', 'more than 28 periods are refused');
reset role;
select t_ok((select count(*) = 1 from tutor_duty_slots where tutor_id = :'tut'), 'a refused save keeps the old duty hours');
select t_as(:'kid'); set role authenticated;
select t_err($$select set_duty_hours(180, '[]')$$, 'Tutors only', 'a student cannot set duty hours');
select t_ok(not exists (select 1 from tutor_duty_slots), 'a student sees nobody''s duty hours');
select t_err($$insert into tutor_duty_slots (tutor_id, weekday, start_time, end_time) values ('00000000-0000-0000-0000-0000000000c1', 1, '10:00', '11:00')$$,
  'permission denied', 'nobody writes duty hours directly');
reset role;
-- back to no duty hours for the tests that follow
select t_as(:'tut'); set role authenticated;
select set_duty_hours(180, '[]'::jsonb);
reset role;

\echo '--- Batch 10 (14.6) participation meter, tutor only'
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', now() - interval '50 minutes', 60, 'online', 'confirmed', 20, 3, now() - interval '2 days') returning id as l1 \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', now() - interval '3 days', 60, 'online', 'cancelled', 20, 3, now() - interval '4 days') returning id as lc \gset
select t_as(:'tut'); set role authenticated;
select save_lesson_participation(:'l1', 'sess-one', '{"tutor_talk_sec":600,"student_talk_sec":300,"room_sec":1200,"tutor_board":12,"student_board":5,"tutor_chars":40,"student_chars":90}');
-- an older save of the same session arrives late: nothing goes down
select save_lesson_participation(:'l1', 'sess-one', '{"tutor_talk_sec":100,"student_talk_sec":50,"room_sec":200,"tutor_board":1,"student_board":1,"tutor_chars":1,"student_chars":1}');
-- the tutor came back to the room: a second session adds up
select save_lesson_participation(:'l1', 'sess-two', '{"tutor_talk_sec":60,"student_talk_sec":120,"room_sec":300,"student_board":2}');
select t_ok((lesson_participation_totals(:'l1')->>'tutor_talk_sec')::int = 660 and (lesson_participation_totals(:'l1')->>'student_talk_sec')::int = 420
            and (lesson_participation_totals(:'l1')->>'student_board')::int = 7 and (lesson_participation_totals(:'l1')->>'sessions')::int = 2,
  'the lesson''s totals add the sessions, and a late older save lowers nothing');
select save_lesson_participation(:'l1', 'sess-big', '{"tutor_talk_sec":999999,"student_talk_sec":-5}');
reset role;
select t_ok((select tutor_talk_sec = 21600 and student_talk_sec = 0 from lesson_participation where lesson_id = :'l1' and session_id = 'sess-big'),
  'silly numbers are kept inside 0 and six hours');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select save_lesson_participation(%L, 'x', '{}')$$, :'l1'), 'Invalid session', 'a missing session id is refused');
select t_err(format($$select save_lesson_participation(%L, 'sess-c', '{}')$$, :'lc'), 'Lesson not found', 'a cancelled lesson saves nothing');
select t_ok((lesson_report_info(:'l1')->'participation'->>'student_chars')::int = 90, 'the report screen gets the totals');
select t_err($$select * from lesson_participation$$, 'permission denied', 'the table itself cannot be read');
reset role;
select t_as(:'kid'); set role authenticated;
select t_err(format($$select lesson_participation_totals(%L)$$, :'l1'), 'Lesson not found', 'the student cannot see the meter');
select t_err(format($$select save_lesson_participation(%L, 'sess-k', '{}')$$, :'l1'), 'Lesson not found', '… nor save it');
select t_err(format($$select lesson_report_info(%L)$$, :'l1'), 'Lesson not found', '… nor open the tutor''s report screen');
reset role;
select t_as(:'par'); set role authenticated;
select t_err(format($$select lesson_participation_totals(%L)$$, :'l1'), 'Lesson not found', 'the parent cannot see the meter');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok((lesson_participation_totals(:'l1')->>'sessions')::int = 3, 'a Dars admin can see it');
reset role;

\echo '--- Batch 10 (14.5) AI report: off until the Dars team switches it on'
select t_ok((select value = 'false'::jsonb from app_settings where key = 'ai_report_enabled'), 'the AI report is off after the migration');
update lessons set ai_draft = 'draft text from the provider', ai_draft_at = now() where id = :'l1';
select t_as(:'tut'); set role authenticated;
select set_ai_report_ok(true);
select t_ok((lesson_report_info(:'l1')->>'ai_enabled')::boolean = false and lesson_report_info(:'l1')->>'ai_draft' is null,
  'while it is off the report screen shows no AI draft');
reset role;
update app_settings set value = 'true'::jsonb where key = 'ai_report_enabled';
select t_as(:'tut'); set role authenticated;
select t_ok((lesson_report_info(:'l1')->>'ai_both_ok')::boolean = false and lesson_report_info(:'l1')->>'ai_draft' is null,
  'switched on, but the student has not said yes: still no draft');
reset role;
select t_as(:'kid'); set role authenticated;
select set_ai_report_ok(true);
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok(lesson_report_info(:'l1')->>'ai_draft' = 'draft text from the provider', 'both said yes and it is on: the tutor sees the draft to edit');
select t_ok((select summary is null from lessons where id = :'l1'), 'the draft is never sent by itself: the summary stays empty');
reset role;
update app_settings set value = 'false'::jsonb where key = 'ai_report_enabled';

\echo '--- Batch 10 Arabic for the new refusals'
select t_ok((select count(*) = 3 from server_texts where id between 1501 and 1503), 'every new refusal has Arabic');
