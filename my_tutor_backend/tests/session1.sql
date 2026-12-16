-- Session 1 fixes (16 Dec 2026): tutor approval on the server, private channel names, notices for the student.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set stu2  '00000000-0000-0000-0000-0000000000b2'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set tut2  '00000000-0000-0000-0000-0000000000c2'
\set admin '00000000-0000-0000-0000-0000000000a1'

reset role;
update profiles set status = 'active' where id in (:'stu', :'stu2', :'tut', :'tut2', :'admin');
update lessons set status = 'cancelled', awaiting_tutor = false where tutor_id = :'tut' and starts_at > now();
update tutor_profiles set instant_booking = false where user_id = :'tut';
delete from availability_slots where tutor_id = :'tut';
update app_settings set value = 'true' where key = 'bookable_without_hours';
select t_set_balance(:'stu', 100);
select (date_trunc('hour', now()) + interval '12 days') as t0 \gset

\echo '--- Session 1 (2) "Request to book (I approve first)" is enforced by the server'
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz, 60, 'math') ->> 'lesson_id') as l1 \gset
reset role;
select t_ok((select status = 'confirmed' and awaiting_tutor and approval_deadline <= now() + interval '24 hours 1 minute'
                    and approval_deadline > now() from lessons where id = :'l1'),
  'a booking paid in full from the balance (what builds 69 and 81 do) waits for the tutor, answer within 24 h');
select t_ok(wallet_balance(:'stu') < 100, '… the money is held: it left the balance at booking, as before');
select t_ok((select count(*) = 0 from notifications where user_id = :'tut' and title = 'New lesson booked' and data->>'lesson_id' = :'l1'),
  '… the tutor does not get "New lesson booked"');
select t_ok((select count(*) = 1 from notifications where user_id = :'tut' and title = 'New booking request' and data->>'lesson_id' = :'l1'
                    and data ? 'details' and data->>'title_ar' = 'طلب حجز جديد'),
  '… but "New booking request" with the lesson details (Arabic too)');
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'Booking request sent' and data->>'lesson_id' = :'l1'),
  '… and the student is told it waits and that the amount is held');
select t_err(format('select assert_slot_free(%L, %L, 60)', :'tut', :'t0'), '', 'the slot stays held while it waits');

-- no reminders or start ring while waiting
select t_ok((select count(*) = 0 from lesson_reminder_log where lesson_id = :'l1'), 'no reminder yet');
update lessons set starts_at = now() - interval '1 minute' where id = :'l1';
select send_lesson_reminders();
select t_ok((select count(*) = 0 from lesson_reminder_log where lesson_id = :'l1'), 'no start ring or reminder for a lesson that waits for the tutor');
update lessons set starts_at = :'t0'::timestamptz where id = :'l1';

-- someone else cannot answer
select t_as(:'stu'); set role authenticated;
select t_err(format('select answer_booking_request(%L, true)', :'l1'), 'Lesson not found', 'the student cannot accept it');
reset role;
select t_as(:'tut2'); set role authenticated;
select t_err(format('select answer_booking_request(%L, true)', :'l1'), 'Lesson not found', 'another tutor cannot accept it');
reset role;

-- accept
select t_as(:'tut'); set role authenticated;
select answer_booking_request(:'l1', true);
select t_err(format('select answer_booking_request(%L, false)', :'l1'), 'not waiting for your answer', 'an answered request cannot be answered again');
reset role;
select t_ok((select status = 'confirmed' and not awaiting_tutor and approval_deadline is null from lessons where id = :'l1'),
  'the tutor accepts: the lesson is booked');
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'Booking accepted' and data->>'lesson_id' = :'l1'),
  '… and the student is told');

-- decline: full refund
select t_set_balance(:'stu', 100);
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '2 hours', 60, 'math') ->> 'lesson_id') as l2 \gset
reset role;
select wallet_balance(:'stu') as held \gset
select t_as(:'tut'); set role authenticated;
select (answer_booking_request(:'l2', false, 'Not free then') ->> 'refunded')::numeric > 0 as refunded \gset
reset role;
select t_ok(:'refunded'::boolean and wallet_balance(:'stu') = 100, 'the tutor declines: the full amount is back in the balance');
select t_ok((select status = 'cancelled' and cancelled_by = :'tut' and cancel_reason = 'Not free then' and not awaiting_tutor from lessons where id = :'l2'),
  '… the lesson is cancelled by the tutor with the reason');
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'Booking declined' and data->>'lesson_id' = :'l2'),
  '… and the student is told the money is back');

-- the student cancels while it waits: full refund even inside the tutor's cancel hours
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', date_trunc('hour', now()) + interval '3 hours', 60, 'math') ->> 'lesson_id') as l3 \gset
reset role;
update lessons set created_at = now() - interval '1 hour' where id = :'l3';   -- past the free minutes after booking
update tutor_profiles set cancel_hours = 24 where user_id = :'tut';             -- and inside the tutor's notice
select t_as(:'stu'); set role authenticated;
select t_ok((select p->>'outcome' = 'refund' and (p->>'awaiting_tutor')::boolean from cancel_preview(:'l3') p),
  'the cancel box says the full amount comes back while the tutor has not answered');
