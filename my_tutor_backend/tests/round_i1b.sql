-- Round I1b: pay from balance, calls only during the lesson, admin pages, small money fixes.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

reset role;
update profiles set status = 'active' where id in (:'stu', :'tut', :'admin');
create or replace function t_set_balance(u uuid, target numeric) returns void language sql as $$
  insert into wallet_transactions (user_id, amount, kind, note)
  select u, target - wallet_balance(u), 'adjustment', 'test balance' where target <> wallet_balance(u);
$$;
update lessons set status = 'cancelled' where tutor_id = :'tut' and starts_at > now();
select (date_trunc('hour', now()) + interval '10 days') as t0 \gset

\echo '--- I1b W1 pay a waiting booking from the balance'
-- A. enough balance → paid in full, once
select t_set_balance(:'stu', 50);
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0', 60, 'online', 'pending_payment', 30, 4.5) returning id as la, number as la_no \gset
insert into payments (user_id, lesson_id, amount, method) values (:'stu', :'la', 30, 'sham_cash') returning id as pa \gset

select t_as(:'admin'); set role authenticated;
select t_err(format('select pay_pending_from_wallet(%L)', :'pa'), 'Payment not found', 'another account (even an admin) cannot pay someone''s booking from its own balance');
reset role;
select t_as(:'tut'); set role authenticated;
select t_err(format('select pay_pending_from_wallet(%L)', :'pa'), 'Payment not found', 'the tutor of the lesson cannot use it either');
reset role;
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_err(format('select pay_pending_from_wallet(%L)', :'pa'), 'permission denied', 'a visitor cannot call it');
reset role;
select t_err(format('select pay_pending_from_wallet(%L)', :'pa'), 'Sign in', 'no signed-in person → refused');
select t_ok(wallet_balance(:'stu') = 50 and (select status from lessons where id = :'la') = 'pending_payment',
  'the refused calls changed nothing');

select t_as(:'stu'); set role authenticated;
select pay_pending_from_wallet(:'pa') as ra \gset
select t_ok((:'ra'::jsonb ->> 'paid')::boolean and (:'ra'::jsonb ->> 'wallet_used')::numeric = 30 and (:'ra'::jsonb ->> 'amount_due')::numeric = 0,
  'the owner pays it: paid in full, 30 from the balance, nothing left to transfer');
select pay_pending_from_wallet(:'pa') as ra2 \gset
reset role;
select t_ok((:'ra2'::jsonb ->> 'already')::boolean and (:'ra2'::jsonb ->> 'wallet_used')::numeric = 0,
  'pressing it again does nothing ("already paid")');
select t_ok(wallet_balance(:'stu') = 20, 'the balance went down once: 50 → 20');
select t_ok((select count(*) from wallet_transactions where payment_id = :'pa' and kind = 'booking') = 1, 'one wallet line for the payment');
select t_ok((select status = 'confirmed' from lessons where id = :'la'), 'the lesson is confirmed');
select t_ok((select status = 'paid' and amount = 0 and method = 'wallet' and paid_at is not null from payments where id = :'pa'),
  'the transfer request is closed (paid, 0 by transfer, method wallet) so revenue does not count it twice');
select t_ok((select count(*) from notifications where user_id = :'tut' and title = 'New lesson booked'
             and split_part(body, E'\n', 1) = 'Lesson #' || :la_no || ' was booked and paid.' and data ->> 'body_ar' like 'تم حجز الدرس رقم%') = 1,
  'the tutor is told, in Arabic too');
select t_ok(exists (select 1 from conversations where student_id = :'stu' and tutor_id = :'tut'), 'the chat with the tutor is open');
select refund_lesson_internal(:'la', 'test cancel') as back \gset
select t_ok(:'back'::numeric = 30 and wallet_balance(:'stu') = 50, 'cancelling it later refunds exactly 30 (not 60)');
update lessons set status = 'cancelled' where id = :'la';

