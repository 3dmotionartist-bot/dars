-- 20 Dec 2026 batch, part A (items 1, 3 and 4).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set par   '00000000-0000-0000-0000-00000021e1e1'
\set kid   '00000000-0000-0000-0000-00000021e2e2'

-- other test files re-run older migrations; put the live search (build 83) and this round's functions back first.
\ir ../supabase/migrations/20261218000045_build83.sql
\ir ../supabase/migrations/20261220000052_batch20dec_a.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'stu', :'tut', :'admin');
update tutor_profiles set verification = 'approved' where user_id = :'tut';

\echo '--- 20 Dec (1) price filter: with no level chosen, the student''s own level price is used'
delete from tutor_level_prices where tutor_id = :'tut';
insert into tutor_level_prices (tutor_id, level_id, price) values (:'tut', 'kids', 10), (:'tut', 'university', 90);
update profiles set level_id = 'kids' where id = :'stu';
select t_as(:'stu'); set role authenticated;
select t_ok(exists (select 1 from search_tutors(p_price_max => 15) where id = :'tut'),
  'a kids-level student: the tutor (10 an hour for kids) is found with "up to 15", no level filter on');
select t_ok((select level_price = 10 from search_tutors() where id = :'tut'), '… and the card shows the kids price');
reset role;
update profiles set level_id = 'university' where id = :'stu';
select t_as(:'stu'); set role authenticated;
select t_ok(not exists (select 1 from search_tutors(p_price_max => 15) where id = :'tut'),
  'a university student: the same tutor (90 an hour) is not found with "up to 15"');
select t_ok(exists (select 1 from search_tutors() where id = :'tut'), '… and with no filter at all the tutor is listed (0 results came from preset filters)');
reset role;
delete from tutor_level_prices where tutor_id = :'tut';
update profiles set level_id = 'high' where id = :'stu';

\echo '--- 20 Dec (3) one weekly report per parent: push + e-mail from the same report'
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'par', 'par21@test.dars', null, '{"full_name":"Parent W","role":"parent"}'),
  (:'kid', 'kid21@test.dars', null, '{"full_name":"Kid W","role":"student"}')
on conflict (id) do nothing;
update profiles set status = 'active' where id in (:'par', :'kid');
delete from email_outbox where user_id = :'par'; delete from weekly_reports where parent_id = :'par';
delete from notifications where user_id = :'par'; delete from notification_prefs where user_id = :'par';
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'kid', :'par', 'TESTW21', 'approved', now())
on conflict (student_id) do update set parent_id = excluded.parent_id, status = 'approved';
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id, summary)
values (:'kid', :'tut', now() - interval '2 days', 60, 'delivered', 10, 'math', 'Fractions');
select t_ok(queue_weekly_parent_summaries() = 0, 'the old e-mail job''s function sends nothing any more');
update app_settings set value = 'true' where key = 'email_enabled';
select t_ok(queue_weekly_parent_summaries() = 0 and not exists (select 1 from email_outbox where user_id = :'par' and kind = 'weekly'),
  '… even with e-mail on');
select t_ok(build_weekly_parent_reports(now()) >= 1, 'Friday''s job runs with e-mail on');
select t_ok((select count(*) = 1 from weekly_reports where parent_id = :'par'), 'one report is saved');
select t_ok((select count(*) = 1 from notifications where user_id = :'par' and data->>'type' = 'weekly_report'), '… one in-app notice + push');
select t_ok((select count(*) = 1 from email_outbox where user_id = :'par' and kind = 'weekly'), '… and one e-mail');
select t_ok((select body like '%Kid W%' and body like '%Fractions%' and body like '%تقرير الأسبوع%' from email_outbox where user_id = :'par' and kind = 'weekly'),
  'the e-mail is the same report (child, lesson, tutor''s summary), Arabic and English');
select t_ok(build_weekly_parent_reports(now()) = 0, 'a second run the same day makes nothing');
select t_ok((select count(*) = 1 from email_outbox where user_id = :'par' and kind = 'weekly')
            and (select count(*) = 1 from notifications where user_id = :'par' and data->>'type' = 'weekly_report'),
  'run again the same Friday: no second push and no second e-mail');