select t_ok((cancel_lesson(:'l3') ->> 'late_cancellation')::boolean = false, 'cancelling a waiting lesson is never a late cancellation');
reset role;
select t_ok(wallet_balance(:'stu') = 100, '… the full amount comes back');
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'You cancelled a lesson' and data->>'lesson_id' = :'l3'
                    and (data->>'refunded')::numeric > 0),
  'Session 1 (7): the student gets a notice for their own cancel, with the refund');

-- nobody answers in time
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '4 hours', 60, 'math') ->> 'lesson_id') as l4 \gset
reset role;
update lessons set approval_deadline = now() - interval '1 minute' where id = :'l4';
select t_ok(expire_booking_requests() >= 1, 'a request not answered in time expires');
select t_ok((select status = 'cancelled' and not awaiting_tutor from lessons where id = :'l4') and wallet_balance(:'stu') = 100,
  '… cancelled with the full amount back');
select t_ok((select count(*) = 2 from notifications where title = 'Booking request expired' and data->>'lesson_id' = :'l4'),
  '… and both are told');

-- paid later (card / transfer confirmed by the admin): waits too, no "booking confirmed" notices
select t_set_balance(:'stu', 0);
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '6 hours', 60, 'math', null, 'online', null, true, 'sham_cash') ->> 'payment_id') as p5 \gset
reset role;
select lesson_id as l5 from payments where id = :'p5' \gset
select t_ok((select status = 'pending_payment' and not awaiting_tutor from lessons where id = :'l5'), 'a booking waiting for payment is not a request yet');
select t_as(:'admin'); set role authenticated;
select confirm_payment(:'p5');
reset role;
select t_ok((select status = 'confirmed' and awaiting_tutor from lessons where id = :'l5'), 'once paid, it waits for the tutor');
select t_ok((select count(*) = 0 from notifications where data->>'payment_id' = :'p5' and title in ('New booking', 'Payment & booking confirmed')),
  '… the old "booked" notices are not sent');
select t_ok((select count(*) = 2 from notifications where data->>'lesson_id' = :'l5' and title in ('New booking request', 'Booking request sent')),
  '… the request notices are');

-- instant booking tutors: unchanged, and the student now gets a notice (item 7)
reset role;
update tutor_profiles set instant_booking = true where user_id = :'tut';
select t_set_balance(:'stu', 100);
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '8 hours', 60, 'math') ->> 'lesson_id') as l6 \gset
reset role;
select t_ok((select status = 'confirmed' and not awaiting_tutor from lessons where id = :'l6'), 'an instant-booking tutor: booked at once, as before');
select t_ok((select count(*) = 1 from notifications where user_id = :'tut' and title = 'New lesson booked' and data->>'lesson_id' = :'l6'),
  '… the tutor gets "New lesson booked" as before');
select t_ok((select count(*) = 1 from notifications where user_id = :'stu' and title = 'Booking confirmed' and data->>'lesson_id' = :'l6' and data ? 'details'),
  'Session 1 (7): the student gets "Booking confirmed" with the details');
update lessons set status = 'cancelled' where tutor_id = :'tut' and starts_at > now() and status = 'confirmed';

\echo '--- Session 1 (3) private channels under their own name; a third account cannot join'
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '60 days', 60, 'online', 'confirmed', 20, 3, now()) returning id as lc \gset
select t_as(:'stu'); set role authenticated;
select t_ok(realtime_can_join('priv:dars-room-lesson-' || :'lc') and realtime_can_join('priv:dars-call-lesson-' || :'lc')
            and realtime_can_join('dars-room-lesson-' || :'lc'), 'the student may join the lesson room and call, under the private name too');
select t_ok(realtime_can_join('priv:dars-' || :'stu') and realtime_can_join('priv:dars-wallet-' || :'stu'), '… and their own channels');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok(realtime_can_join('priv:dars-room-lesson-' || :'lc') and realtime_can_join('priv:dars-call-lesson-' || :'lc'), 'the tutor may join both');
reset role;
select t_as(:'stu2'); set role authenticated;
select t_ok(not realtime_can_join('priv:dars-room-lesson-' || :'lc') and not realtime_can_join('priv:dars-call-lesson-' || :'lc')
            and not realtime_can_join('dars-room-lesson-' || :'lc') and not realtime_can_join('dars-call-lesson-' || :'lc'),
  'a third signed-in account cannot join the lesson room or call, under either name');
select t_ok(not realtime_can_join('priv:dars-' || :'stu') and not realtime_can_join('priv:dars-wallet-' || :'stu'), '… nor someone else''s own channels');
select t_ok(not realtime_can_join('priv:') and not realtime_can_join('priv:priv:dars-' || :'stu2'), 'a bare or doubled prefix is refused');
reset role;
select t_as(:'tut2'); set role authenticated;
select t_ok(not realtime_can_join('priv:dars-room-lesson-' || :'lc'), 'another tutor cannot join either');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok(not realtime_can_join('priv:dars-call-lesson-' || :'lc'), 'not even an admin');
reset role;
-- the policies Realtime asks (when the stub has realtime.messages)
select t_ok(to_regclass('realtime.messages') is null
            or (select count(*) = 2 from pg_policies where schemaname = 'realtime' and tablename = 'messages' and policyname like 'dars private channels%'),
  'the two Realtime rules (read / send) call realtime_can_join');
update lessons set status = 'cancelled' where id = :'lc';
update tutor_profiles set instant_booking = true where user_id = :'tut';
select set_config('request.jwt.claims', '', false);