-- B. not enough balance → the balance is used, the transfer drops to the rest
select t_set_balance(:'stu', 10);
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0'::timestamptz + interval '1 day', 60, 'online', 'pending_payment', 30, 4.5) returning id as lb \gset
insert into payments (user_id, lesson_id, amount, method) values (:'stu', :'lb', 30, 'sham_cash') returning id as pb \gset
select t_as(:'stu'); set role authenticated;
select pay_pending_from_wallet(:'pb') as rb \gset
select t_ok(not (:'rb'::jsonb ->> 'paid')::boolean and (:'rb'::jsonb ->> 'wallet_used')::numeric = 10 and (:'rb'::jsonb ->> 'amount_due')::numeric = 20,
  'balance 10, price 30: 10 from the balance and 20 left to transfer (both amounts returned)');
select t_err(format('select pay_pending_from_wallet(%L)', :'pb'), 'balance is empty', 'again with an empty balance → refused, nothing taken');
reset role;
select t_ok((select amount = 20 and status = 'pending' and method = 'sham_cash' from payments where id = :'pb')
        and (select status = 'pending_payment' from lessons where id = :'lb') and wallet_balance(:'stu') = 0,
  'the transfer is now 20, still waiting; the lesson still waits for payment');
update lessons set created_at = now() - interval '7 hours' where id = :'lb';
select expire_pending_payments() >= 1 as x \gset
select t_ok((select status = 'cancelled' from lessons where id = :'lb') and wallet_balance(:'stu') = 10
        and (select status = 'failed' from payments where id = :'pb'),
  'if the rest is never paid, the booking expires and the 10 comes back to the balance');

-- C. cancelled / expired / under review / past / not a booking → refused
select t_set_balance(:'stu', 100);
select t_as(:'stu'); set role authenticated;
select t_err(format('select pay_pending_from_wallet(%L)', :'pb'), 'no longer waiting', 'an expired booking cannot be paid');
reset role;
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0'::timestamptz + interval '2 days', 60, 'online', 'cancelled', 30, 4.5) returning id as lc \gset
insert into payments (user_id, lesson_id, amount, method) values (:'stu', :'lc', 30, 'sham_cash') returning id as pc \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0'::timestamptz + interval '3 days', 60, 'online', 'pending_payment', 30, 4.5) returning id as ld \gset
insert into payments (user_id, lesson_id, amount, method, status) values (:'stu', :'ld', 30, 'sham_cash', 'under_review') returning id as pd \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() - interval '2 hours', 60, 'online', 'pending_payment', 30, 4.5) returning id as le \gset
insert into payments (user_id, lesson_id, amount, method) values (:'stu', :'le', 30, 'sham_cash') returning id as pe \gset
insert into payments (user_id, amount, method, purpose) values (:'stu', 25, 'sham_cash', 'top_up') returning id as pt \gset
select t_as(:'stu'); set role authenticated;
select t_err(format('select pay_pending_from_wallet(%L)', :'pc'), 'no longer waiting', 'a cancelled lesson cannot be paid');
select t_err(format('select pay_pending_from_wallet(%L)', :'pd'), 'being checked', 'a booking whose receipt is being checked cannot be paid twice');
select t_err(format('select pay_pending_from_wallet(%L)', :'pe'), 'time has passed', 'a lesson whose time has passed cannot be paid');
select t_err(format('select pay_pending_from_wallet(%L)', :'pt'), 'Payment not found', 'a top-up cannot be "paid" from the balance');
select t_err(format('select pay_pending_from_wallet(%L)', gen_random_uuid()), 'Payment not found', 'an unknown id is refused');
reset role;
select t_ok(wallet_balance(:'stu') = 100, 'none of the refused calls took money');
update lessons set status = 'cancelled' where id in (:'ld', :'le');
update payments set status = 'failed' where id in (:'pc', :'pd', :'pe', :'pt');

-- D. a package
insert into packages (student_id, tutor_id, level_id, total_hours, discount_pct, price, status)
  values (:'stu', :'tut', 'high', 4, 0, 40, 'pending_payment') returning id as pk \gset
