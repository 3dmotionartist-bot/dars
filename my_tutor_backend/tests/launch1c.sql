-- Launch fixes (test round 1c): cancel preview = what cancel_lesson really does; the join device is saved.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

\echo '--- Launch fixes (1) the cancel box says what will really happen'
reset role;
update tutor_profiles set cancel_hours = 12 where user_id = :'tut';
select t_set_balance(:'stu', 100);
-- A. booked yesterday, starts in 2 hours: inside the tutor's 12-hour notice → no refund, the tutor is paid
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '2 hours', 60, 'online', 'confirmed', 30, 4.5, now() - interval '1 day') returning id as la \gset
insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (:'stu', -30, 'booking', :'la', 'test');
select t_as(:'stu'); set role authenticated;
select cancel_preview(:'la') as pa \gset
select t_ok((:'pa'::jsonb ->> 'outcome') = 'no_refund' and (:'pa'::jsonb ->> 'refund')::numeric = 0 and (:'pa'::jsonb ->> 'late')::boolean
        and (:'pa'::jsonb ->> 'notice_hours')::int = 12 and (:'pa'::jsonb ->> 'paid')::numeric = 30,
  'late cancel: the box says no refund (test 1c: it promised the money back)');
select cancel_lesson(:'la') as ca \gset
reset role;
select t_ok((:'ca'::jsonb ->> 'late_cancellation')::boolean and (:'ca'::jsonb ->> 'refunded')::numeric = 0
        and wallet_balance(:'stu') = 70, '… and the cancel does exactly that');

-- B. starts in 3 days: full refund of what was paid
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '3 days', 60, 'online', 'confirmed', 20, 3, now() - interval '1 day') returning id as lb \gset
insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (:'stu', -20, 'booking', :'lb', 'test');
select t_as(:'stu'); set role authenticated;
select cancel_preview(:'lb') as pb \gset
select t_ok((:'pb'::jsonb ->> 'outcome') = 'refund' and (:'pb'::jsonb ->> 'refund')::numeric = 20, 'early cancel: the box shows the amount that comes back');
select cancel_lesson(:'lb') as cb \gset
reset role;
select t_ok((:'cb'::jsonb ->> 'refunded')::numeric = (:'pb'::jsonb ->> 'refund')::numeric and wallet_balance(:'stu') = 70,
  '… and exactly that amount comes back');

-- C. booked 2 minutes ago, starts in 2 hours: free within the first minutes after booking
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '2 hours', 60, 'online', 'confirmed', 15, 2.25, now() - interval '2 minutes') returning id as lc \gset
insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (:'stu', -15, 'booking', :'lc', 'test');
select t_as(:'stu'); set role authenticated;
select cancel_preview(:'lc') as pc \gset
select t_ok((:'pc'::jsonb ->> 'outcome') = 'refund' and (:'pc'::jsonb ->> 'free_after_booking')::boolean
        and (:'pc'::jsonb ->> 'refund')::numeric = 15, 'just booked: full refund, and the box says why');
reset role;

-- D. the tutor cancels a late lesson: the student always gets the money back
select t_as(:'tut'); set role authenticated;
select cancel_preview(:'lc') as pd \gset
select t_ok((:'pd'::jsonb ->> 'outcome') = 'refund' and (:'pd'::jsonb ->> 'by_tutor')::boolean, 'tutor cancels: the student is refunded');
reset role;
update lessons set status = 'cancelled' where id = :'lc';
select t_set_balance(:'stu', 0);

-- E. waiting for payment: nothing was paid; the transfer being checked is cancelled with it
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() + interval '3 days', 60, 'online', 'pending_payment', 30, 4.5) returning id as le \gset
insert into payments (user_id, lesson_id, amount, method, status) values (:'stu', :'le', 30, 'sham_cash', 'under_review');
select t_as(:'stu'); set role authenticated;
select cancel_preview(:'le') as pe \gset
select t_ok((:'pe'::jsonb ->> 'outcome') = 'nothing_paid' and (:'pe'::jsonb ->> 'waiting_transfer')::numeric = 30,
  'not paid yet: nothing to refund, and the transfer being checked is named');
reset role;
select t_as(:'admin'); set role authenticated;
select t_err(format('select cancel_preview(%L)', :'le'), 'Lesson not found', 'someone outside the lesson cannot look');
reset role;
update lessons set status = 'cancelled' where id = :'le';
update payments set status = 'failed' where lesson_id = :'le';
select t_ok((select count(*) from wallet_transactions where lesson_id in (:'la', :'lb', :'lc', :'le') and kind = 'refund') = 1,
  'the preview itself moves no money');

\echo '--- Launch fixes (4) the join device is saved'
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() - interval '5 minutes', 60, 'online', 'confirmed', 10, 1.5) returning id as lj \gset
select t_as(:'tut'); set role authenticated;
select log_lesson_attendance(:'lj', 'join', 'windows');
select log_lesson_attendance(:'lj', 'leave', 'windows');
reset role;
select t_as(:'stu'); set role authenticated;
select log_lesson_attendance(:'lj', 'join', 'android');
reset role;
select t_ok((select count(*) from lesson_attendance where lesson_id = :'lj' and device is not null) = 3
        and (select device from lesson_attendance where lesson_id = :'lj' and user_id = :'stu') = 'android',
  'every join and leave keeps its device (one write, no lookup by time)');
select t_as(:'admin'); set role authenticated;
select t_ok((select count(*) from jsonb_array_elements((select attendance from admin_lessons where id = :'lj')) a
             where a ->> 'device' in ('windows', 'android')) = 3, 'Admin → Lessons gets the device of each join');
reset role;
update lessons set status = 'cancelled' where id = :'lj';
