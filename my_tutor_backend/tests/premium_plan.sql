-- Feature 9 (22 Dec 2026): the premium tutor plan, built switched off, with three separate switches.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set p1    '00000000-0000-0000-0000-00000022c9a1'
\set p2    '00000000-0000-0000-0000-00000022c9a2'
\set p3    '00000000-0000-0000-0000-00000022c9a3'
\set p4    '00000000-0000-0000-0000-00000022c9a4'

-- other test files re-run older migrations (search, commission, teaching items, AI); put this round's back first.
\ir ../supabase/migrations/20261222000057_premium_plan.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'admin', :'stu');
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'p1', 'p1@test.dars', null, '{"full_name":"Premtest Alpha","role":"tutor"}'),
  (:'p2', 'p2@test.dars', null, '{"full_name":"Premtest Beta","role":"tutor"}'),
  (:'p3', 'p3@test.dars', null, '{"full_name":"Premtest Gamma","role":"tutor"}'),
  (:'p4', 'p4@test.dars', null, '{"full_name":"Premtest Pending","role":"tutor"}');
update profiles set status = 'active' where id in (:'p1', :'p2', :'p3', :'p4');
alter table tutor_profiles disable trigger user;
update tutor_profiles set verification = 'approved', verified_at = now() - interval '90 days', hourly_price = 15,
       available_now = false, rating_avg = 4.8, rating_count = 5 where user_id = :'p1';
update tutor_profiles set verification = 'approved', verified_at = now() - interval '90 days', hourly_price = 12,
       available_now = false, rating_avg = 4.9, rating_count = 5 where user_id = :'p2';
update tutor_profiles set verification = 'approved', verified_at = now() - interval '90 days', hourly_price = 10,
       available_now = false, rating_avg = 3.9, rating_count = 9 where user_id = :'p3';
alter table tutor_profiles enable trigger user;
insert into tutor_subjects values (:'p1', 'math'), (:'p2', 'math'), (:'p3', 'math') on conflict do nothing;
delete from premium_charges; delete from premium_subscriptions; delete from premium_views;
insert into wallet_transactions (user_id, amount, kind, note) values (:'p1', 12, 'top_up', 'test'), (:'p3', 20, 'top_up', 'test');

\echo '--- Premium plan: after the migration everything is off'
select t_ok(not premium_flag('premium_enabled') and not premium_flag('premium_search_lift_enabled')
            and not premium_flag('premium_wallet_charges_enabled'), 'the three switches (whole plan, search lift, wallet charges) start off');
select t_ok(premium_price() = 5 and premium_period_days() = 30 and premium_grace_days() = 3, 'placeholder price $5 for 30 days, 3 grace days');
select t_ok(exists (select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid where t.typname = 'wallet_kind' and e.enumlabel = 'premium'),
  'the wallet has its own line kind for the plan');

\echo '--- Premium plan: who may call what'
select t_as(:'p1'); set role authenticated;
select t_err($$select * from premium_subscriptions$$, 'permission denied', 'a tutor cannot read the plans table');
select t_err($$select * from premium_charges$$, 'permission denied', '… nor the charges');
select t_err($$select premium_renew_all()$$, 'permission denied', '… nor run the renewal job');
select t_err($$select premium_charge_locked(auth.uid(), now(), now())$$, 'permission denied', '… nor charge directly');
select t_err($$select admin_premium_list()$$, 'Admins only', '… nor read the dashboard list');
select t_err(format($$select admin_premium_grant(%L, 30)$$, :'p1'), 'Admins only', '… nor give themself days');
select t_err($$select admin_premium_refund(1)$$, 'Admins only', '… nor refund');
select t_ok(premium_info()->>'enabled' = 'false', 'off: the tutor''s app hides the plan');
select t_err($$select premium_subscribe(5)$$, 'not available', 'off: switching it on is refused');
reset role;
set role anon; select set_config('request.jwt.claims', '', false);
select t_ok(premium_tutor_ids() = '[]'::jsonb, 'anyone may read the badge list, which is empty while off');
select t_err($$select premium_info()$$, 'permission denied', 'a visitor without an account cannot read plan details');
reset role;