insert into payments (user_id, package_id, amount, method) values (:'stu', :'pk', 40, 'sham_cash') returning id as pp \gset
select t_as(:'stu'); set role authenticated;
select pay_pending_from_wallet(:'pp') as rp \gset
reset role;
select t_ok((:'rp'::jsonb ->> 'paid')::boolean and (select status = 'active' from packages where id = :'pk') and wallet_balance(:'stu') = 60
        and (select count(*) from wallet_transactions where package_id = :'pk' and kind = 'booking') = 1,
  'a waiting package is paid from the balance too and becomes active');
select t_ok((select count(*) from notifications where user_id = :'tut' and title = 'New package purchased'
             and data ->> 'package_id' = :'pk') = 1, 'the tutor is told about the package');

-- E. sent twice at the same moment (two real connections)
create extension if not exists dblink;
select t_set_balance(:'stu', 50);
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0'::timestamptz + interval '4 days', 60, 'online', 'pending_payment', 30, 4.5) returning id as lf \gset
insert into payments (user_id, lesson_id, amount, method) values (:'stu', :'lf', 30, 'sham_cash') returning id as pf \gset
select dblink_connect('c1', 'dbname=' || current_database()) as x \gset
select dblink_connect('c2', 'dbname=' || current_database()) as x \gset
select string_agg(dblink_exec(c, 'begin') || dblink_exec(c, format('set request.jwt.claims = %L', json_build_object('sub', :'stu', 'role', 'authenticated')::text)) || dblink_exec(c, 'set role authenticated'), ',') as x
  from unnest(array['c1', 'c2']) c \gset
select x as r1 from dblink('c1', format('select pay_pending_from_wallet(%L)::text', :'pf')) as t(x text) \gset
select dblink_send_query('c2', format('select pay_pending_from_wallet(%L)::text', :'pf')) as x \gset
select pg_sleep(0.5) is not null as x \gset
select t_ok(dblink_is_busy('c2') = 1, 'the second press waits while the first is still running');
select dblink_exec('c1', 'commit') as x \gset
select x as r2 from dblink_get_result('c2') as t(x text) \gset
select count(*) as x from dblink_get_result('c2') as t(x text) \gset
select dblink_exec('c2', 'commit') as x \gset
select t_ok((:'r1'::jsonb ->> 'wallet_used')::numeric = 30 and (:'r2'::jsonb ->> 'already')::boolean,
  'two presses at the same moment: the first pays, the second finds it already paid');
select t_ok(wallet_balance(:'stu') = 20 and (select count(*) from wallet_transactions where payment_id = :'pf') = 1,
  'money was taken once (50 → 20)');

-- the same with not enough balance: the second finds the balance used up
select t_set_balance(:'stu', 10);
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', :'t0'::timestamptz + interval '5 days', 60, 'online', 'pending_payment', 30, 4.5) returning id as lg \gset
insert into payments (user_id, lesson_id, amount, method) values (:'stu', :'lg', 30, 'sham_cash') returning id as pg \gset
select string_agg(dblink_exec(c, 'begin') || dblink_exec(c, format('set request.jwt.claims = %L', json_build_object('sub', :'stu', 'role', 'authenticated')::text)) || dblink_exec(c, 'set role authenticated'), ',') as x
  from unnest(array['c1', 'c2']) c \gset
select x as r1 from dblink('c1', format('select pay_pending_from_wallet(%L)::text', :'pg')) as t(x text) \gset
select dblink_send_query('c2', format('select pay_pending_from_wallet(%L)::text', :'pg')) as x \gset
select pg_sleep(0.3) is not null as x \gset
select dblink_exec('c1', 'commit') as x \gset
create function pg_temp.second_result() returns text language plpgsql as $$
begin
  perform * from dblink_get_result('c2') as t(x text);
  return 'no error';
exception when others then return sqlerrm;
end $$;
select pg_temp.second_result() as e2 \gset
select dblink_disconnect('c2') as x \gset
select t_ok(:'e2' like '%balance is empty%', 'two presses with balance 10: the second is refused ("balance is empty")');
select t_ok(wallet_balance(:'stu') = 0 and (select amount from payments where id = :'pg') = 20
        and (select count(*) from wallet_transactions where payment_id = :'pg') = 1,
  'the 10 was taken once and the transfer is 20');
