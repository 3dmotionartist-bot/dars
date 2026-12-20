-- Batch 4 (16 Dec 2026): reminder settings and the start ring, nudge, booking details, emails (no payment emails).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set stu2  '00000000-0000-0000-0000-0000000000b2'
\set kid   '00000000-0000-0000-0000-000000004a01'
\set par   '00000000-0000-0000-0000-000000004a02'

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'kid', null, '+963900000401', '{"full_name":"Batch Four Student","role":"student"}'),
  (:'par', null, '+963900000402', '{"full_name":"Batch Four Parent","role":"parent"}');
update profiles set birth_year = extract(year from now())::int - 14 where id = :'kid';
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'kid', :'par', 'BATCH4PA', 'approved', now());
select subject_id as subj from tutor_subjects where tutor_id = :'tut' order by subject_id limit 1 \gset
update tutor_profiles set tz_offset_min = 180 where user_id = :'tut';

\echo '--- Batch 4 (6.2) reminder settings'
select t_as(:'kid'); set role authenticated;
select t_ok((select my_reminder_settings()->'minutes' = '[1440,60,10]'::jsonb
                    and (my_reminder_settings()->>'start_ring')::boolean
                    and my_reminder_settings()->>'alarm_sound' = 'alarm'), 'by default: 24 h, 1 h and 10 min before, ring at the start');
select t_ok((set_reminder_settings('{"minutes":[30,120],"ring_sound":"notification"}')->'minutes') = '[120,30]'::jsonb,
  'a person picks their own reminder times');
select t_ok(my_reminder_settings()->>'ring_sound' = 'notification' and (my_reminder_settings()->>'start_ring')::boolean,
  '… and a sound; what they left out stays as it was');
select t_err($$select set_reminder_settings('{"minutes":[7]}')$$, 'Invalid reminder time', 'only the offered times can be picked');
select t_err($$select set_reminder_settings('{"minutes":[5,10,15,30,60]}')$$, 'at most 4', 'at most four times');
select t_err($$select set_reminder_settings('{"alarm_sound":"https://x.example/a.mp3"}')$$, 'Invalid sound', 'only built-in sounds');
select t_ok((select messages and calls and reminders from my_notification_prefs()), 'the old switches (older app versions) still read the same');
reset role;
select t_err($$set role anon; select my_reminder_settings()$$, 'permission denied', 'a visitor cannot read settings');
reset role;

select t_ok(reminder_due(now() + interval '25 minutes', now() - interval '2 days', '{1440,60,10}') = 60, 'due: the smallest window the lesson is inside');
select t_ok(reminder_due(now() + interval '25 minutes', now() - interval '10 minutes', '{1440,60,10}') is null,
  'a lesson booked 10 minutes ago gets no 1-hour reminder (as Round D)');
select t_ok(reminder_due(now() + interval '9 minutes', now() - interval '1 minute', '{1440,60,10}') = 10, '… but it still gets the 10-minute one');
select t_ok(reminder_due(now() + interval '3 hours', now() - interval '2 days', '{1440,60,10}') = 1440, 'three hours ahead: the 24-hour one is still due');
select t_ok(reminder_due(now() - interval '1 minute', now() - interval '2 days', '{1440,60,10}') is null, 'nothing for a lesson that started');

\echo '--- Batch 4 (6.2) reminders at each person''s own times'
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', :'subj', now() + interval '25 minutes', 60, 'online', 'confirmed', 8, 1, now() - interval '2 days') returning id as l1 \gset
select send_lesson_reminders() >= 2;
select t_ok(exists (select 1 from notifications where user_id = :'kid' and data->>'lesson_id' = :'l1' and data->>'minutes' = '30'
                    and body like '% starts in 30 minutes.'), 'the student who picked 30 minutes gets the 30-minute reminder');
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'lesson_id' = :'l1' and data->>'kind' = '1h'),
  'the tutor with the defaults gets the 1-hour one at the same moment');
select t_ok((select data->>'body_ar' from notifications where user_id = :'kid' and data->>'lesson_id' = :'l1' and data->>'minutes' = '30')
            = 'الدرس رقم ' || (select number from lessons where id = :'l1') || ' يبدأ بعد 30 دقيقة.', 'it has Arabic');
select t_ok(not exists (select 1 from lesson_reminder_log where lesson_id = :'l1' and user_id = :'kid' and minutes <> 30), 'one reminder at a time');
select send_lesson_reminders();
select t_ok((select count(*) from notifications where data->>'lesson_id' = :'l1' and data->>'type' = 'reminder') = 2, 'running again sends nothing twice');
update lessons set starts_at = now() + interval '8 minutes' where id = :'l1';
select send_lesson_reminders();
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'lesson_id' = :'l1' and data->>'kind' = '10m'),
  'later the tutor gets the 10-minute one');
