-- 20 Dec 2026: features 4 (invite code) and 5 (weekly parent report).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c2'
\set f1    '00000000-0000-0000-0000-00000020f1f1'
\set f2    '00000000-0000-0000-0000-00000020f2f2'
\set f3    '00000000-0000-0000-0000-00000020f3f3'
\set f4    '00000000-0000-0000-0000-00000020f4f4'
\set f5    '00000000-0000-0000-0000-00000020f5f5'
\set f6    '00000000-0000-0000-0000-00000020f6f6'
\set fa    '00000000-0000-0000-0000-00000020fafa'
\set par   '00000000-0000-0000-0000-00000020e1e1'
\set kid   '00000000-0000-0000-0000-00000020e2e2'
\set par2  '00000000-0000-0000-0000-00000020e3e3'
\set kid2  '00000000-0000-0000-0000-00000020e4e4'

-- other test files re-run older migrations; put this round's functions back first.
\ir ../supabase/migrations/20261220000051_invite_weekly.sql

reset role;
select set_config('request.jwt.claims', '', false);
-- Supabase keeps each file's details (eTag) in storage.objects.metadata; the test stub has no such column.
alter table storage.objects add column if not exists metadata jsonb;
insert into storage.buckets (id, name) values ('receipts', 'receipts') on conflict (id) do nothing;
update profiles set status = 'active' where id in (:'stu', :'tut', :'admin');
update lessons set status = 'cancelled', awaiting_tutor = false where tutor_id = :'tut' and status in ('confirmed', 'pending_payment');
update tutor_profiles set instant_booking = true, trial_price = null, commission_rate = null where user_id = :'tut';
update app_settings set value = 'true' where key = 'bookable_without_hours';
update app_settings set value = '10000' where key = 'usd_to_syp';
select (date_trunc('hour', now()) + interval '30 days') as t0 \gset
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'f1', 'f1@test.dars', null, '{"full_name":"Friend One","role":"student"}'),
  (:'f2', 'f2@test.dars', null, '{"full_name":"Friend Two","role":"student"}'),
  (:'f3', 'f3@test.dars', null, '{"full_name":"Friend Three","role":"student"}'),
  (:'f4', 'f4@test.dars', null, '{"full_name":"Friend Four","role":"parent"}'),
  (:'f5', 'f5@test.dars', null, '{"full_name":"Friend Five","role":"student"}'),
  (:'f6', 'f6@test.dars', null, '{"full_name":"Friend Six","role":"student"}'),
  (:'fa', 'fa@test.dars', null, '{"full_name":"Friend A","role":"student"}'),
  (:'par', 'par@test.dars', null, '{"full_name":"Parent One","role":"parent"}'),
  (:'kid', 'kid@test.dars', null, '{"full_name":"Kid One","role":"student"}'),
  (:'par2', 'par2@test.dars', null, '{"full_name":"Parent Two","role":"parent"}'),
  (:'kid2', 'kid2@test.dars', null, '{"full_name":"Kid Two","role":"student"}')
on conflict (id) do nothing;
update profiles set status = 'active' where id in (:'f1', :'f2', :'f3', :'f4', :'f5', :'f6', :'fa', :'par', :'kid', :'par2', :'kid2');

\echo '--- 4. invite code: settings and the switch'
select t_ok(not exists (select 1 from app_settings where key = 'referral_commission'), 'the old 10% referral_commission setting is gone');
select t_ok((select value = 'false'::jsonb from app_settings where key = 'invite_enabled'), 'the invite code starts switched OFF');
select t_ok((invite_settings()->>'pct')::numeric = 0.20 and (invite_settings()->>'cap')::int = 5 and (invite_settings()->>'max_syp')::numeric = 25000,
  'defaults: 20% off, at most 25,000 pounds, 5 rewarded invites a month');
select t_as(:'stu'); set role authenticated;
select t_ok(not (my_invite() ? 'code'), 'switched off: the Account box shows no code');
reset role; select t_as(:'f1'); set role authenticated;
select t_err('select redeem_invite_code(''ABCDEF'', ''dev-friend-1'')', 'Invite codes are switched off right now', 'switched off: a code is refused');
reset role;
update app_settings set value = 'true' where key = 'invite_enabled';
select t_ok((select count(*) from server_texts where id between 2401 and 2410) = 10, 'the new messages have Arabic');