-- baseline search order with the plan off (all tutors, and the three test tutors)
set role anon; select set_config('request.jwt.claims', '', false);
select coalesce(string_agg(id::text, ',' order by ord), '') as base_all from (select id, row_number() over () as ord from search_tutors(p_limit => 50)) x \gset
select coalesce(string_agg(full_name, ',' order by ord), '') as base3 from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest')) x \gset
reset role;
select t_ok(:'base3' = 'Premtest Beta,Premtest Alpha,Premtest Gamma', 'off: usual order (rating first): Beta 4.9, Alpha 4.8, Gamma 3.9');

\echo '--- Premium plan: on, but wallet charges paused'
update app_settings set value = 'true'::jsonb where key = 'premium_enabled';
select t_as(:'p1'); set role authenticated;
select t_ok(premium_info()->>'enabled' = 'true' and premium_info()->>'charges_on' = 'false' and premium_info()->>'status' = 'none'
            and (premium_info()->>'price_usd')::numeric = 5 and (premium_info()->>'balance_usd')::numeric = 12,
  'on: the tutor sees the price ($5), their balance ($12), and that sign-up is paused');
select t_err($$select premium_subscribe(5)$$, 'paused', 'wallet charges off: nothing can be charged, sign-up is refused');
reset role;
select t_ok((select count(*) from wallet_transactions where user_id = :'p1' and kind = 'premium') = 0, '… and nothing was taken');
select t_as(:'p4'); set role authenticated;
select t_ok(premium_info()->>'can_join' = 'false', 'a tutor who is not approved yet cannot join');
reset role;

\echo '--- Premium plan: charges on, the tutor switches it on'
update app_settings set value = 'true'::jsonb where key = 'premium_wallet_charges_enabled';
select t_as(:'p4'); set role authenticated;
select t_err($$select premium_subscribe(5)$$, 'approved tutors', 'not approved: refused');
reset role;
select t_as(:'p1'); set role authenticated;
select t_err($$select premium_subscribe(4)$$, 'price has changed', 'the tutor must have seen the current price');
select t_err($$select premium_subscribe(null)$$, 'price has changed', '… a missing price is refused too');
select premium_subscribe(5) as sub1 \gset
reset role;
select t_ok((:'sub1'::jsonb)->>'premium' = 'true' and (:'sub1'::jsonb)->>'status' = 'active' and (:'sub1'::jsonb)->>'auto_renew' = 'true',
  'charged: the plan is on, renewing every month');
select t_ok(wallet_balance(:'p1') = 7 and (select count(*) = 1 and sum(amount) = -5 and min(note) = 'Premium plan' from wallet_transactions where user_id = :'p1' and kind = 'premium'),
  '$5 taken from the balance, once, as a premium wallet line');
select t_ok((select count(*) = 1 and min(amount) = 5 from premium_charges where tutor_id = :'p1'), 'one charge row');
select t_ok((select current_period_end between now() + interval '29 days 23 hours' and now() + interval '30 days 1 minute' from premium_subscriptions where tutor_id = :'p1'),
  'the plan runs 30 days from now');
select t_as(:'p1'); set role authenticated;
select t_err($$select premium_subscribe(5)$$, 'already on', 'switching it on twice is refused (no second charge)');
reset role;
select t_ok(premium_charge_locked(:'p1', now(), now()) in ('already'), 'a second charge the same day is refused by the charging function');
select t_err(format($$insert into premium_charges (tutor_id, amount, period_start, period_end, charge_day) values (%L, 5, now() + interval '1 hour', now() + interval '2 days', (now() at time zone 'Asia/Damascus')::date)$$, :'p1'),
  'premium_charges_one_a_day', '… and by the database itself (one charge per tutor per day)');
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charged')::int = 0 and wallet_balance(:'p1') = 7, 'the daily job does not charge a plan that is not due');
select t_ok(premium_tutor_ids() @> jsonb_build_array(:'p1'::text) and tutor_is_premium(:'p1'), 'the tutor now has the badge');

