-- 21 Dec 2026: feature 6, group lessons (2 to 6 students).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set tut   '00000000-0000-0000-0000-0000000000c2'
\set g1    '00000000-0000-0000-0000-00000021a1a1'
\set g2    '00000000-0000-0000-0000-00000021a2a2'
\set g3    '00000000-0000-0000-0000-00000021a3a3'
\set g4    '00000000-0000-0000-0000-00000021a4a4'
\set g5    '00000000-0000-0000-0000-00000021a5a5'

-- other test files re-run older migrations; put this round's functions back first.
\ir ../supabase/migrations/20261221000054_group_lessons.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'tut', :'admin');
update tutor_profiles set verification = 'approved', instant_booking = false, commission_rate = 0.2, cancel_hours = 12 where user_id = :'tut';
update lessons set status = 'cancelled', awaiting_tutor = false where tutor_id = :'tut' and status in ('confirmed', 'pending_payment');
update app_settings set value = 'true' where key = 'bookable_without_hours';
update app_settings set value = '"USD"' where key = 'display_currency';
insert into tutor_subjects (tutor_id, subject_id) values (:'tut', 'math') on conflict do nothing;
delete from tutor_subjects where tutor_id = :'tut' and subject_id = 'physics';
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'g1', 'g1@test.dars', null, '{"full_name":"Rami Haddad","role":"student"}'),
  (:'g2', 'g2@test.dars', null, '{"full_name":"Sara Khoury","role":"student"}'),
  (:'g3', 'g3@test.dars', null, '{"full_name":"Omar Nasser","role":"student"}'),
  (:'g4', 'g4@test.dars', null, '{"full_name":"Lina Saleh","role":"student"}'),
  (:'g5', 'g5@test.dars', null, '{"full_name":"Nour Aziz","role":"student"}')
on conflict (id) do nothing;
update profiles set status = 'active', level_id = 'high' where id in (:'g1', :'g2', :'g3', :'g4', :'g5');
insert into wallet_transactions (user_id, amount, kind, note)
select u, 100, 'top_up', 'test' from unnest(array[:'g1', :'g2', :'g3', :'g4']::uuid[]) u;
select (date_trunc('hour', now()) + interval '10 days') as t0 \gset
select (date_trunc('hour', now()) + interval '11 days') as t1 \gset

\echo '--- group lessons: off until Admin switches them on'
update app_settings set value = 'false' where key = 'group_lessons_enabled';
select t_as(:'tut'); set role authenticated;
select t_err($$select create_group_lesson('math', now() + interval '3 days', 60, 4, 8)$$, 'not available', 'switch off: a tutor can''t publish a group lesson');
select t_ok(open_group_lessons() = '[]'::jsonb, 'switch off: students see no group lessons');
reset role;
update app_settings set value = 'true' where key = 'group_lessons_enabled';

\echo '--- publishing'
select t_as(:'tut'); set role authenticated;
select t_err(format($$select create_group_lesson('math', %L, 60, 7, 8)$$, :'t0'), 'between 2 and 6', 'more than 6 seats refused');
select t_err(format($$select create_group_lesson('math', %L, 60, 1, 8)$$, :'t0'), 'between 2 and 6', '1 seat refused');
select t_err(format($$select create_group_lesson('math', %L, 60, 3, 8, null, 4)$$, :'t0'), 'smallest number', 'a minimum above the seats refused');
select t_err(format($$select create_group_lesson('math', %L, 60, 3, 0)$$, :'t0'), 'price per student', 'a price of 0 refused');
select t_err($$select create_group_lesson('math', now() + interval '2 hours', 60, 3, 8)$$, 'at least 7 hours', 'too close to the check time refused');
select t_err(format($$select create_group_lesson('physics', %L, 60, 3, 8)$$, :'t0'), 'subject you teach', 'a subject the tutor doesn''t teach refused');
select (create_group_lesson('math', :'t0', 60, 3, 10, 'high', null, 'Algebra revision', 'Call me 0933 123 456')->>'id') as ga \gset
reset role;
select t_ok((select min_students = 2 and capacity = 3 and price = 10 and status = 'open'
                   and cutoff_at = :'t0'::timestamptz - interval '6 hours' from group_lessons where id = :'ga'),
  'published: 3 seats, at least 2 students, $10 each, check 6 hours before');