\echo '--- 4. the inviter''s personal code'
select t_as(:'stu'); set role authenticated;
select note_device('dev-inviter-phone-1');
select my_invite()->>'code' as code \gset
select t_ok(:'code' ~ '^[A-HJ-NP-Z2-9]{6}$', 'a student gets a 6-letter code with no look-alike letters (0/O, 1/I)');
select t_ok(my_invite()->>'code' = :'code', '… and always the same one');
select t_ok((my_invite()->>'invited')::int = 0 and (my_invite()->>'rewarded_this_month')::int = 0, '… with the counts of friends invited and rewarded');
reset role;
select t_ok(not exists (select 1 from account_devices where device_hash = 'dev-inviter-phone-1'), 'the phone id itself is never stored, only a hash');
select t_ok(exists (select 1 from account_devices where user_id = :'stu'), '… which is kept for the account');
select t_as(:'tut'); set role authenticated;
select t_ok(not (my_invite() ? 'code'), 'a tutor gets no invite code');
reset role; select t_as(:'f1'); set role authenticated;
select t_err('select * from invite_codes', 'permission denied', 'nobody reads the codes table directly');
select t_err('select * from account_devices', 'permission denied', '… nor the phones table');

\echo '--- 4. the friend types the code at sign-up'
select t_err('select redeem_invite_code(''ZZZZZZ'', ''dev-friend-1'')', 'This invite code is not valid', 'a wrong code is refused');
select t_ok((redeem_invite_code(lower(substr(:'code', 1, 3)) || ' ' || substr(:'code', 4), 'dev-friend-phone-1')->>'discount')::boolean,
  'the right code (small letters and a space are fine) gives the discount');
select t_err(format('select redeem_invite_code(%L, %L)', :'code', 'dev-friend-phone-1'), 'You already used an invite code', 'one code per account');
select t_ok(my_invite() ? 'my_discount' and (my_invite()->'my_discount'->>'pct')::numeric = 0.20, 'the friend sees the discount waiting for the first lesson');
reset role; select t_as(:'fa'); set role authenticated;
select my_invite()->>'code' as fa_code \gset
select t_err(format('select redeem_invite_code(%L, %L)', :'fa_code', 'dev-fa-phone-1'), 'This is your own invite code', 'nobody uses their own code');
reset role; select t_as(:'stu'); set role authenticated;
select t_err(format('select redeem_invite_code(%L, %L)', :'fa_code', 'dev-inviter-phone-1'), 'An invite code can only be added to a new account',
  'an account with lessons (or older than 7 days) cannot add a code later');
reset role; select t_as(:'tut'); set role authenticated;
select t_err(format('select redeem_invite_code(%L, %L)', :'code', 'dev-tut-1'), 'Invite codes are for students and parents', 'a tutor cannot use a code');

\echo '--- 4. abuse limits: the inviter''s phone, a second account on one phone'
reset role; select t_as(:'f2'); set role authenticated;
select t_ok(not (redeem_invite_code(:'code', 'dev-inviter-phone-1')->>'discount')::boolean, 'a new account on the inviter''s own phone gets no discount');
reset role;
select t_ok((select status = 'no_discount' and flags @> '{inviter_phone}' from invite_redemptions where friend_id = :'f2'), '… flagged "inviter_phone"');
select t_as(:'f3'); set role authenticated;
select t_ok((redeem_invite_code(:'code', 'dev-friend-phone-1')->>'reason') = 'phone', 'a second account on the friend''s phone gets no discount either');
reset role;
select t_ok((select flags @> '{second_account}' and not discount_ok from invite_redemptions where friend_id = :'f3'), '… flagged "second_account"');

\echo '--- 4. the discount on the first lesson (Dars pays it; the tutor''s earning stays)'
select t_as(:'f1'); set role authenticated;
select book_lesson(:'tut', :'t0'::timestamptz, 60, null, 'high', 'online', null, false, 'bank_transfer') as b1 \gset
reset role;
select (:'b1'::jsonb->>'lesson_id') as l1, (:'b1'::jsonb->>'payment_id') as p1 \gset
select t_ok((:'b1'::jsonb->>'price')::numeric = 10 and (:'b1'::jsonb->>'invite_discount')::numeric = 2 and (:'b1'::jsonb->>'amount_due')::numeric = 8,
  'a $10 lesson: 20% off, the student pays $8');
select t_ok((select price = 10 and commission = round(10 * commission_for(:'tut'), 2) and invite_discount = 2 from lessons where id = :'l1'),
  'the lesson keeps its full price and commission; the discount is kept apart');