\echo '--- Premium plan: monthly renewal'
-- move the plan and its charge one month back (as if a month passed)
update premium_subscriptions set current_period_start = current_period_start - interval '31 days', current_period_end = current_period_end - interval '31 days' where tutor_id = :'p1';
update premium_charges set charge_day = charge_day - 31, period_start = period_start - interval '31 days', period_end = period_end - interval '31 days', created_at = created_at - interval '31 days' where tutor_id = :'p1';
select current_period_end as old_end from premium_subscriptions where tutor_id = :'p1' \gset
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charged')::int = 1 and wallet_balance(:'p1') = 2, 'the job renews: another $5 taken');
select t_ok((select current_period_start = :'old_end'::timestamptz and current_period_end = :'old_end'::timestamptz + interval '30 days' from premium_subscriptions where tutor_id = :'p1'),
  'the new month starts where the last one ended (no gap, no lost days)');
select t_ok((select count(*) from notifications where user_id = :'p1' and data->>'type' = 'premium' and data->>'title_ar' = 'تجدّد اشتراكك المميز') = 1,
  'the tutor is told in Arabic that the plan was renewed');
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charged')::int = 0 and wallet_balance(:'p1') = 2, 'running the job again the same day charges nothing');

\echo '--- Premium plan: never twice in one day'
update premium_subscriptions set current_period_end = now() - interval '1 hour' where tutor_id = :'p1';
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charged')::int = 0 and wallet_balance(:'p1') = 2
            and (select status = 'active' from premium_subscriptions where tutor_id = :'p1'),
  'a plan due again on a day it was already charged: not charged, nothing else changes');
update premium_charges set charge_day = charge_day - 50 where tutor_id = :'p1';   -- as if the charges were on earlier days

\echo '--- Premium plan: short balance, grace days, top-up'
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'grace')::int = 1 and wallet_balance(:'p1') = 2, 'balance $2 is short: nothing taken, grace days start');
select t_ok((select status = 'grace' and grace_until = current_period_end + interval '3 days' from premium_subscriptions where tutor_id = :'p1')
            and tutor_is_premium(:'p1'), '… 3 days of grace, and the badge stays during them');
select t_ok((select count(*) from notifications where user_id = :'p1' and data->>'title_ar' = 'اشحن رصيدك لتحافظ على اشتراكك المميز') = 1,
  'the tutor is asked to top up');
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'grace')::int = 0 and (select count(*) from notifications where user_id = :'p1' and data->>'title_ar' = 'اشحن رصيدك لتحافظ على اشتراكك المميز') = 1,
  'the next run during grace does not ask again');
insert into wallet_transactions (user_id, amount, kind, note) values (:'p1', 10, 'top_up', 'test');
select current_period_end as g_end from premium_subscriptions where tutor_id = :'p1' \gset
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charged')::int = 1 and wallet_balance(:'p1') = 7
            and (select status = 'active' and grace_until is null and current_period_start = :'g_end'::timestamptz from premium_subscriptions where tutor_id = :'p1'),
  'after a top-up the job renews in grace: $5 taken, the plan is active again from where it ended');

\echo '--- Premium plan: held earnings are never taken'
update app_settings set value = '48'::jsonb where key = 'earnings_hold_hours';
insert into wallet_transactions (user_id, amount, kind, note) values (:'p1', -7, 'adjustment', 'test: empty the balance');
insert into wallet_transactions (user_id, amount, kind, lesson_id, note)
  select :'p1', 20, 'earning', id, 'test: new earning, still held' from lessons where status = 'delivered' limit 1;
select t_ok(wallet_balance(:'p1') = 0 and held_earnings(:'p1') = 20, 'the tutor has $20 of earnings still held, $0 available');
update premium_subscriptions set current_period_end = now() - interval '1 hour' where tutor_id = :'p1';
update premium_charges set charge_day = charge_day - 50 where tutor_id = :'p1';   -- as if the charges were on earlier days
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'grace')::int = 1 and wallet_balance(:'p1') = 0 and held_earnings(:'p1') = 20,
  'renewal does not touch held earnings: grace instead');