select t_ok(position('0933' in (select notes from group_lessons where id = :'ga')) = 0, 'a phone number in the note is masked');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select create_group_lesson('math', %L, 60, 3, 8)$$, :'t0'), 'already has a lesson', 'a second group at the same time refused');
reset role;

\echo '--- the time is held for one-to-one bookings too'
select t_as(:'g5'); set role authenticated;
select t_err(format($$select book_lesson(%L, %L, 60, 'math')$$, :'tut', :'t0'), 'already has a lesson',
  'a one-to-one booking over an open group lesson is refused');
reset role;

\echo '--- booking a seat'
select t_as(:'g1'); set role authenticated;
select open_group_lessons('math', 'high') as og \gset
select t_ok(jsonb_array_length(:'og'::jsonb) = 1 and (:'og'::jsonb->0->>'seats_taken')::int = 0 and :'og'::jsonb->0->'students' = 'null'::jsonb,
  'students find it (with the seats taken, no list of names)');
select book_group_seat(:'ga') as b1 \gset
select t_ok(:'b1'::jsonb->>'status' = 'confirmed' and (:'b1'::jsonb->>'wallet_used')::numeric = 10, 'seat paid from the Dars balance');
select t_err(format($$select book_group_seat(%L)$$, :'ga'), 'already have a seat', 'the same student can''t book twice');
reset role;
select t_ok((select group_id = :'ga' and not awaiting_tutor and price = 10 and commission = 2 and duration_min = 60
                   and starts_at = :'t0'::timestamptz from lessons where id = (:'b1'::jsonb->>'lesson_id')::uuid),
  'the seat is a lesson in the group: same time, $10, 20% commission, and it does not wait for the tutor''s answer');
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'type' = 'group_seat' and data->>'group_id' = :'ga'),
  'the tutor is told a student booked');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select book_group_seat(%L)$$, :'ga'), 'cannot book yourself', 'the tutor can''t book a seat');
reset role;
update profiles set level_id = 'kids' where id = :'g4';
select t_as(:'g4'); set role authenticated;
select t_err(format($$select book_group_seat(%L)$$, :'ga'), 'another study level', 'a student at another level can''t book');
reset role;
update profiles set level_id = 'high' where id = :'g4';
select t_as(:'g2'); set role authenticated;
select book_group_seat(:'ga', false, 'bank_transfer') as b2 \gset
select t_ok(:'b2'::jsonb->>'status' = 'pending_payment' and (:'b2'::jsonb->>'amount_due')::numeric = 10, 'a seat paid by transfer waits for payment');
reset role;
select t_as(:'g3'); set role authenticated;
select book_group_seat(:'ga') as b3 \gset
reset role;
select t_as(:'g4'); set role authenticated;
select t_err(format($$select book_group_seat(%L)$$, :'ga'), 'full', 'a seat waiting for payment counts: 3 of 3 means full');
select t_err(format($$select group_messages(%L)$$, :'ga'), 'not found', 'someone outside the group can''t read its chat');
reset role;

\echo '--- seats keep the group''s time; the tutor cancels the whole group'
select t_as(:'tut'); set role authenticated;
select t_err(format($$select cancel_lesson(%L)$$, :'b1'::jsonb->>'lesson_id'), 'whole group', 'the tutor can''t cancel one student');
reset role;
select t_as(:'g1'); set role authenticated;
select t_err(format($$select reschedule_lesson(%L, %L)$$, :'b1'::jsonb->>'lesson_id', :'t1'), 'can''t be moved', 'a student can''t move a seat');
reset role;