select t_ok((select amount = 8 from payments where id = :'p1'), 'the payment asks for $8');
select t_ok((select status = 'discounted' and lesson_id = :'l1' and discount = 2 from invite_redemptions where friend_id = :'f1'), 'the code is marked used for that lesson');
select t_as(:'f1'); set role authenticated;
select t_ok(not (my_invite() ? 'my_discount'), 'while that booking stands the discount is not offered again');
select book_lesson(:'tut', :'t0'::timestamptz + interval '3 hours', 60, null, 'high', 'online', null, false, 'bank_transfer') as b2 \gset
reset role;
select t_ok((:'b2'::jsonb->>'invite_discount')::numeric = 0 and (:'b2'::jsonb->>'amount_due')::numeric = 10, 'a second booking pays the full price');
select t_as(:'f1'); set role authenticated;
select cancel_lesson((:'b2'::jsonb->>'lesson_id')::uuid);
reset role;

\echo '--- 4. the maximum in pounds'
update app_settings set value = '10000' where key = 'invite_max_syp';
select t_ok(invite_discount_for(:'f1', 10) = 0, 'f1''s discount is taken (one booking at a time)');
select t_ok(invite_discount_for(:'f5', 10) = 0, 'no code typed = no discount');
select t_as(:'f5'); set role authenticated;
select redeem_invite_code(:'code', 'dev-friend-phone-5');
reset role;
select t_ok(invite_discount_for(:'f5', 10) = 1, 'at 10,000 pounds and 10,000 pounds a dollar the discount stops at $1');
update app_settings set value = '0' where key = 'usd_to_syp';
select t_ok(invite_discount_for(:'f5', 10) = 0, 'with no pound rate set there is no discount (the maximum is in pounds)');
update app_settings set value = '10000' where key = 'usd_to_syp';
update app_settings set value = '25000' where key = 'invite_max_syp';

\echo '--- 4. the reward after the delivered, paid first lesson'
select wallet_balance(:'stu') as stu_before \gset
select t_as(:'admin'); set role authenticated;
select confirm_payment(:'p1');
reset role;
update lessons set starts_at = now() - interval '2 hours' where id = :'l1';
select t_as(:'tut'); set role authenticated;
select mark_lesson_delivered(:'l1');
reset role;
select t_ok((select amount = 10 - round(10 * commission_for(:'tut'), 2) from wallet_transactions where lesson_id = :'l1' and kind = 'earning'),
  'the tutor earns price − commission, as without the discount');
select t_ok(wallet_balance(:'stu') = :'stu_before'::numeric + 2, 'the inviter gets $2, the same as the friend''s discount');
select t_ok((select status = 'rewarded' and reward = 2 from invite_redemptions where friend_id = :'f1'), 'the code is marked rewarded');
select t_ok(exists (select 1 from notifications where user_id = :'stu' and data->>'type' = 'invite_reward' and data ? 'body_ar'), 'the inviter gets a notice (Arabic too)');
select t_ok(not exists (select 1 from wallet_transactions where user_id = :'stu' and kind = 'referral' and lesson_id is not null),
  'the inviter''s wallet line does not point at the friend''s lesson');
select t_as(:'stu'); set role authenticated;
select t_ok((my_invite()->>'rewarded_this_month')::int = 1 and (my_invite()->>'invited')::int >= 4, 'the Account box counts it');
reset role;
-- the same lesson delivered twice (e.g. a retried job) pays nothing more
update lessons set status = 'confirmed' where id = :'l1';
update lessons set status = 'delivered' where id = :'l1';
select t_ok(wallet_balance(:'stu') = :'stu_before'::numeric + 2, 'the reward is paid once');
select t_as(:'f1'); set role authenticated;
select t_ok(not (my_invite() ? 'my_discount'), 'after the first lesson the friend has no discount left');
select book_lesson(:'tut', :'t0'::timestamptz + interval '6 hours', 60, null, 'high', 'online', null, false, 'bank_transfer') as b3 \gset
reset role;
select t_ok((:'b3'::jsonb->>'invite_discount')::numeric = 0, '… and the next booking is full price');
select t_as(:'f1'); set role authenticated; select cancel_lesson((:'b3'::jsonb->>'lesson_id')::uuid); reset role;