select t_ok(not exists (select 1 from notifications where user_id = :'kid' and data->>'lesson_id' = :'l1' and data->>'minutes' = '10'),
  '… the student, who did not pick 10 minutes, does not');

\echo '--- Batch 4 (6.2) both sides ring when the lesson starts'
select t_as(:'tut'); set role authenticated;
select null from set_reminder_settings('{"start_ring":false}');
reset role;
update lessons set starts_at = now() - interval '30 seconds' where id = :'l1';
select send_lesson_reminders();
select t_ok(exists (select 1 from notifications where user_id = :'kid' and data->>'lesson_id' = :'l1' and data->>'type' = 'lesson_start'
                    and (data->>'urgent')::boolean and data->>'title_ar' = 'درسك يبدأ الآن'), 'the student''s phone rings when the lesson starts');
select t_ok(not exists (select 1 from notifications where user_id = :'tut' and data->>'lesson_id' = :'l1' and data->>'type' = 'lesson_start'),
  'the tutor switched the start ring off, so it does not ring for him');
select send_lesson_reminders();
select t_ok((select count(*) from notifications where data->>'lesson_id' = :'l1' and data->>'type' = 'lesson_start') = 1, 'it rings once');
select t_as(:'tut'); set role authenticated;
select null from set_reminder_settings('{"start_ring":true}');
reset role;

\echo '--- Batch 4 (12.1) nudge'
select t_as(:'stu'); set role authenticated;
select t_ok((nudge(:'tut')->>'ok')::boolean, 'a student nudges the tutor they chat with');
reset role;
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'type' = 'nudge' and (data->>'urgent')::boolean
                    and title = 'Nudge' and data->>'body_ar' like '% نكزك.'), '… the tutor''s phone rings, with Arabic');
select t_as(:'stu'); set role authenticated;
select t_err(format('select nudge(%L)', :'tut'), 'Wait a minute', 'one nudge a minute');
select t_err(format('select nudge(%L)', :'stu2'), 'only nudge people you chat with', 'no nudging strangers');
select t_err(format('select nudge(%L)', :'stu'), 'Not allowed', 'no nudging yourself');
reset role;
update nudges set at = now() - interval '2 minutes';
select t_as(:'tut'); set role authenticated;
select null from set_notification_prefs(p_calls => false);
reset role;
select t_as(:'stu'); set role authenticated;
select t_ok(not (nudge(:'tut')->>'rings')::boolean, 'with call ringing off, the nudge is a quiet notice');
reset role;
select t_as(:'tut'); set role authenticated;
select null from set_notification_prefs(p_calls => true);
reset role;
update app_settings set value = 'false' where key = 'nudge_enabled';
update nudges set at = now() - interval '2 minutes';
select t_as(:'stu'); set role authenticated;
select t_err(format('select nudge(%L)', :'tut'), 'switched off', 'the admin can switch nudges off');
reset role;
update app_settings set value = 'true' where key = 'nudge_enabled';
select t_err(format('set role anon; select nudge(%L)', :'tut'), 'permission denied', 'a visitor cannot nudge');
reset role;