\echo '--- the group room'
select t_as(:'g1'); set role authenticated;
select group_room_info(:'ga') as ri \gset
select t_ok((select bool_and(m->>'name' not like '% %') from jsonb_array_elements(:'ri'::jsonb->'members') m where m->>'role' = 'student')
            and jsonb_array_length(:'ri'::jsonb->'members') = 3,
  'a student sees the tutor and the paid students, first names only (the unpaid seat is not in the room)');
select t_ok(realtime_can_join('dars-room-group-' || :'ga') and realtime_can_join('dars-call-group-' || :'ga'), 'members join the room''s private channels');
select send_group_message(:'ga', 'my number is 0944 555 666') as m1 \gset
select t_ok(position('0944' in :'m1') = 0, 'group chat masks phone numbers');
reset role;
select t_as(:'g2'); set role authenticated;
select t_ok(not realtime_can_join('dars-room-group-' || :'ga'), 'a student who has not paid yet is not in the room');
select t_err(format($$select send_group_message(%L, 'hi')$$, :'ga'), 'not found', '… and can''t write in the chat');
reset role;
select t_as(:'g5'); set role authenticated;
select t_ok(not realtime_can_join('dars-room-group-' || :'ga') and not is_group_member(:'ga'), 'someone else can''t join the room');
reset role;
select t_as(:'tut'); set role authenticated;
select group_room_info(:'ga') as rt \gset
select t_ok(exists (select 1 from jsonb_array_elements(:'rt'::jsonb->'members') m where m->>'name' = 'Rami Haddad'), 'the tutor sees full names');
select t_ok(jsonb_array_length(group_messages(:'ga')) = 1, 'the tutor reads the group chat');
reset role;

\echo '--- the check before the start'
select t_as(:'tut'); set role authenticated;
select (create_group_lesson('math', :'t1', 60, 4, 12)->>'id') as gb \gset
reset role;
select t_as(:'g1'); set role authenticated; select book_group_seat(:'gb') as c1 \gset
reset role;
select t_as(:'g2'); set role authenticated; select book_group_seat(:'gb', false, 'bank_transfer') as c2 \gset
reset role;
select wallet_balance(:'g1') as bal_before \gset
select check_group_lessons(:'t1'::timestamptz - interval '6 hours' + interval '1 minute') as ran \gset
select t_ok((select status = 'cancelled' and cancel_reason = 'Not enough students booked' from group_lessons where id = :'gb'),
  'only 1 paid student of the 2 needed at the check: the group is cancelled');
select t_ok(wallet_balance(:'g1') = :'bal_before'::numeric + 12, '… the paid student gets the full $12 back');
select t_ok((select status = 'cancelled' from lessons where id = (:'c2'::jsonb->>'lesson_id')::uuid)
            and (select status = 'failed' from payments where id = (:'c2'::jsonb->>'payment_id')::uuid),
  '… the unpaid seat is closed and its payment cancelled');
select t_ok((select count(*) from notifications where data->>'type' = 'group_cancelled' and data->>'group_id' = :'gb') = 3,
  '… both students and the tutor are told');
select t_ok(check_group_lessons(:'t1'::timestamptz) = 0, 'the check does not run twice');

-- Group A: 2 paid at the check -> goes ahead; booking still open until the start while a seat is free.
update lessons set status = 'cancelled', awaiting_tutor = false where id = (:'b2'::jsonb->>'lesson_id')::uuid;
select check_group_lessons(:'t0'::timestamptz - interval '6 hours' + interval '1 minute') as ran2 \gset
select t_ok((select status = 'confirmed' from group_lessons where id = :'ga'), '2 paid students of the 2 needed: the group goes ahead');
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'type' = 'group_confirmed' and data->>'group_id' = :'ga'),
  '… and the tutor is told');

\echo '--- cancel rules per seat (same as a one-to-one lesson)'
select wallet_balance(:'g3') as b3_before \gset
select t_as(:'g3'); set role authenticated;
select cancel_lesson((:'b3'::jsonb->>'lesson_id')::uuid) as cx \gset
reset role;
select t_ok((:'cx'::jsonb->>'refunded')::numeric = 10 and wallet_balance(:'g3') = :'b3_before'::numeric + 10,
  'a student who cancels 10 days ahead gets the full $10 back');