-- push switched off, e-mail on: the e-mail still comes, once
insert into notification_prefs (user_id, weekly_report) values (:'par', false)
on conflict (user_id) do update set weekly_report = false;
select t_ok(build_weekly_parent_reports(now() + interval '1 day') >= 1, 'the job runs');
select t_ok((select count(*) = 2 from email_outbox where user_id = :'par' and kind = 'weekly')
            and (select count(*) = 1 from notifications where user_id = :'par' and data->>'type' = 'weekly_report'),
  '"Weekly report" off, "Weekly e-mail" on: only the e-mail');
update notification_prefs set weekly_report = true, email_weekly = false where user_id = :'par';
select t_ok(build_weekly_parent_reports(now() + interval '2 days') >= 1, 'the job runs');
select t_ok((select count(*) = 2 from email_outbox where user_id = :'par' and kind = 'weekly')
            and (select count(*) = 2 from notifications where user_id = :'par' and data->>'type' = 'weekly_report'),
  '"Weekly e-mail" off: only the push');
update app_settings set value = 'false' where key = 'email_enabled';
update notification_prefs set email_weekly = true where user_id = :'par';
select t_ok(build_weekly_parent_reports(now() + interval '3 days') >= 1, 'the job runs');
select t_ok((select count(*) = 2 from email_outbox where user_id = :'par' and kind = 'weekly'),
  'e-mail off (today): push only, no e-mail queued');
delete from email_outbox where user_id = :'par';

\echo '--- 20 Dec (4) Admin "Today"'
insert into app_errors (user_id, build, platform, message, context) values
  (:'stu', 91, 'android', 'Bad state: test crash', 'flutter'),
  (:'stu', 91, 'android', 'call failed: ice failed · relay: no', 'call');
insert into notifications (user_id, title, body, data) values (:'tut', 'Missed call', 'Student B', '{"type":"missed_call","room":"x1"}');
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id, cancel_reason, cancelled_by)
values (:'stu', :'tut', now() + interval '3 days', 60, 'cancelled', 10, 'math', 'I travel', :'tut') returning id as dl \gset
insert into notifications (user_id, title, body, data) values (:'stu', 'Booking declined', 'x', jsonb_build_object('lesson_id', :'dl'));
insert into live_requests (student_id, subject_id, body, status, expires_at) values (:'stu', 'math', 'help with x', 'open', now() + interval '10 minutes');
select t_as(:'stu'); set role authenticated;
select t_err('select admin_today()', 'Admins only', 'a student cannot open the Today numbers');
reset role; select t_as(:'admin'); set role authenticated;
select admin_today() as td \gset
reset role;
select t_ok((:'td'::jsonb->'counts'->>'crashes')::int >= 1 and (:'td'::jsonb->'counts'->>'calls_failed')::int >= 1
            and (:'td'::jsonb->'counts'->>'calls_missed')::int >= 1, 'crash reports, failed calls and missed calls are counted apart');
select t_ok((:'td'::jsonb->'counts'->>'bookings_refused')::int >= 1 and (:'td'::jsonb->'counts'->>'live_waiting')::int >= 1,
  'refused bookings and live help waiting are counted');
select t_ok(exists (select 1 from jsonb_array_elements(:'td'::jsonb->'bookings') b where b->>'id' = :'dl' and b->>'kind' = 'refused' and b->>'reason' = 'I travel'),
  'the short list shows the refused booking with the tutor''s reason');
select t_ok(not exists (select 1 from jsonb_array_elements(:'td'::jsonb->'crashes') c where c->>'message' like 'call failed%'),
  'a failed call is not listed again as a crash');
select t_ok(jsonb_array_length(:'td'::jsonb->'crashes') <= 5 and :'td'::jsonb ? 'payments' and :'td'::jsonb ? 'flags'
            and :'td'::jsonb ? 'reports' and :'td'::jsonb ? 'invites' and :'td'::jsonb ? 'live',
  'every short list is there, at most 5 rows');
select t_ok((select provolatile = 's' from pg_proc where proname = 'admin_today'), 'the Today page only reads (stable function)');
delete from live_requests where student_id = :'stu' and body = 'help with x';
\echo 'batch 20 Dec part A checks passed'
