-- AI lesson report draft with Gemini (16 Dec 2026): the database side of the ai-lesson-draft edge function.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set kid   '00000000-0000-0000-0000-000000000ad1'

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'kid', null, '+963900000201', '{"full_name":"Rana Draft","role":"student"}');
select subject_id as subj from tutor_subjects where tutor_id = :'tut' order by subject_id limit 1 \gset
select id as lvl from study_levels order by sort limit 1 \gset
insert into lessons (student_id, tutor_id, subject_id, level_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', :'subj', :'lvl', now() - interval '70 minutes', 60, 'online', 'delivered', 20, 3, now() - interval '2 days')
  returning id as la \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', :'subj', now() + interval '2 days', 60, 'online', 'confirmed', 20, 3, now()) returning id as lf \gset
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', :'subj', now() - interval '3 hours', 60, 'online', 'delivered', 20, 3, now() - interval '2 days') returning id as lb \gset
insert into lesson_notes (lesson_id, body, updated_by) values (:'la', 'Rana solved 4 fraction sums.', :'kid')
  on conflict (lesson_id) do update set body = excluded.body;
insert into lesson_plans (lesson_id, tutor_id, steps) values
  (:'la', :'tut', '[{"id":"s1","title":"Review fractions","min":10,"done":true},{"id":"s2","title":"Word problems","min":20,"done":false}]')
  on conflict (lesson_id) do update set steps = excluded.steps;
insert into lesson_participation (lesson_id, session_id, tutor_talk_sec, student_talk_sec, room_sec, student_board)
  values (:'la', 'sess-ai', 600, 400, 1200, 3) on conflict do nothing;
update profiles set ai_report_ok = false where id in (:'kid', :'tut');
update app_settings set value = 'false'::jsonb where key = 'ai_report_enabled';

\echo '--- AI draft (Gemini): settings'
select t_ok((select value = '200'::jsonb from app_settings where key = 'ai_report_daily_cap'), 'the daily cap is 200 drafts after the migration');
select t_ok((select value #>> '{}' = 'gemini-3.5-flash-lite' from app_settings where key = 'ai_report_model'), 'the model setting is a current Flash-Lite');

\echo '--- AI draft: only the edge function (service role) may start or finish a draft'
select t_as(:'tut'); set role authenticated;
select t_err(format($$select ai_draft_start(%L, %L)$$, :'tut', :'la'), 'permission denied', 'a tutor cannot call ai_draft_start from the app');
select t_err(format($$select ai_draft_finish(gen_random_uuid(), 'x', null)$$), 'permission denied', '… nor ai_draft_finish');
select t_err($$select * from ai_draft_log$$, 'permission denied', 'the log cannot be read from the app');
reset role;

select t_service(); set role service_role;
select t_ok(ai_draft_start(:'tut', :'la')->>'error' = 'off', 'switched off: refused, nothing counted');
reset role;
update app_settings set value = 'true'::jsonb where key = 'ai_report_enabled';
select t_service(); set role service_role;
select t_ok(ai_draft_start(:'tut', :'la')->>'error' = 'consent', 'on, but nobody agreed: refused');
reset role;
update profiles set ai_report_ok = true where id = :'tut';
select t_service(); set role service_role;
select t_ok(ai_draft_start(:'tut', :'la')->>'error' = 'consent', 'only the tutor agreed: still refused');
reset role;
update profiles set ai_report_ok = true where id = :'kid';
select t_ok((select count(*) = 0 from ai_draft_log where lesson_id = :'la'), 'refusals are not counted as tries');

select t_service(); set role service_role;
select t_ok(ai_draft_start(:'stu', :'la')->>'error' = 'not_found', 'another person''s lesson: refused');
select t_ok(ai_draft_start(:'tut', :'lf')->>'error' = 'not_yet', 'a lesson that has not started: refused');
select ai_draft_start(:'tut', :'la') as s1 \gset
reset role;
select t_ok((:'s1'::jsonb ? 'log_id') and (:'s1'::jsonb)->>'model' = 'gemini-3.5-flash-lite', 'both agreed: the try starts, with the model from the settings');
select t_ok((:'s1'::jsonb)->>'notes' = 'Rana solved 4 fraction sums.' and jsonb_array_length((:'s1'::jsonb)->'plan') = 2
            and ((:'s1'::jsonb)->'participation'->>'student_talk_sec')::int = 400 and ((:'s1'::jsonb)->>'minutes')::int = 60,
  'the function gets the notes, the plan, the participation and the length');
select t_ok((:'s1'::jsonb)->'names'->>'student' = 'Rana Draft' and (:'s1'::jsonb)->>'subject_en' is not null,
  'and the names (only to take them out of the text before sending)');
select t_ok(((:'s1'::jsonb)->>'tries_left')::int = 2, 'one try used, two left for this lesson');
select t_ok((select tutor_id = :'tut' and ok is null from ai_draft_log where id = ((:'s1'::jsonb)->>'log_id')::uuid), 'the try is logged (no text kept)');

select t_service(); set role service_role;
select ai_draft_finish(((:'s1'::jsonb)->>'log_id')::uuid, '  We practised fractions. [fill in here]  ', null);
select ai_draft_finish(((:'s1'::jsonb)->>'log_id')::uuid, 'a second answer for the same try', null);
reset role;
select t_ok((select ai_draft = 'We practised fractions. [fill in here]' and ai_draft_at is not null and summary is null from lessons where id = :'la'),
  'the draft lands on the lesson; the summary (what the student gets) stays empty');
select t_ok((select ok from ai_draft_log where id = ((:'s1'::jsonb)->>'log_id')::uuid), 'the try is marked done, and a second answer changes nothing');

select t_as(:'tut'); set role authenticated;
select t_ok(lesson_report_info(:'la')->>'ai_draft' = 'We practised fractions. [fill in here]' and (lesson_report_info(:'la')->>'ai_tries_left')::int = 2,
  'the tutor''s report screen shows the draft and the tries left');
reset role;

select t_service(); set role service_role;
select ai_draft_start(:'tut', :'la') as s2 \gset
select ai_draft_finish(((:'s2'::jsonb)->>'log_id')::uuid, null, 'busy');
reset role;
select t_ok((select ok = false and error = 'busy' from ai_draft_log where id = ((:'s2'::jsonb)->>'log_id')::uuid)
            and (select ai_draft = 'We practised fractions. [fill in here]' from lessons where id = :'la'),
  'a failed try is logged and keeps the earlier draft');
select t_service(); set role service_role;
select ai_draft_start(:'tut', :'la') as s3 \gset
select t_ok(ai_draft_start(:'tut', :'la')->>'error' = 'lesson_limit', 'three tries per lesson in 24 hours, then refused');
reset role;

-- the daily cap for the whole of Dars
update app_settings set value = to_jsonb((select count(*) from ai_draft_log where created_at > now() - interval '24 hours')) where key = 'ai_report_daily_cap';
select t_service(); set role service_role;
select t_ok(ai_draft_start(:'tut', :'lb')->>'error' = 'daily_limit', 'the daily cap reached: refused for every lesson');
reset role;
update app_settings set value = '200'::jsonb where key = 'ai_report_daily_cap';
select t_service(); set role service_role;
select t_ok(ai_draft_start(:'tut', :'lb') ? 'log_id', 'cap raised in the dashboard: works again');
reset role;

\echo '--- AI draft: switched off again'
update app_settings set value = 'false'::jsonb where key = 'ai_report_enabled';
select t_as(:'tut'); set role authenticated;
select t_ok(lesson_report_info(:'la')->>'ai_draft' is null and lesson_report_info(:'la')->>'ai_tries_left' is null,
  'off: the report screen shows no draft and no tries');
reset role;
update profiles set ai_report_ok = false where id in (:'kid', :'tut');