\echo '--- 4. refunds return only what the student paid, and take the reward back'
select t_as(:'admin'); set role authenticated;
select t_ok((admin_lesson_refund_preview(:'l1')->>'amount')::numeric = 8, 'the refund preview shows $8, not the $10 price');
select t_ok(admin_refund_lesson(:'l1', 'test') = 8, 'the refund gives back the $8 paid');
reset role;
select t_ok(wallet_balance(:'stu') = :'stu_before'::numeric, 'the inviter''s $2 reward is taken back');
select t_ok((select status = 'reversed' from invite_redemptions where friend_id = :'f1'), 'the code shows "reversed"');
select t_ok(invite_discount_for(:'f1', 10) = 2, 'the refunded lesson frees the discount again (Dars lost nothing on it)');

\echo '--- 4. paid from the balance'
select t_set_balance(:'f1', 50);
select t_as(:'f1'); set role authenticated;
select book_lesson(:'tut', :'t0'::timestamptz + interval '9 hours', 60, null, 'high', 'online', null, true, 'bank_transfer') as b4 \gset
reset role;
select t_ok((:'b4'::jsonb->>'wallet_used')::numeric = 8 and (:'b4'::jsonb->>'status') = 'confirmed' and wallet_balance(:'f1') = 42,
  'with enough balance the discounted lesson takes $8 from it and is confirmed');
select (:'b4'::jsonb->>'lesson_id') as l4 \gset
select t_as(:'f1'); set role authenticated;
select (cancel_lesson(:'l4')->>'refunded')::numeric as back \gset
reset role;
select t_ok(:'back'::numeric = 8 and wallet_balance(:'f1') = 50, 'cancelled in time: the $8 paid comes back, nothing more');
select t_ok((select status = 'waiting' from invite_redemptions where friend_id = :'f1'), '… and the code waits for the next booking');

\echo '--- 4. the monthly cap and a shared receipt stop the reward'
update app_settings set value = '0' where key = 'invite_monthly_cap';
select t_as(:'f5'); set role authenticated;
select book_lesson(:'tut', :'t0'::timestamptz + interval '12 hours', 60, null, 'high', 'online', null, false, 'bank_transfer') as b5 \gset
reset role;
select (:'b5'::jsonb->>'lesson_id') as l5, (:'b5'::jsonb->>'payment_id') as p5 \gset
select t_as(:'admin'); set role authenticated; select confirm_payment(:'p5'); reset role;
update lessons set starts_at = now() - interval '5 hours' where id = :'l5';
select wallet_balance(:'stu') as stu_b \gset
select t_as(:'tut'); set role authenticated; select mark_lesson_delivered(:'l5'); reset role;
select t_ok(wallet_balance(:'stu') = :'stu_b'::numeric, 'monthly cap reached: no reward');
select t_ok((select status = 'no_reward' and flags @> '{monthly_cap}' from invite_redemptions where friend_id = :'f5'), '… flagged "monthly_cap"');
update app_settings set value = '5' where key = 'invite_monthly_cap';

select t_as(:'f6'); set role authenticated;
select redeem_invite_code(:'code', 'dev-friend-phone-6');
select book_lesson(:'tut', :'t0'::timestamptz + interval '15 hours', 60, null, 'high', 'online', null, false, 'bank_transfer') as b6 \gset
reset role;
select (:'b6'::jsonb->>'lesson_id') as l6, (:'b6'::jsonb->>'payment_id') as p6 \gset
select gen_random_uuid() as r6, gen_random_uuid() as rs \gset
-- the friend uploads the same picture the inviter used for a top-up
insert into payments (user_id, amount, method, status, purpose, receipt_url)
values (:'stu', 5, 'bank_transfer', 'paid', 'top_up', 'receipts/' || :'stu' || '/' || :'rs' || '.jpg');
insert into storage.objects (bucket_id, name, metadata) values
  ('receipts', :'stu' || '/' || :'rs' || '.jpg', '{"eTag":"\"abc123\""}'),
  ('receipts', :'f6' || '/' || :'r6' || '.jpg', '{"eTag":"\"abc123\""}');