select t_ok((select status = 'confirmed' from group_lessons where id = :'ga'), '… and the group still goes ahead');
-- a late cancel: move group A to 2 hours from now (as the server would), then cancel
select set_config('dars.group_op', '1', false);
update group_lessons set starts_at = now() + interval '2 hours', cutoff_at = now() - interval '4 hours' where id = :'ga';
update lessons set starts_at = now() + interval '2 hours' where group_id = :'ga';
select set_config('dars.group_op', '', false);
select t_as(:'g4'); set role authenticated;
select book_group_seat(:'ga') as b4 \gset
select cancel_lesson((:'b4'::jsonb->>'lesson_id')::uuid) as cx4 \gset
reset role;
select t_ok((:'cx4'::jsonb->>'late_cancellation')::boolean or (:'cx4'::jsonb->>'free_after_booking') is not null,
  'a seat booked after the check can still be booked while the group goes ahead');
select t_ok((select count(*) from wallet_transactions where lesson_id = (:'b4'::jsonb->>'lesson_id')::uuid and kind in ('refund', 'earning')) = 1,
  'a late cancel follows the one-to-one rule (refunded in the first minutes, otherwise paid to the tutor)');

\echo '--- in the lesson: attendance, delivered, summary'
select set_config('dars.group_op', '1', false);
update group_lessons set starts_at = now() - interval '10 minutes' where id = :'ga';
update lessons set starts_at = now() - interval '10 minutes' where group_id = :'ga';
select set_config('dars.group_op', '', false);
select t_as(:'tut'); set role authenticated;
select log_group_attendance(:'ga', 'join', 'test');
reset role;
select t_ok((select count(*) from lesson_attendance a join lessons l on l.id = a.lesson_id
             where l.group_id = :'ga' and l.status = 'confirmed' and a.user_id = :'tut') = 1,
  'the tutor''s join counts on every paid seat');
select t_as(:'g1'); set role authenticated;
select log_group_attendance(:'ga', 'join', 'test');
reset role;
select t_ok((select count(*) from lesson_attendance a where a.user_id = :'g1'
               and a.lesson_id = (:'b1'::jsonb->>'lesson_id')::uuid) = 1, 'a student''s join counts on their own seat');
select t_as(:'g1'); set role authenticated;
select t_err(format($$select mark_group_delivered(%L)$$, :'ga'), 'not found', 'only the tutor marks the group delivered');
reset role;
select coalesce(sum(amount), 0) as earn0 from wallet_transactions where user_id = :'tut' and kind = 'earning' \gset
select t_as(:'tut'); set role authenticated;
select t_ok(save_group_summary(:'ga', 'We revised factorising. Practise page 12.') = 1, 'one summary for the group is saved on each paid seat');
select t_ok(mark_group_delivered(:'ga') = 1, 'the tutor marks the group delivered');
reset role;
select t_ok((select status = 'delivered' and summary like 'We revised%' from lessons where id = (:'b1'::jsonb->>'lesson_id')::uuid),
  '… the seat is delivered with its summary');
select t_ok((select coalesce(sum(amount), 0) from wallet_transactions where user_id = :'tut' and kind = 'earning') = :'earn0'::numeric + 8,
  '… and the tutor earns $8 for it ($10 minus 20%)');

\echo '--- one reminder for the tutor per group'
select t_as(:'tut'); set role authenticated;
select (create_group_lesson('math', now() + interval '7 hours' + interval '5 minutes', 60, 3, 9)->>'id') as gc \gset
reset role;
select t_as(:'g1'); set role authenticated; select book_group_seat(:'gc') as d1 \gset
reset role;
select t_as(:'g3'); set role authenticated; select book_group_seat(:'gc') as d3 \gset
reset role;
select set_config('dars.group_op', '1', false);
update group_lessons set starts_at = now() + interval '55 minutes', status = 'confirmed' where id = :'gc';
update lessons set starts_at = now() + interval '55 minutes', created_at = now() - interval '1 day' where group_id = :'gc';
select set_config('dars.group_op', '', false);
delete from notifications where data->>'type' = 'reminder';
select send_lesson_reminders() as rem \gset
select t_ok((select count(*) from notifications where user_id = :'tut' and data->>'type' = 'reminder' and data->>'group_id' = :'gc') = 1,
  'the tutor gets one reminder for the group, not one per student');
