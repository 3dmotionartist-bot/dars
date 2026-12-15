-- Round I1: privacy and urgent fixes.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

\echo '--- I1 1.1 notifications only for their own person'
reset role;
update profiles set status = 'active' where id in (:'stu', :'tut', :'admin');
insert into notifications (user_id, title, body) values (:'tut', 'New booking', 'A student booked a lesson') returning id as tn \gset
insert into notifications (user_id, title, body) values (:'admin', 'Admin own', 'for the admin') returning id as an \gset
select t_as(:'admin'); set role authenticated;
select t_ok((select count(*) from notifications where user_id <> auth.uid()) = 0,
  'an admin account no longer reads other people''s notifications (the live connection sends only readable rows)');
select t_ok((select count(*) from notifications where id = :tn) = 0, 'an admin does not see the tutor''s "New booking"');
select t_ok((select count(*) from notifications where id = :an) = 1, 'an admin still reads their own notifications');
update notifications set read_at = now() where id = :tn;
reset role;
select t_ok((select read_at is null from notifications where id = :tn), 'an admin cannot mark someone else''s notification read');
select t_as(:'admin'); set role authenticated;
update notifications set read_at = now() where id = :an;
reset role;
select t_ok((select read_at is not null from notifications where id = :an), 'an admin marks their own as read');
select t_as(:'stu'); set role authenticated;
select t_ok((select count(*) from notifications where user_id <> auth.uid()) = 0, 'a student reads only their own');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok((select count(*) from notifications where id = :tn) = 1, 'the tutor reads the booking notification');
reset role;
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_ok((select count(*) from notifications) = 0, 'a visitor reads no notifications');
reset role;
select t_ok((select count(*) from pg_policies where tablename = 'notifications' and policyname = 'admin_all') = 0, 'no admin read rule on notifications');
select t_ok((select count(*) from pg_policies where tablename = 'messages' and policyname = 'admin_all') = 1,
  'admins still read chats for the monitoring page (the app drops chats that are not its own)');

\echo '--- I1 1.5 admin students page'
select t_as(:'admin'); set role authenticated;
select t_ok((select count(*) >= 0 from admin_account_deletions), 'the admin reads the account-deletion list');
reset role;
select t_as(:'stu'); set role authenticated;
select t_ok((select count(*) from admin_account_deletions where user_id <> auth.uid()) = 0, 'a student sees no one else''s deletion request');
reset role;

\echo '--- I1 1.4 the student moves a lesson to another day and time'
reset role;
\set ostu '00000000-0000-0000-0000-0000000000b9'
select id as ostu from profiles where role = 'student' and id <> :'stu' limit 1 \gset
update tutor_profiles set cancel_hours = 12, tz_offset_min = 180 where user_id = :'tut';
delete from availability_slots where tutor_id = :'tut';
insert into availability_slots (tutor_id, weekday, start_time, end_time) select :'tut', d, '00:00', '24:00' from generate_series(0, 6) d;
update lessons set status = 'cancelled' where tutor_id = :'tut' and starts_at > now();
select (date_trunc('hour', now()) + interval '5 days') as t0 \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0', 60, 'online', 'confirmed', 10, 1.5) returning id as les, number as les_no \gset
select t_ok((select reschedule_count from lessons where id = :'les') = 0 and (select value #>> '{}' from app_settings where key = 'max_reschedules') = '2',
  'new lessons start with no moves; the owner''s limit is 2');

select t_as(:'stu'); set role authenticated;
select reschedule_lesson(:'les', :'t0'::timestamptz + interval '1 day 3 hours');
reset role;
select t_ok((select starts_at = :'t0'::timestamptz + interval '1 day 3 hours' and reschedule_count = 1 and status = 'confirmed' from lessons where id = :'les'),
  'moved to another day AND hour; still confirmed; counted');
select t_ok((select count(*) from notifications where user_id = :'tut' and title = 'Lesson rescheduled'
             and split_part(body, E'\n', 1) = 'Lesson #' || :les_no || ' moved from '
               || to_char((:'t0'::timestamptz at time zone 'UTC') + interval '180 minutes', 'YYYY-MM-DD HH24:MI') || ' to '
               || to_char(((:'t0'::timestamptz + interval '1 day 3 hours') at time zone 'UTC') + interval '180 minutes', 'YYYY-MM-DD HH24:MI') || '.'
             and data ->> 'body_ar' like 'تم نقل الدرس رقم ' || :les_no || ' من %') = 1,
  'the tutor is told "moved from … to …" in the tutor''s time, with the Arabic');

select t_as(:'stu'); set role authenticated;
select reschedule_lesson(:'les', :'t0'::timestamptz + interval '1 day 3 hours 30 minutes');
reset role;
select t_ok((select reschedule_count = 2 from lessons where id = :'les'), 'a move that overlaps its own old time is fine (the lesson does not block itself)');
select t_as(:'stu'); set role authenticated;
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (:'t0'::timestamptz + interval '2 days')::text),
  'already moved 2 times', 'a third move is refused (owner''s limit 2)');
reset role;
update app_settings set value = '3' where key = 'max_reschedules';
select t_as(:'stu'); set role authenticated;
select reschedule_lesson(:'les', :'t0'::timestamptz + interval '2 days');
reset role;
select t_ok((select reschedule_count = 3 from lessons where id = :'les'), 'the owner can raise the limit');
update app_settings set value = '2' where key = 'max_reschedules';
update lessons set reschedule_count = 0 where id = :'les';

-- other checks the server keeps
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'ostu', :'tut', :'t0'::timestamptz + interval '4 days', 60, 'online', 'confirmed', 10, 1.5) returning id as other \gset
select t_as(:'stu'); set role authenticated;
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (:'t0'::timestamptz + interval '4 days')::text),
  'already has a lesson', 'a time the tutor is busy is refused');
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (:'t0'::timestamptz + interval '2 days')::text),
  'different time', 'the same time is refused');
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (now() - interval '1 hour')::text),
  'in the future', 'a time in the past is refused');
select t_err(format('select reschedule_lesson(%L, %L)', :'other', (:'t0'::timestamptz + interval '6 days')::text),
  'Only the student', 'nobody moves another student''s lesson');
reset role;
select t_ok((select starts_at = :'t0'::timestamptz + interval '2 days' and reschedule_count = 0 from lessons where id = :'les'), 'refused moves change nothing');
select t_as(:'tut'); set role authenticated;
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (:'t0'::timestamptz + interval '6 days')::text),
  'Only the student', 'the tutor cannot move it this way');
reset role;
delete from availability_slots where tutor_id = :'tut';
insert into availability_slots (tutor_id, weekday, start_time, end_time) select :'tut', d, '09:00', '12:00' from generate_series(0, 6) d;
select t_as(:'stu'); set role authenticated;
select t_err(format('select reschedule_lesson(%L, %L)',
  :'les', ((date_trunc('day', now() + interval '8 days') + interval '20 hours') at time zone 'UTC')::text), 'outside the tutor', 'outside working hours is refused');
reset role;
update lessons set starts_at = now() + interval '3 hours' where id = :'les';
select t_as(:'stu'); set role authenticated;
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (:'t0'::timestamptz + interval '6 days')::text),
  'too late', 'inside the tutor''s notice period it is refused');
reset role;
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_err(format('select reschedule_lesson(%L, %L)', :'les', (:'t0'::timestamptz + interval '6 days')::text),
  'permission denied', 'a visitor cannot call it');
reset role;
update lessons set status = 'cancelled' where id in (:'les', :'other');
delete from availability_slots where tutor_id = :'tut';