select t_as(:'f6'); set role authenticated;
select submit_bank_receipt(:'p6', 'receipts/' || :'f6' || '/' || :'r6' || '.jpg', null);
reset role;
select t_as(:'admin'); set role authenticated; select confirm_payment(:'p6'); reset role;
update lessons set starts_at = now() - interval '8 hours' where id = :'l6';
select wallet_balance(:'stu') as stu_b \gset
select t_as(:'tut'); set role authenticated; select mark_lesson_delivered(:'l6'); reset role;
select t_ok(wallet_balance(:'stu') = :'stu_b'::numeric, 'the same receipt picture on both accounts: no reward');
select t_ok((select status = 'no_reward' and flags @> '{shared_receipt}' from invite_redemptions where friend_id = :'f6'), '… flagged "shared_receipt"');

\echo '--- 4. no discount for flagged accounts, packages or when switched off'
select t_as(:'f2'); set role authenticated;
select t_ok((book_lesson(:'tut', :'t0'::timestamptz + interval '18 hours', 60, null, 'high', 'online', null, false, 'bank_transfer')->>'invite_discount')::numeric = 0,
  'the account on the inviter''s phone books at full price');
reset role;
select t_as(:'f4'); set role authenticated;
select redeem_invite_code(:'code', 'dev-friend-phone-4');
reset role;
select t_ok(invite_discount_for(:'f4', 10) = 2, 'a parent can use a code too (the discount goes to the account that pays)');
update app_settings set value = 'false' where key = 'invite_enabled';
select t_ok(invite_discount_for(:'f4', 10) = 0, 'switched off: no discount on new bookings');
update app_settings set value = 'true' where key = 'invite_enabled';

\echo '--- 4. Admin → Invites'
select t_as(:'admin'); set role authenticated;
select t_ok(jsonb_array_length(admin_invite_redemptions()) >= 6, 'the admin sees every code used');
select t_ok((select bool_or(x->'flags' ? 'second_account') and bool_or(x->'flags' ? 'shared_receipt') and bool_or(x->>'status' = 'rewarded' or x->>'status' = 'waiting')
             from jsonb_array_elements(admin_invite_redemptions()) x), '… with the flags and what happened');
select t_ok((select (x->>'same_phone_accounts')::int >= 1 from jsonb_array_elements(admin_invite_redemptions()) x where x->>'friend_id' = :'f3'),
  '… and how many other accounts used the same phone');
reset role; select t_as(:'stu'); set role authenticated;
select t_err('select admin_invite_redemptions()', 'admin', 'only an admin sees the list');
reset role;
select set_config('request.jwt.claims', '', false); set role anon;
select t_err('select my_invite()', 'permission denied', 'signed-out visitors cannot call my_invite');
reset role;

\echo '--- 5. weekly parent report'
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'kid', :'par', 'TESTWK1', 'approved', now())
on conflict (student_id) do update set parent_id = excluded.parent_id, status = 'approved';
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'kid2', :'par2', 'TESTWK2', 'approved', now())
on conflict (student_id) do update set parent_id = excluded.parent_id, status = 'approved';
insert into child_profiles (id, parent_id, full_name, level_id) values ('00000000-0000-0000-0000-00000020e9e9', :'par', 'Little One', 'high')
on conflict (id) do nothing;
select now() as wnow \gset
-- kid: a delivered lesson with a summary (attended), a missed one, one coming; one homework answered, one late
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id, summary)
values (:'kid', :'tut', :'wnow'::timestamptz - interval '3 days', 60, 'delivered', 10, 'math', 'Good work on fractions') returning id as wl1 \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id)
values (:'kid', :'tut', :'wnow'::timestamptz - interval '2 days', 60, 'no_show', 10, 'math') returning id as wl2 \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id)
values (:'kid', :'tut', :'wnow'::timestamptz + interval '2 days', 60, 'confirmed', 10, 'math') returning id as wl3 \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id)
values (:'kid', :'tut', :'wnow'::timestamptz - interval '10 days', 60, 'delivered', 10, 'math');
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id)
values (:'kid', :'tut', :'wnow'::timestamptz + interval '1 day', 60, 'cancelled', 10, 'math');
insert into lesson_attendance (lesson_id, user_id, event, at) values
  (:'wl1', :'kid', 'join', :'wnow'::timestamptz - interval '3 days'),
  (:'wl1', :'kid', 'leave', :'wnow'::timestamptz - interval '3 days' + interval '50 minutes');