select dblink_disconnect('c1') as x \gset
update lessons set status = 'cancelled' where id in (:'lf', :'lg');
update payments set status = 'failed' where id = :'pg';

\echo '--- I1b 1.2 calls in a chat only during the lesson'
reset role;
update app_settings set value = 'false' where key = 'chat_calls_anytime';
select ensure_conversation(:'stu', :'tut') as conv \gset
update lessons set status = 'cancelled' where tutor_id = :'tut' and status in ('confirmed', 'pending_payment');
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', date_trunc('minute', now()) + interval '1 hour', 60, 'online', 'confirmed', 10, 1.5) returning id as cl \gset

select t_as(:'stu'); set role authenticated;
select chat_call_allowed(:'conv') as w \gset
select t_ok(not (:'w'::jsonb ->> 'allowed')::boolean and (:'w'::jsonb ->> 'next_starts_at') is not null,
  'before the lesson: not allowed, and the next lesson time is given');
select t_err(format('insert into messages (conversation_id, sender_id, kind, body) values (%L, %L, ''call'', ''video:abcde-fghjk-mnpqr-stuvw'')', :'conv', :'stu'),
  'during your lesson time only', 'a video call before the lesson is refused by the server');
select t_err(format('insert into messages (conversation_id, sender_id, kind, body) values (%L, %L, ''call'', ''meet:abcde-fghjk-mnpqr-stuvw'')', :'conv', :'stu'),
  'during your lesson time only', 'an old app''s meeting link outside the lesson is refused too');
insert into messages (conversation_id, sender_id, kind, body) values (:'conv', :'stu', 'text', 'hello before the lesson');
select t_ok(true, 'ordinary messages still go through');
reset role;

update lessons set starts_at = now() - interval '1 minute' where id = :'cl';
select t_as(:'tut'); set role authenticated;
select chat_call_allowed(:'conv') as w \gset
select t_ok((:'w'::jsonb ->> 'allowed')::boolean and (:'w'::jsonb ->> 'lesson_id') = :'cl', 'at the start: allowed (the tutor asks)');
insert into messages (conversation_id, sender_id, kind, body) values (:'conv', :'tut', 'call', 'voice:abcde-fghjk-mnpqr-stuvx');
select t_ok(true, 'the call message is accepted during the lesson');
reset role;

update lessons set starts_at = now() - interval '65 minutes' where id = :'cl';
select t_ok((chat_call_window(:'conv') ->> 'allowed')::boolean, 'just after the end, inside the 10-minute grace: still allowed');
update lessons set starts_at = now() - interval '71 minutes' where id = :'cl';
select t_ok(not (chat_call_window(:'conv') ->> 'allowed')::boolean, 'after the end + grace: refused');
update app_settings set value = '15' where key = 'chat_call_grace_minutes';
select t_ok((chat_call_window(:'conv') ->> 'allowed')::boolean, 'the grace minutes are a setting (15 → allowed again)');
update app_settings set value = '10' where key = 'chat_call_grace_minutes';

update lessons set starts_at = now() - interval '1 minute', status = 'cancelled' where id = :'cl';
select t_ok(not (chat_call_window(:'conv') ->> 'allowed')::boolean, 'a cancelled lesson does not open calls');
update lessons set status = 'pending_payment' where id = :'cl';
select t_ok(not (chat_call_window(:'conv') ->> 'allowed')::boolean, 'an unpaid lesson does not open calls');
update lessons set status = 'confirmed' where id = :'cl';

select t_as(:'admin'); set role authenticated;
select t_err(format('select chat_call_allowed(%L)', :'conv'), 'Not allowed', 'someone outside the chat cannot ask (even an admin)');
reset role;
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_err(format('select chat_call_allowed(%L)', :'conv'), 'permission denied', 'a visitor cannot ask');
reset role;
update lessons set status = 'cancelled' where id = :'cl';

