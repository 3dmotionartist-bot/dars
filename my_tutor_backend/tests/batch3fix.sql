-- Batch 3-fix: wallet changes reach the open app (B.3).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\echo '--- Batch 3-fix (B.3) every wallet change reaches the open app'
reset role;
-- The test database has no Supabase live-updates list; make one like the real project's.
do $$ begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then create publication supabase_realtime; end if;
end $$;
\ir ../supabase/migrations/20261211000030_batch3fix.sql
select t_ok(exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'wallet_transactions'),
  'wallet_transactions is in the live-updates list (add, deduct, refund reach the open app)');
\ir ../supabase/migrations/20261211000030_batch3fix.sql
select t_ok((select count(*) from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'wallet_transactions') = 1,
  'the migration runs twice without error and adds the table once');
select t_ok(exists (select 1 from pg_policies where tablename = 'wallet_transactions' and policyname = 'own_read'
                    and qual like '%auth.uid()%'), 'each person still receives only their own wallet rows');
-- an admin deduction is a wallet row like any other
\set stu '00000000-0000-0000-0000-0000000000b9'
select count(*) as before from wallet_transactions where user_id = :'stu' \gset
select t_as('00000000-0000-0000-0000-0000000000a1'); set role authenticated;
select count(*) as adj from (select admin_wallet_adjust(:'stu', -3.33, 'test: deduction')) x \gset
reset role;
select t_ok((select count(*) from wallet_transactions where user_id = :'stu') = :before + 1
  and (select amount from wallet_transactions where user_id = :'stu' order by created_at desc, id desc limit 1) = -3.33,
  'an admin deduction writes a wallet row the app hears about');
delete from wallet_transactions where user_id = :'stu' and note = 'test: deduction';
