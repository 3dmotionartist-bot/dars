-- Batch 3-fix2: exact pounds for top-ups, one price rule (level_price, tutor_prices).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set tut   '00000000-0000-0000-0000-0000000000c1'

\echo '--- Batch 3-fix2 (1) 10,000 pounds stay 10,000'
reset role;
select t_set_balance(:'stu', 0);
select t_as(:'admin'); set role authenticated;
select count(*) as x from (select admin_wallet_adjust(:'stu', round(10000 / 150.0, 6), 'test: +10,000 SYP')) a \gset
reset role;
select t_ok(round(round(wallet_balance(:'stu') * 150, 2)) = 10000, 'admin +10,000 SYP → balance 10,000 SYP (was 10,001)');
select t_ok((select round(round(amount * 150, 2)) from wallet_transactions where user_id = :'stu' and note = 'test: +10,000 SYP') = 10000,
  'the history line is +10,000 SYP');
select t_as(:'admin'); set role authenticated;
select count(*) as x from (select admin_wallet_adjust(:'stu', -round(10000 / 150.0, 6), 'test: -10,000 SYP')) a \gset
reset role;
select t_ok(round(round(wallet_balance(:'stu') * 150, 2)) = 0 and (select round(round(amount * 150, 2)) from wallet_transactions
  where user_id = :'stu' and note = 'test: -10,000 SYP') = -10000, '… and −10,000 SYP takes exactly 10,000 off (history −10,000)');

-- top-up asked and confirmed in pounds
select admin_set_setting('pay_to_sham_cash', '"0944 000 111"') is null as x \gset
select t_as(:'stu'); set role authenticated;
select (request_top_up(round(10000 / 150.0, 6), 'sham_cash') ->> 'payment_id') as pay \gset
reset role;
select t_ok((select round(round(amount * 150, 2)) from payments where id = :'pay') = 10000, 'a top-up of 10,000 SYP is asked as 10,000 SYP (6 decimals accepted)');
select t_as(:'admin'); set role authenticated;
select count(*) as x from (select confirm_payment(:'pay', null, null, round(9000 / 150.0, 6))) a \gset
reset role;
select t_ok((select round(round(amount * 150, 2)) from wallet_transactions where payment_id = :'pay') = 9000,
  'the admin confirms the 9,000 SYP that arrived: exactly 9,000 SYP added');
select t_ok((select body from notifications where user_id = :'stu' and data ->> 'payment_id' = :'pay' order by id desc limit 1) like '60.00 was added%',
  'the notice shows dollars to the cent (60.00), not 6 decimals');
select t_set_balance(:'stu', 0);

\echo '--- Batch 3-fix2 (5) one price rule'
reset role;
delete from tutor_level_prices where tutor_id = :'tut';
update tutor_profiles set hourly_price = 20 where user_id = :'tut';
insert into tutor_level_prices (tutor_id, level_id, price) values (:'tut', 'middle', 16), (:'tut', 'high', 20);
update profiles set level_id = 'middle' where id = :'stu';
select t_as(:'stu'); set role authenticated;
select t_ok((select level_price from search_tutors() where id = :'tut') = 16, 'the list shows the price at my level (16, as booking charges), not the base 20');
select t_ok((select level_price from search_tutors() where id = :'tut') = (price_quote(:'tut') ->> 'hourly')::numeric,
  'list price = booking quote');
select t_ok((select level_price from search_tutors(p_level => 'high') where id = :'tut') = 16, 'my own level counts even when another level is filtered');
select t_ok(tutor_prices(:'tut') = '[{"level": "middle", "hourly": 16.00}, {"level": "high", "hourly": 20.00}]'::jsonb,
  'tutor_prices lists the levels he teaches with their prices');
reset role;
select set_config('request.jwt.claims', '{"role":"anon"}', false) is null as x \gset
set role anon;
select t_ok((select level_price from search_tutors() where id = :'tut') = 20, 'a visitor sees the high-school price');
select t_ok((select level_price from search_tutors(p_level => 'middle') where id = :'tut') = 16, '… or the level he chose');
reset role;
delete from tutor_level_prices where tutor_id = :'tut';
select t_ok(jsonb_array_length(tutor_prices(:'tut')) = (select count(*) from study_levels), 'no level prices: every level, priced by its factor');
update profiles set level_id = null where id = :'stu';