\echo '--- Premium plan: grace ends'
update premium_subscriptions set grace_until = now() - interval '1 minute' where tutor_id = :'p1';
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'ended')::int = 1
            and (select status = 'expired' and not auto_renew and ended_reason = 'short_balance' from premium_subscriptions where tutor_id = :'p1')
            and not tutor_is_premium(:'p1') and not premium_tutor_ids() @> jsonb_build_array(:'p1'::text),
  'grace over and still short: the plan ends, the badge goes');
select t_ok((select count(*) from notifications where user_id = :'p1' and data->>'title_ar' = 'انتهى اشتراكك المميز') = 1, 'the tutor is told it ended');
update app_settings set value = '0'::jsonb where key = 'earnings_hold_hours';
delete from wallet_transactions where user_id = :'p1' and note = 'test: new earning, still held';

\echo '--- Premium plan: the tutor stops renewal'
insert into wallet_transactions (user_id, amount, kind, note) values (:'p1', 6, 'top_up', 'test');
update premium_charges set charge_day = charge_day - 50 where tutor_id = :'p1';   -- as if the charges were on earlier days
select t_as(:'p1'); set role authenticated;
select premium_subscribe(5) as sub2 \gset
select premium_cancel() as can1 \gset
reset role;
select t_ok((:'sub2'::jsonb)->>'premium' = 'true' and wallet_balance(:'p1') = 1, 'an ended plan can be switched on again ($5 taken)');
select t_ok((:'can1'::jsonb)->>'auto_renew' = 'false' and (:'can1'::jsonb)->>'premium' = 'true', 'stopped: no more renewals, the paid days stay');
update premium_subscriptions set current_period_end = now() - interval '1 hour' where tutor_id = :'p1';
update premium_charges set charge_day = charge_day - 50 where tutor_id = :'p1';   -- as if the charges were on earlier days
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'ended')::int = 1 and wallet_balance(:'p1') = 1
            and (select status = 'expired' from premium_subscriptions where tutor_id = :'p1'), 'at the end of the paid days it ends, nothing taken');

\echo '--- Premium plan: wallet charges switch'
select t_as(:'p3'); set role authenticated;
select premium_subscribe(5) as sub3 \gset
reset role;
select t_ok((:'sub3'::jsonb)->>'premium' = 'true' and wallet_balance(:'p3') = 15, 'a second tutor joins ($5 taken)');
update app_settings set value = 'false'::jsonb where key = 'premium_wallet_charges_enabled';
update premium_subscriptions set current_period_end = now() - interval '1 hour' where tutor_id = :'p3';
update premium_charges set charge_day = charge_day - 50 where tutor_id = :'p3';   -- as if the charges were on earlier days
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charges') = 'paused' and wallet_balance(:'p3') = 15
            and (select status = 'active' from premium_subscriptions where tutor_id = :'p3') and tutor_is_premium(:'p3'),
  'charges off: renewal is skipped, nothing taken, and the plan keeps working');
select t_as(:'p2'); set role authenticated;
select t_err($$select premium_subscribe(5)$$, 'paused', 'charges off: a new tutor cannot join');
reset role;
update app_settings set value = 'true'::jsonb where key = 'premium_wallet_charges_enabled';
select premium_renew_all() as rr \gset
select t_ok(((:'rr'::jsonb)->>'charged')::int = 1 and wallet_balance(:'p3') = 10, 'charges back on: the waiting renewal is charged once');