select t_as(:'stu'); set role authenticated;
select t_err('select admin_set_setting(''chat_calls_anytime'', ''true'')', 'Admins only', 'a student cannot switch calls on');
update app_settings set value = 'true' where key = 'chat_calls_anytime';
reset role;
select t_ok((select value #>> '{}' from app_settings where key = 'chat_calls_anytime') = 'false', 'nor change the setting directly');
select t_as(:'admin'); set role authenticated;
select admin_set_setting('chat_calls_anytime', 'true');
reset role;
select t_as(:'stu'); set role authenticated;
select chat_call_allowed(:'conv') as w \gset
insert into messages (conversation_id, sender_id, kind, body) values (:'conv', :'stu', 'call', 'video:abcde-fghjk-mnpqr-stuvy');
reset role;
select t_ok((:'w'::jsonb ->> 'allowed')::boolean and (:'w'::jsonb ->> 'anytime')::boolean, 'admin switch "Any time": calls work with no lesson');
select t_ok(exists (select 1 from audit_log where action = 'setting' and target = 'chat_calls_anytime' and actor_id = :'admin'),
  'the change is in the audit log with who made it');
select t_as(:'admin'); set role authenticated;
select admin_set_setting('chat_calls_anytime', 'false');
reset role;
select t_as(:'stu'); set role authenticated;
select t_err(format('insert into messages (conversation_id, sender_id, kind, body) values (%L, %L, ''call'', ''video:abcde-fghjk-mnpqr-stuvz'')', :'conv', :'stu'),
  'during your lesson time only', 'switched back to "Only during the lesson": refused again');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok((select changed_by from admin_setting_history('chat_calls_anytime') limit 1) is not null
        and (select value #>> '{}' from admin_setting_history('chat_calls_anytime') limit 1) = 'false',
  'the dashboard can show who changed "Calls in chat" last, and to what');
reset role;
select t_as(:'stu'); set role authenticated;
select t_err('select * from admin_setting_history(''chat_calls_anytime'')', 'Admins only', 'only admins see the history');
reset role;

\echo '--- I1b 1.5 admin Students page'
reset role;
insert into account_deletions (user_id) values (:'stu') on conflict (user_id) do update set status = 'waiting';
select t_set_balance(:'stu', 12);
select t_as(:'admin'); set role authenticated;
select t_ok((select balance from admin_account_deletions where user_id = :'stu') = 12,
  'with a deletion waiting, the admin reads the deletions list and its balance (was: permission denied for function wallet_balance)');
select t_ok((select count(*) from profiles where role in ('student', 'parent')) > 0
        and (select count(*) from wallet_balances) > 0, 'the admin reads the students and their balances');
reset role;
select t_as(:'stu'); set role authenticated;
select t_ok(admin_wallet_balance(:'tut') is null, 'the balance helper tells a non-admin nothing');
select t_ok((select count(*) from admin_account_deletions where user_id <> auth.uid()) = 0
        and (select balance from admin_account_deletions where user_id = auth.uid()) is null,
  'a student sees only their own request there, with no balance from the admin helper');
reset role;
update account_deletions set status = 'cancelled' where user_id = :'stu';

\echo '--- I1b 1.7 free cancel right after a late booking'
reset role;
update tutor_profiles set cancel_hours = 12 where user_id = :'tut';
select t_set_balance(:'stu', 0);
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() + interval '3 hours', 60, 'online', 'confirmed', 20, 3) returning id as fc1 \gset
insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (:'stu', -20, 'booking', :'fc1', 'test booking');
select t_as(:'stu'); set role authenticated;
select cancel_lesson(:'fc1') as r \gset
reset role;
select t_ok(not (:'r'::jsonb ->> 'late_cancellation')::boolean and (:'r'::jsonb ->> 'refunded')::numeric = 20 and (:'r'::jsonb ->> 'free_after_booking')::boolean
        and wallet_balance(:'stu') = 0,
  'booked inside the notice period, cancelled a minute later → free, full refund (lesson #12 case)');

insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '3 hours', 60, 'online', 'confirmed', 20, 3, now() - interval '11 minutes') returning id as fc2 \gset
select t_as(:'stu'); set role authenticated;
select cancel_lesson(:'fc2') as r \gset
reset role;
select t_ok((:'r'::jsonb ->> 'late_cancellation')::boolean, 'after the 10 minutes the notice-period rule applies again (late)');

insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() + interval '5 minutes', 60, 'online', 'confirmed', 20, 3) returning id as fc3 \gset
select t_as(:'stu'); set role authenticated;
select cancel_lesson(:'fc3') as r \gset
reset role;
select t_ok((:'r'::jsonb ->> 'late_cancellation')::boolean, 'a lesson that starts within those 10 minutes is not free to cancel');

