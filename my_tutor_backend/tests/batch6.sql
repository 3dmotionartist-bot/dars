-- Batch 6 (14 Dec 2026): first-lesson text, record-checked badge, quarter / half-hour lesson starts.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

\echo '--- Batch 6 (9.5) «ماذا يحدث في الدرس الأول؟»'
reset role;
delete from tutor_pending_changes where tutor_id = :'tut';
select t_ok((select first_lesson_text = '' and record_checked_at is null and start_step = 60 from tutor_profiles where user_id = :'tut'),
  'a tutor starts with no first-lesson text, no record badge and whole-hour starts');
select t_ok((select first_lesson_text = '' and record_checked = false from public_tutors where id = :'tut'),
  'the public profile has the two new fields (empty / off)');

select t_as(:'tut'); set role authenticated;
update tutor_profiles set first_lesson_text = 'نتعارف ونحدد مستواك وخطة الدروس' where user_id = :'tut';
reset role;
select t_ok((select first_lesson_text = '' from tutor_profiles where user_id = :'tut')
        and (select changes ->> 'first_lesson_text' = 'نتعارف ونحدد مستواك وخطة الدروس' from tutor_pending_changes where tutor_id = :'tut'),
  'an approved tutor''s first-lesson text waits for the Dars team, like the "about" text');
select t_ok((select first_lesson_text = '' from public_tutors where id = :'tut'), '… students do not see it yet');

select t_as(:'tut'); set role authenticated;
select t_err(format('select admin_review_tutor_changes(%L, true)', :'tut'), 'Admins only', 'the tutor cannot approve his own text');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_review_tutor_changes(:'tut', true);
reset role;
select t_ok((select first_lesson_text = 'نتعارف ونحدد مستواك وخطة الدروس' from public_tutors where id = :'tut')
        and not exists (select 1 from tutor_pending_changes where tutor_id = :'tut'),
  'after the admin approves, the text is on the public profile');

-- An approved change that only touches another field keeps the text
select t_as(:'tut'); set role authenticated;
update tutor_profiles set about = about || ' .' where user_id = :'tut';
reset role;
select t_as(:'admin'); set role authenticated;
select admin_review_tutor_changes(:'tut', true);
reset role;
select t_ok((select first_lesson_text = 'نتعارف ونحدد مستواك وخطة الدروس' from tutor_profiles where user_id = :'tut'),
  'approving an "about" change does not touch the first-lesson text');

-- Clearing the text, and a refused change
select t_as(:'tut'); set role authenticated;
update tutor_profiles set first_lesson_text = '' where user_id = :'tut';
reset role;
select t_as(:'admin'); set role authenticated;
select admin_review_tutor_changes(:'tut', false, 'اكتب جملة أوضح');
reset role;
select t_ok((select first_lesson_text <> '' from tutor_profiles where user_id = :'tut'), 'a refused change leaves the old text');
select t_err(format('update tutor_profiles set first_lesson_text = repeat(%L, 1001) where user_id = %L', 'x', :'tut'),
  'check constraint', 'the text is at most 1000 characters');
-- A tutor not approved yet saves it at once (nothing public to protect)
select user_id as ptut from tutor_profiles where verification <> 'approved' limit 1 \gset
select t_as(:'ptut'); set role authenticated;
update tutor_profiles set first_lesson_text = 'درس أول' where user_id = :'ptut';
reset role;
select t_ok((select first_lesson_text = 'درس أول' from tutor_profiles where user_id = :'ptut'), 'a tutor still in review saves the text directly');
update tutor_profiles set first_lesson_text = '' where user_id = :'ptut';

\echo '--- Batch 6 (9.5) «تم التحقق من السجل»'
select t_as(:'tut'); set role authenticated;
select t_err(format('update tutor_profiles set record_checked_at = now() where user_id = %L', :'tut'),
  'managed by Dars', 'a tutor cannot give himself the badge');
