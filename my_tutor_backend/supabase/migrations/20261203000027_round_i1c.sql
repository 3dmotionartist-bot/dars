-- Round I1c (3 Dec 2026): fixes from the owner's test of build 60. Safe to run more than once; deletes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- Exact pounds: wallet and payment amounts keep 6 decimals (they kept cents).
-- At 150 SYP per dollar a pound is $0.00667, so cents lost up to a pound: +500 SYP was stored as $3.33
-- and 3,650 + 500 showed 4,149. With 6 decimals a pound amount is kept to a millionth of a dollar; screens round to whole pounds.
-- The views that read these columns are rebuilt as they were (same options and grants); wallet_balances
-- no longer cuts its total to cents.
-- ─────────────────────────────────────────────────────────────────────────────
do $$
declare
  v record;
  defs jsonb := '[]'::jsonb;
  g jsonb;
begin
  if (select format_type(atttypid, atttypmod) from pg_attribute
      where attrelid = 'public.wallet_transactions'::regclass and attname = 'amount') = 'numeric(14,6)' then
    raise notice 'Round I1c: money columns already have 6 decimals';
    return;
  end if;

  for v in
    select distinct c.oid, c.relname, coalesce(array_to_string(c.reloptions, ', '), '') as opts
    from pg_depend d
    join pg_rewrite r on r.oid = d.objid
    join pg_class c on c.oid = r.ev_class
    join pg_attribute a on a.attrelid = d.refobjid and a.attnum = d.refobjsubid
    where c.relkind = 'v' and c.relnamespace = 'public'::regnamespace
      and ((d.refobjid = 'public.wallet_transactions'::regclass and a.attname = 'amount')
        or (d.refobjid = 'public.payments'::regclass and a.attname in ('amount', 'requested_amount')))
  loop
    defs := defs || jsonb_build_array(jsonb_build_object(
      'name', v.relname,
      'def', pg_get_viewdef(v.oid),
      'opts', v.opts,
      'grants', (select coalesce(jsonb_agg(jsonb_build_object('who', grantee, 'what', privilege_type)), '[]'::jsonb)
                 from information_schema.role_table_grants
                 where table_schema = 'public' and table_name = v.relname and grantee not in ('postgres', 'supabase_admin'))));
    execute format('drop view public.%I', v.relname);
  end loop;

  alter table public.wallet_transactions alter column amount type numeric(14,6);
  alter table public.payments alter column amount type numeric(14,6),
                              alter column requested_amount type numeric(14,6);

  for g in select * from jsonb_array_elements(defs) loop
    execute format('create view public.%I %s as %s',
      g->>'name',
      case when g->>'opts' <> '' then 'with (' || (g->>'opts') || ')' else '' end,
      replace(g->>'def', '::numeric(10,2)', '::numeric(14,6)'));
    for v in select x->>'who' as who, x->>'what' as what from jsonb_array_elements(g->'grants') x loop
      execute format('grant %s on public.%I to %I', v.what, g->>'name', v.who);
    end loop;
  end loop;
end $$;