insert into homework (tutor_id, student_id, title, due_at, answered_at, created_at)
values (:'tut', :'kid', 'Fractions sheet', :'wnow'::timestamptz - interval '1 day', :'wnow'::timestamptz - interval '2 days', :'wnow'::timestamptz - interval '4 days');
insert into homework (tutor_id, student_id, title, due_at, created_at)
values (:'tut', :'kid', 'Read chapter 2', :'wnow'::timestamptz - interval '1 day', :'wnow'::timestamptz - interval '3 days');
-- the child the parent books for (lessons on the parent's account with child_id)
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id, child_id, child_name)
values (:'par', :'tut', :'wnow'::timestamptz + interval '3 days', 60, 'confirmed', 10, 'physics', '00000000-0000-0000-0000-00000020e9e9', 'Little One');
-- parent two switched the report off
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, subject_id)
values (:'kid2', :'tut', :'wnow'::timestamptz - interval '1 day', 60, 'delivered', 10, 'math');
select t_as(:'par2'); set role authenticated;
select t_ok(my_weekly_report_pref(), 'the "Weekly report" switch starts on');
select set_weekly_report_pref(false);
select t_ok(not my_weekly_report_pref(), 'a parent can switch it off');
reset role;
select t_ok(build_weekly_parent_reports(:'wnow'::timestamptz) >= 1, 'Friday''s job makes the reports');
select t_ok(build_weekly_parent_reports(:'wnow'::timestamptz) = 0, 'run again the same day it adds nothing');
select t_ok(not exists (select 1 from weekly_reports where parent_id = :'par2'), 'no report for the parent who switched it off');
select id as rep from weekly_reports where parent_id = :'par' \gset
select t_ok(exists (select 1 from notifications where user_id = :'par' and data->>'type' = 'weekly_report' and data->>'report_id' = :'rep'
                    and data ? 'title_ar' and data ? 'body_ar'), 'the parent gets an in-app notice + push that opens the report');
select t_as(:'par'); set role authenticated;
select weekly_report(:'rep') as rd \gset
reset role;
select t_ok(jsonb_array_length(:'rd'::jsonb->'children') = 2, 'one part for the linked child and one for the child the parent books for');
select t_ok((select jsonb_array_length(c->'past') = 2 and jsonb_array_length(c->'next') = 1 and (c->>'lessons_done')::int = 2 and (c->>'attended')::int = 1
             from jsonb_array_elements(:'rd'::jsonb->'children') c where c->>'name' = 'Kid One'),
  'Kid One: 2 lessons in the last 7 days (1 attended, 1 missed), 1 coming; older and cancelled lessons are left out');
select t_ok((select bool_or(p->>'summary' = 'Good work on fractions' and (p->>'attended')::boolean) and bool_or(p->>'status' = 'no_show' and not (p->>'attended')::boolean)
             from jsonb_array_elements(:'rd'::jsonb->'children') c, jsonb_array_elements(c->'past') p where c->>'name' = 'Kid One'),
  '… with the tutor''s summary and attendance per lesson');
select t_ok((select string_agg(h->>'status', ',' order by h->>'title') = 'answered,late'
             from jsonb_array_elements(:'rd'::jsonb->'children') c, jsonb_array_elements(c->'homework') h where c->>'name' = 'Kid One'),
  '… and homework status (answered / late)');
select t_ok((select jsonb_array_length(c->'next') = 1 from jsonb_array_elements(:'rd'::jsonb->'children') c where c->>'name' = 'Little One'),
  'Little One: the coming lesson the parent booked');
select t_ok((select read_at is not null from weekly_reports where id = :'rep'), 'opening the report marks it read');
select t_as(:'par'); set role authenticated;
select t_ok(jsonb_array_length(my_weekly_reports()) = 1 and (my_weekly_reports()->0->>'read')::boolean, 'the report screen lists it');
reset role; select t_as(:'kid'); set role authenticated;
select t_err(format('select weekly_report(%L)', :'rep'), 'Report not found', 'nobody else opens the parent''s report');
select t_ok(jsonb_array_length(my_weekly_reports()) = 0, '… or sees it in a list');
select t_err('select * from weekly_reports', 'permission denied', 'the reports table is not readable directly');
reset role;
select t_ok(build_weekly_parent_reports(:'wnow'::timestamptz + interval '7 days') >= 1, 'next Friday''s job runs');
select t_ok((select count(*) = 2 from weekly_reports where parent_id = :'par'), '… and makes a new report');
select t_ok(position('0 15 * * 5' in pg_get_functiondef('build_weekly_parent_reports(timestamptz)'::regprocedure)) = 0, 'the schedule lives in pg_cron, not in the function');
\echo 'invite code + weekly report checks passed'