update app_settings set value = '0' where key = 'free_cancel_minutes';
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() + interval '3 hours 10 minutes', 60, 'online', 'confirmed', 20, 3) returning id as fc4 \gset
select t_as(:'stu'); set role authenticated;
select cancel_lesson(:'fc4') as r \gset
reset role;
select t_ok((:'r'::jsonb ->> 'late_cancellation')::boolean, 'the minutes are a setting (0 = off)');
update app_settings set value = '10' where key = 'free_cancel_minutes';
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission)
  values (:'stu', :'tut', now() + interval '2 days', 60, 'online', 'confirmed', 20, 3) returning id as fc5 \gset
select t_as(:'stu'); set role authenticated;
select cancel_lesson(:'fc5') as r \gset
reset role;
select t_ok(not (:'r'::jsonb ->> 'late_cancellation')::boolean, 'outside the notice period nothing changed: free as before');

\echo '--- I1b 1.7 admin accounts do not book'
update app_settings set value = 'false' where key = 'allow_admin_booking';
delete from availability_slots where tutor_id = :'tut';
insert into availability_slots (tutor_id, weekday, start_time, end_time) select :'tut', d, '00:00', '24:00' from generate_series(0, 6) d;
select t_set_balance(:'admin', 500);
select t_as(:'admin'); set role authenticated;
select t_err(format('select book_lesson(%L, %L, 60, ''math'')', :'tut', (date_trunc('hour', now()) + interval '6 days 2 hours')::text),
  'Admin accounts cannot book', 'an admin account cannot book a lesson');
select t_err(format('select buy_package(%L, 4)', :'tut'), 'Admin accounts cannot book', 'nor buy a package');
reset role;
select t_ok(wallet_balance(:'admin') = 500, 'and nothing was taken from its balance');
select t_err(format('insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission) values (%L, %L, now() + interval ''7 days'', 60, ''online'', ''confirmed'', 10, 1)', :'admin', :'tut'),
  'Admin accounts cannot book', 'every way a lesson is made is checked (not only book_lesson)');
update app_settings set value = 'true' where key = 'allow_admin_booking';
select t_as(:'admin'); set role authenticated;
select book_lesson(:'tut', date_trunc('hour', now()) + interval '6 days 2 hours', 60, 'math') as ab \gset
reset role;
select t_ok((:'ab'::jsonb ->> 'lesson_id') is not null, 'with "allow_admin_booking" on (for testing) an admin can book');
select t_as(:'stu'); set role authenticated;
select book_lesson(:'tut', date_trunc('hour', now()) + interval '6 days 4 hours', 60, 'math') as sb \gset
reset role;
select t_ok((:'sb'::jsonb ->> 'lesson_id') is not null, 'students book as before');
update lessons set status = 'cancelled' where id in ((:'ab'::jsonb ->> 'lesson_id')::uuid, (:'sb'::jsonb ->> 'lesson_id')::uuid);
update payments set status = 'failed' where lesson_id in ((:'ab'::jsonb ->> 'lesson_id')::uuid, (:'sb'::jsonb ->> 'lesson_id')::uuid) and status = 'pending';
delete from availability_slots where tutor_id = :'tut';