select t_ok((select count(*) from notifications where user_id in (:'g1', :'g3') and data->>'type' = 'reminder' and data->>'group_id' = :'gc') = 2,
  'each student gets their own');

\echo '--- group call: who sends what'
select set_config('dars.group_op', '1', false);
update group_lessons set starts_at = now() + interval '5 minutes' where id = :'gc';
update lessons set starts_at = now() + interval '5 minutes' where group_id = :'gc';
select set_config('dars.group_op', '', false);
select t_as(:'tut'); set role authenticated;
select group_call_publish(:'gc', 'sessTutor0001', '[{"trackName":"tutor-video","kind":"video"}]');
select t_ok(group_call_owns(:'gc', 'sessTutor0001'), 'the tutor owns their own session');
reset role;
select t_as(:'g1'); set role authenticated;
select t_ok(jsonb_array_length(group_call_peers(:'gc')) = 1 and group_call_session_ok(:'gc', 'sessTutor0001'),
  'a student sees the tutor''s video session and may pull it');
select t_ok(not group_call_session_ok(:'gc', 'someOtherSession'), 'a session from outside the group can''t be pulled');
select t_ok(group_call_allowed(:'gc'), 'the group room is open 5 minutes before the start');
select t_ok(not group_call_owns(:'gc', 'sessTutor0001'), 'a student can''t change the tutor''s session');
select t_err(format($$select group_call_publish(%L, 'bad id!', '[]')$$, :'gc'), 'Bad session', 'a bad session id is refused');
reset role;
select t_as(:'g5'); set role authenticated;
select t_err(format($$select group_call_peers(%L)$$, :'gc'), 'not found', 'someone outside the group sees no sessions');
select t_ok(not group_call_allowed(:'gc'), '… and the media server refuses them');
reset role;

\echo '--- the tutor cancels a group'
select t_as(:'tut'); set role authenticated;
select (create_group_lesson('math', :'t1', 45, 5, 7)->>'id') as gd \gset
reset role;
select t_as(:'g1'); set role authenticated; select book_group_seat(:'gd') as e1 \gset
reset role;
select t_as(:'g3'); set role authenticated; select book_group_seat(:'gd') as e3 \gset
reset role;
select wallet_balance(:'g1') as w1 \gset
select wallet_balance(:'g3') as w3 \gset
select t_as(:'tut'); set role authenticated;
select t_ok((cancel_group_lesson(:'gd', 'I am ill')->>'cancelled_seats')::int = 2, 'the tutor cancels the group: 2 seats');
reset role;
select t_ok(wallet_balance(:'g1') = :'w1'::numeric + 7 and wallet_balance(:'g3') = :'w3'::numeric + 7, '… both students get $7 back in full');
select t_ok((select bool_and(tutor_cancelled) from lessons where group_id = :'gd'), '… and it counts as a tutor cancel on each seat');
select t_ok((select status = 'cancelled' from group_lessons where id = :'gd'), '… the group is cancelled');

\echo '--- admin'
select t_as(:'g1'); set role authenticated;
select t_err('select admin_group_lessons()', 'admin', 'only admins see every group lesson');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok(jsonb_array_length(admin_group_lessons()) >= 4, 'admins see the group lessons with their seats');
select t_ok(admin_cancel_group_lesson(:'gc', 'Test') = 2, 'admins can cancel a group (every seat refunded)');
reset role;
select t_ok(exists (select 1 from audit_log where action = 'cancel_group_lesson' and target = :'gc'), '… written to the audit log');

-- leave the switch as a new project has it
update app_settings set value = 'false' where key = 'group_lessons_enabled';