\echo '--- Premium plan: search lift'
update app_settings set value = 'true'::jsonb where key = 'premium_enabled';
set role anon; select set_config('request.jwt.claims', '', false);
select t_ok((select string_agg(full_name, ',' order by ord) from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest')) x) = :'base3',
  'lift switch off: the same order as with the plan off, though Gamma is premium');
select t_ok((select string_agg(id::text, ',' order by ord) from (select id, row_number() over () as ord from search_tutors(p_limit => 50)) x) = :'base_all',
  '… and the whole list is in exactly the same order');
reset role;
-- Alpha joins again (the lift needs a premium tutor with a good rating)
update premium_charges set charge_day = charge_day - 50 where tutor_id = :'p1';   -- as if the charges were on earlier days
insert into wallet_transactions (user_id, amount, kind, note) values (:'p1', 9, 'top_up', 'test');
select t_as(:'p1'); set role authenticated;
select premium_subscribe(5) is not null;
reset role;
update app_settings set value = 'true'::jsonb where key = 'premium_search_lift_enabled';
set role anon; select set_config('request.jwt.claims', '', false);
select t_ok((select string_agg(full_name, ',' order by ord) from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest')) x)
            = 'Premtest Alpha,Premtest Beta,Premtest Gamma',
  'lift on: premium Alpha (4.8) moves just above Beta (4.9); premium Gamma (3.9, under 4.5) gets no lift');
select t_ok((select string_agg(full_name, ',' order by ord) from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest', p_sort => 'price')) x)
            = 'Premtest Gamma,Premtest Beta,Premtest Alpha', 'sorting by price never changes');
select t_ok((select string_agg(full_name, ',' order by ord) from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest', p_sort => 'rating')) x)
            = 'Premtest Beta,Premtest Alpha,Premtest Gamma', 'sorting by rating never changes');
select t_ok((select count(*) from search_tutors(p_query => 'premtest', p_subject => 'physics')) = 0,
  'the lift never adds a tutor who does not match the filters');
reset role;
update app_settings set value = '6'::jsonb where key = 'premium_lift_min_reviews';
set role anon; select set_config('request.jwt.claims', '', false);
select t_ok((select string_agg(full_name, ',' order by ord) from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest')) x) = :'base3',
  'too few reviews (5 under 6): no lift');
reset role;
update app_settings set value = '3'::jsonb where key = 'premium_lift_min_reviews';
update app_settings set value = '50'::jsonb where key = 'premium_lift_points';
set role anon; select set_config('request.jwt.claims', '', false);
select t_err($$select premium_lift_points()$$, 'permission denied', 'the lift points cannot be read from the app');
reset role;
select t_ok(premium_lift_points() = 10, 'the lift is capped at 10 points whatever the setting says');
update app_settings set value = '3'::jsonb where key = 'premium_lift_points';
update app_settings set value = 'false'::jsonb where key = 'premium_search_lift_enabled';
set role anon; select set_config('request.jwt.claims', '', false);
select t_ok((select string_agg(full_name, ',' order by ord) from (select full_name, row_number() over () as ord from search_tutors(p_query => 'premtest')) x) = :'base3'
            and premium_tutor_ids() @> jsonb_build_array(:'p1'::text, :'p3'::text),
  'lift switched off again: usual order at once, and the badge stays');
reset role;

\echo '--- Premium plan: the extras'
select t_ok(teach_item_limit(:'p1') = 1000 and teach_item_limit(:'p2') = 500, 'own items: 1,000 for a premium tutor, 500 for others');
select t_ok(commission_for(:'p1') = commission_for(:'p2') or (select commission_rate from tutor_profiles where user_id = :'p1') is not null,
  'commission setting 0: no change');
update app_settings set value = '0.1'::jsonb where key = 'premium_commission_rate';
select t_ok(commission_for(:'p1') = 0.1 and commission_for(:'p2') = coalesce(setting_num('commission_rate'), 0.15), 'commission 10% set: the premium tutor pays 10%, others as before');
update app_settings set value = '0'::jsonb where key = 'premium_commission_rate';
update app_settings set value = 'true'::jsonb where key = 'ai_assistant_enabled';
select t_ok(ai_assist_access(:'p1') is null and ai_assist_access(:'p2') = 'not_chosen', 'AI assistant on: a premium tutor may use it, a tutor who is not chosen still may not');
select t_ok(ai_assist_tries_left(:'p1') = ai_assist_tries_left(:'p2') + 10 or ai_assist_tries_left(:'p1') = 30, 'a premium tutor gets 10 extra drafts a day (30)');
update app_settings set value = 'false'::jsonb where key = 'premium_ai_access';
select t_ok(ai_assist_access(:'p1') = 'not_chosen', 'premium_ai_access off: premium alone does not open the assistant');
update app_settings set value = 'true'::jsonb where key = 'premium_ai_access';
update app_settings set value = 'false'::jsonb where key = 'ai_assistant_enabled';
select t_ok(ai_assist_access(:'p1') = 'off', 'the assistant''s own switch still wins');

\echo '--- Premium plan: profile views and numbers'
select t_as(:'stu'); set role authenticated;
select premium_log_view(:'p1'); select premium_log_view(:'p1'); select premium_log_view(:'p2');
reset role;
select t_as(:'p1'); set role authenticated;
select premium_log_view(:'p1');
select t_ok((premium_info()->'stats'->>'views_30d')::int = 1 and premium_info()->'stats' ? 'bookings_30d',
  'one view a day per student, the tutor''s own visits do not count; bookings of 30 days shown');
reset role;
select t_ok((select count(*) from premium_views where tutor_id = :'p2') = 0, 'views of a tutor who is not premium are not kept');

\echo '--- Premium plan: the dashboard'
select t_as(:'admin'); set role authenticated;
select t_ok((admin_premium_list()->>'premium_now')::int = 2 and jsonb_array_length(admin_premium_list()->'tutors') = 2
            and (admin_premium_list()->>'enabled')::boolean and not (admin_premium_list()->>'search_lift')::boolean,
  'the dashboard lists the plans and the switches');
select admin_premium_grant(:'p2', 10);
reset role;
select t_ok(tutor_is_premium(:'p2') and (select granted_by = :'admin' and not auto_renew from premium_subscriptions where tutor_id = :'p2')
            and (select count(*) from premium_charges where tutor_id = :'p2') = 0, 'days given by hand: premium, no charge, no renewal');
select t_as(:'p2'); set role authenticated;
select premium_subscribe(5) as sub4 \gset
reset role;
select t_ok((:'sub4'::jsonb)->>'auto_renew' = 'true' and (select count(*) from wallet_transactions where user_id = :'p2' and kind = 'premium') = 0,
  'the tutor switches renewal on during given days: nothing is charged until they end');
select id as ch from premium_charges where tutor_id = :'p3' order by created_at desc limit 1 \gset
select t_as(:'admin'); set role authenticated;
select admin_premium_refund(:'ch', 'test refund');
select t_err(format($$select admin_premium_refund(%s)$$, :'ch'), 'already refunded', 'a charge can be refunded only once');
select t_err($$select admin_premium_grant(gen_random_uuid(), 10)$$, 'Tutor not found', 'days only for a tutor');
select t_err(format($$select admin_premium_grant(%L, 0)$$, :'p3'), '1 to 366', '… and 1 to 366 days');
reset role;
select t_ok(wallet_balance(:'p3') = 15 and (select count(*) from wallet_transactions where user_id = :'p3' and kind = 'premium' and amount = 5 and note = 'Premium plan refund') = 1
            and tutor_is_premium(:'p3'), 'refund: $5 back to the balance once; the plan keeps running unless ended too');
select id as ch2 from premium_charges where tutor_id = :'p1' order by created_at desc limit 1 \gset
select t_as(:'admin'); set role authenticated;
select admin_premium_refund(:'ch2', null, true);
select admin_premium_end(:'p3');
reset role;
select t_ok(not tutor_is_premium(:'p1') and not tutor_is_premium(:'p3'), 'refund with "end the plan", and End plan: both ended');
select t_ok((select count(*) from audit_log where action in ('premium_refund', 'premium_grant', 'premium_end')) >= 4, 'every dashboard action is in the audit log');

\echo '--- Premium plan: the whole plan switched off'
update app_settings set value = 'false'::jsonb where key = 'premium_enabled';
select t_ok(not tutor_is_premium(:'p2') and premium_tutor_ids() = '[]'::jsonb and teach_item_limit(:'p2') = 500
            and (premium_renew_all()->>'skipped') = 'off', 'whole plan off: no badge, no extras, the job does nothing');
select t_as(:'p2'); set role authenticated;
select t_ok(premium_info()->>'enabled' = 'false', '… and the tutor''s app hides it');
reset role;
update app_settings set value = 'true'::jsonb where key = 'premium_enabled';
select t_ok(tutor_is_premium(:'p2'), 'switched back on: the given days are still there');

-- leave everything as the migration does
update app_settings set value = 'false'::jsonb where key in ('premium_enabled', 'premium_search_lift_enabled', 'premium_wallet_charges_enabled');