\echo '--- Batch 4 (12.3) booking details in the notification'
insert into lessons (student_id, tutor_id, subject_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', :'subj', date_trunc('day', now()) + interval '3 days 14 hours', 45, 'online', 'confirmed', 8, 1, now())
  returning id as l2 \gset
insert into wallet_transactions (user_id, amount, kind, lesson_id) values (:'kid', -8, 'booking', :'l2');
select push_notification(:'tut', 'New lesson booked', 'Lesson #' || number || ' was booked.', jsonb_build_object('lesson_id', id))
  from lessons where id = :'l2';
select t_ok((select body like E'%\n%45 min%$8.00%paid from the Dars balance' from notifications
             where user_id = :'tut' and title = 'New lesson booked' and data->>'lesson_id' = :'l2'),
  'the tutor sees the subject, time, length, price and how it was paid');
select t_ok((select body like '%' || to_char(((date_trunc('day', now()) + interval '3 days 14 hours') at time zone 'UTC') + interval '180 minutes', 'HH24:MI') || '%'
             from notifications where user_id = :'tut' and title = 'New lesson booked' and data->>'lesson_id' = :'l2'), '… the time in the tutor''s own zone');
select t_ok((select data->>'body_ar' like E'%\n%45 دقيقة%الدفع: من رصيد درس' from notifications
             where user_id = :'tut' and title = 'New lesson booked' and data->>'lesson_id' = :'l2'), '… and in Arabic');
update app_settings set value = '"SYP"' where key = 'display_currency';
update app_settings set value = '150' where key = 'usd_to_syp';
select push_notification(:'kid', 'Lesson cancelled', 'Lesson was cancelled.', jsonb_build_object('lesson_id', :'l2'));
select t_ok((select data->>'details' like '%1,200 SYP%' from notifications where user_id = :'kid' and title = 'Lesson cancelled'
             and data->>'lesson_id' = :'l2'), 'in Syrian pounds when the app shows SYP');
update app_settings set value = '0' where key = 'usd_to_syp';
select push_notification(:'kid', 'Some other notice', 'Hello.', jsonb_build_object('lesson_id', :'l2'));
select t_ok((select body = 'Hello.' from notifications where user_id = :'kid' and title = 'Some other notice'), 'other notices are left as they were');

\echo '--- Batch 4 (04) emails'
update profiles set email = 'kid4@example.org' where id = :'kid';
update profiles set email = 'parent4@example.org' where id = :'par';
select push_notification(:'kid', 'Lesson rescheduled', 'Your lesson was moved.', jsonb_build_object('lesson_id', :'l2'));
select t_ok(not exists (select 1 from email_outbox), 'with emails switched off (the default) nothing is queued');
update app_settings set value = 'true' where key = 'email_enabled';
select push_notification(:'kid', 'Lesson rescheduled', 'Your lesson was moved.', jsonb_build_object('lesson_id', :'l2'));
select t_ok((select count(*) = 1 from email_outbox where to_email = 'kid4@example.org' and kind = 'lessons'
             and body like '%45 min%' and subject like '%|%'), 'switched on: a move notice also goes by email, Arabic and English');
select t_ok((select token is not null from email_outbox where to_email = 'kid4@example.org' limit 1), '… with the person''s unsubscribe link');
select push_notification(:'kid', 'Top-up received', 'Money added.', '{}');
select push_notification(:'kid', 'Lesson reminder', 'Lesson #1 starts in 10 minutes.', '{"type":"reminder","minutes":10}');
select t_ok((select count(*) = 1 from email_outbox where to_email = 'kid4@example.org'),
  'top-up and other money notices, and short reminders, are not emailed');
select push_notification(:'kid', 'Lesson reminder', 'Lesson #1 starts in 24 hours.', '{"type":"reminder","minutes":1440}');
select t_ok((select count(*) = 1 from email_outbox where to_email = 'kid4@example.org' and kind = 'reminders'), 'a 24-hour reminder is emailed');
select push_notification(:'tut', 'Lesson rescheduled', 'Moved.', jsonb_build_object('lesson_id', :'l2'));
select t_ok(not exists (select 1 from email_outbox o join profiles p on p.id = :'tut' where o.user_id = :'tut'), 'no email for someone with no address');
select t_as(:'kid'); set role authenticated;
select null from set_reminder_settings('{"email_lessons":false}');
reset role;
select push_notification(:'kid', 'Lesson rescheduled', 'Moved again.', jsonb_build_object('lesson_id', :'l2'));
select t_ok((select count(*) = 1 from email_outbox where to_email = 'kid4@example.org' and kind = 'lessons'), 'a person can turn lesson emails off');
select t_ok(email_unsubscribe((select email_token from notification_prefs where user_id = :'kid'), 'all'), 'the unsubscribe link works');
select t_ok((select not email_reminders and not email_weekly from notification_prefs where user_id = :'kid'), '… and stops every kind');
select t_ok(not email_unsubscribe(gen_random_uuid(), 'all'), 'a wrong link changes nothing');

-- 20 Dec batch (3): the weekly e-mail now comes from the one weekly report job (build_weekly_parent_reports).
select t_ok(build_weekly_parent_reports() >= 1, 'the weekly parent summary is queued');
select t_ok((select body like '%Batch Four Student%' and body like '%(coming)%' from email_outbox where to_email = 'parent4@example.org' and kind = 'weekly'),
  '… with the child''s lessons of the past and coming week');

select count(*) as q from email_outbox where status = 'queued' \gset
select t_ok((select count(*) from email_claim(50)) = :q, 'the sender takes the queued emails');
select t_ok((select count(*) from email_claim(50)) = 0, '… once');
select email_done(id, true) from email_outbox where to_email = 'parent4@example.org';
select email_done(id, false, 'bounced') from email_outbox where to_email = 'kid4@example.org';
select t_ok((select status = 'sent' and sent_at is not null from email_outbox where to_email = 'parent4@example.org'), 'a sent email is marked sent');
select t_ok((select bool_and(status = 'queued') from email_outbox where to_email = 'kid4@example.org'), 'a failed one is tried again (up to 3 times)');
select t_err($$set role authenticated; select email_claim(5)$$, 'permission denied', 'only the sender (service role) can take emails');
reset role;
select t_as(:'kid'); set role authenticated;
select t_ok((select count(*) = 0 from email_outbox), 'people cannot read the email queue (only the admin can)');
reset role;
update app_settings set value = 'false' where key = 'email_enabled';

\echo '--- Batch 4 Arabic for the new texts'
select t_ok((select count(*) = 15 from server_texts where id between 1701 and 1715), 'every new text has Arabic');
select t_ok(server_text_ar('Wait a minute before nudging again') = 'انتظر دقيقة قبل النكز مرة أخرى', 'refusals come back in Arabic');
