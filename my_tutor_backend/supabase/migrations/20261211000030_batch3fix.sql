-- Batch 3-fix (test round 1, 11 Dec 2026). Safe to run more than once; deletes nothing.
--
-- B.3: a deduction made in the admin dashboard did not reach an open app (the balance changed only after Dars
-- was reopened). The apps now listen to their own wallet rows live — every add, deduct, refund, booking and
-- earning — so wallet_transactions joins the live-updates list. Each person still receives only the rows they
-- may read (policy own_read: user_id = auth.uid()). Older apps do not listen and are not affected.
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'wallet_transactions') then
    alter publication supabase_realtime add table public.wallet_transactions;
  end if;
end $$;
