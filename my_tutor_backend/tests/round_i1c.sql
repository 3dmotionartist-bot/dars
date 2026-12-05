-- Round I1c: exact pounds (6 decimals) for wallet and payment amounts.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set admin '00000000-0000-0000-0000-0000000000a1'

\echo '--- I1c exact pounds'
reset role;
select t_ok((select format_type(atttypid, atttypmod) from pg_attribute where attrelid = 'wallet_transactions'::regclass and attname = 'amount') = 'numeric(14,6)'
        and (select format_type(atttypid, atttypmod) from pg_attribute where attrelid = 'payments'::regclass and attname = 'amount') = 'numeric(14,6)',
  'wallet and payment amounts keep 6 decimals');
select t_ok((select reloptions::text from pg_class where relname = 'wallet_balances') like '%security_invoker=true%'
        and (select reloptions::text from pg_class where relname = 'admin_payments') like '%security_invoker=true%'
        and (select reloptions::text from pg_class where relname = 'admin_payouts') like '%security_invoker=true%',
  'the rebuilt views still use the reader''s permissions (security_invoker)');
select t_ok(has_table_privilege('authenticated', 'wallet_balances', 'select') and has_table_privilege('authenticated', 'admin_payments', 'select'),
  'signed-in users can still read them (rows limited by the table rules)');

select t_set_balance(:'stu', 24.33);
select t_as(:'admin'); set role authenticated;
select admin_wallet_adjust(:'stu', round(500 / 150.0, 6), 'test exact pounds');
reset role;
select t_ok(wallet_balance(:'stu') = 27.663333, 'adding 500 pounds (= $3.333333) is kept: 24.33 → 27.663333');
select t_ok(round(round(wallet_balance(:'stu') * 150, 2)) = 4150, '… which is 4,150 pounds again (was 4,149 with cents)');
select t_as(:'admin'); set role authenticated;
select t_ok((select balance from wallet_balances where user_id = :'stu') = 27.663333, 'the admin Students list shows the same exact balance');
reset role;
select t_set_balance(:'stu', 0);