select t_err(format('select admin_set_record_checked(%L, true)', :'tut'), 'Admins only', '… nor through the admin function');
reset role;
select t_as(:'stu'); set role authenticated;
select t_err(format('select admin_set_record_checked(%L, true)', :'tut'), 'Admins only', 'a student cannot either');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_set_record_checked(:'tut', true);
reset role;
select record_checked_at as rc1 from tutor_profiles where user_id = :'tut' \gset
select t_ok((select record_checked from public_tutors where id = :'tut') and :'rc1' <> '',
  'the admin switches the badge on and students see it');
select t_ok(exists (select 1 from audit_log where action = 'tutor_record_check' and target = :'tut'),
  '… and it is in the audit log');
select t_as(:'admin'); set role authenticated;
select admin_set_record_checked(:'tut', true);
reset role;
select t_ok((select record_checked_at = :'rc1'::timestamptz from tutor_profiles where user_id = :'tut'), 'switching it on again keeps the first check date');
select t_as(:'admin'); set role authenticated;
select t_ok((select record_checked_at is not null from admin_tutors where user_id = :'tut'), 'the admin list shows the check date');
select admin_set_record_checked(:'tut', false);
select t_err(format('select admin_set_record_checked(%L, true)', '00000000-0000-0000-0000-00000000ffff'), 'Tutor not found', 'an unknown tutor is refused');
reset role;
select t_ok((select not record_checked from public_tutors where id = :'tut'), 'switching it off removes the badge');

\echo '--- Batch 6 (12.2) quarter / half-hour starts'
select t_ok((tutor_schedule(:'tut') ->> 'start_step')::int = 60, 'the schedule tells the app to offer whole hours by default');
select t_as(:'tut'); set role authenticated;
update tutor_profiles set start_step = 30 where user_id = :'tut';
reset role;
select t_ok((select start_step from tutor_profiles where user_id = :'tut') = 30
        and not exists (select 1 from tutor_pending_changes where tutor_id = :'tut'),
  'the tutor chooses half hours; it is saved at once (no review needed)');
select t_ok((tutor_schedule(:'tut') ->> 'start_step')::int = 30, '… and the schedule tells the app');
select t_as(:'tut'); set role authenticated;
select t_err(format('update tutor_profiles set start_step = 20 where user_id = %L', :'tut'), 'check constraint', 'only 15, 30 or 60 minutes');
update tutor_profiles set start_step = 15 where user_id = :'tut';
reset role;
select t_ok((tutor_schedule(:'tut') ->> 'start_step')::int = 15, 'quarter hours can be chosen too');

-- The server books a quarter-hour start inside the working hours (it never required whole hours)
delete from availability_slots where tutor_id = :'tut';
insert into availability_slots (tutor_id, weekday, start_time, end_time) select :'tut', d, '09:00', '13:00' from generate_series(0, 6) d;
update tutor_profiles set tz_offset_min = 180 where user_id = :'tut';
select (date_trunc('day', now() at time zone 'UTC') + interval '6 days' + interval '6 hours 15 minutes') at time zone 'UTC' as q15 \gset
select t_ok((select count(*) = 0 from lessons where tutor_id = :'tut' and status in ('pending_payment', 'confirmed')
             and tstzrange(starts_at, starts_at + make_interval(mins => duration_min)) && tstzrange(:'q15'::timestamptz, :'q15'::timestamptz + interval '1 hour')),
  '(test setup: the tutor is free at 09:15)');
select assert_slot_free(:'tut', :'q15'::timestamptz, 60);
select t_ok(true, 'a lesson at 09:15 (tutor time) inside 09:00-13:00 is accepted');
select t_err(format('select assert_slot_free(%L, %L::timestamptz, 60)', :'tut', :'q15'::timestamptz + interval '3 hours'),
  'outside the tutor', '… a 12:15 hour-long lesson past 13:00 is still refused');
delete from availability_slots where tutor_id = :'tut';
update tutor_profiles set start_step = 60 where user_id = :'tut';
select t_ok((tutor_schedule(:'tut') ? 'slots') and (tutor_schedule(:'tut') ? 'busy') and (tutor_schedule(:'tut') ? 'tz_offset'),
  'old apps still find the keys they read in the schedule');
