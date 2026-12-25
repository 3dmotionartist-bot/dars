-- 25 Dec: signed-out lock-down (migration 061). Runs in one block and always rolls back: the last line raises with
-- the results, so nothing stays in the database. Runs on the local test database and on dars-test.
-- Every line starts with PASS or FAIL.
do $$
declare
  res text := '';
  n int;
  tut uuid;
  usr uuid := gen_random_uuid();
  yr int := extract(year from now())::int;
  open_list text;
  -- what a signed-out visitor still needs
  keep text[] := array['search_tutors', 'tutor_extras', 'public_tutor_card', 'note_signup_refusal', 'report_app_error'];
begin
  select user_id into tut from tutor_profiles order by created_at limit 1;

  -- 1. Nothing else is open to signed-out visitors
  select string_agg(p.oid::regprocedure::text, ', ') into open_list
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosecdef
     and has_function_privilege('anon', p.oid, 'EXECUTE') and p.proname <> all (keep)
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  res := res || case when open_list is null then 'PASS 1 only the 5 kept functions are open to visitors'
                     else 'FAIL 1 still open: ' || open_list end || E'\n';

  -- 2. Signed-in users and the service key keep every function they had
  select count(*) into n
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosecdef and p.prorettype <> 'trigger'::regtype
     and p.proname = any (array['admin_set_setting', 'book_lesson', 'cancel_lesson', 'is_admin', 'me', 'my_role',
       'price_quote', 'tutor_prices', 'tutor_schedule', 'premium_tutor_ids', 'start_conversation', 'search_tutors',
       'public_tutor_card', 'tutor_extras', 'setting_num', 'request_payout', 'leave_review'])
     and not (has_function_privilege('authenticated', p.oid, 'EXECUTE') and has_function_privilege('service_role', p.oid, 'EXECUTE'));
  res := res || case when n = 0 then 'PASS' else 'FAIL' end || ' 2 signed-in and service still run them (' || n || ' missing)' || E'\n';

  -- 3. A visitor can still use the 5 kept functions
  perform set_config('request.jwt.claims', '', true);
  execute 'set local role anon';
  begin perform * from search_tutors(p_limit => 1); res := res || 'PASS 3a visitor: tutor list' || E'\n';
  exception when others then res := res || 'FAIL 3a visitor tutor list: ' || sqlerrm || E'\n'; end;
  begin perform * from tutor_extras(array[coalesce(tut, gen_random_uuid())]); res := res || 'PASS 3b visitor: card stats and badges' || E'\n';
  exception when others then res := res || 'FAIL 3b visitor tutor_extras: ' || sqlerrm || E'\n'; end;
  begin perform public_tutor_card(coalesce(tut, gen_random_uuid())); res := res || 'PASS 3c visitor: public tutor page' || E'\n';
  exception when others then res := res || 'FAIL 3c visitor public_tutor_card: ' || sqlerrm || E'\n'; end;
  begin perform note_signup_refusal('student', 'under_13'); res := res || 'PASS 3d visitor: sign-up refusal noted' || E'\n';
  exception when others then res := res || 'FAIL 3d visitor note_signup_refusal: ' || sqlerrm || E'\n'; end;
  begin perform report_app_error('lockdown test', null, 1, 'test', null); res := res || 'PASS 3e visitor: crash report' || E'\n';
  exception when others then res := res || 'FAIL 3e visitor report_app_error: ' || sqlerrm || E'\n'; end;
  begin perform count(*) from public_tutors; perform count(*) from reviews; perform count(*) from subjects;
    res := res || 'PASS 3f visitor: tutor, review and subject lists read' || E'\n';
  exception when others then res := res || 'FAIL 3f visitor table read: ' || sqlerrm || E'\n'; end;

  -- 4. A visitor is refused the rest
  begin perform is_admin(); res := res || 'FAIL 4a visitor ran is_admin' || E'\n';
  exception when insufficient_privilege then res := res || 'PASS 4a visitor refused is_admin' || E'\n'; end;
  begin perform admin_set_setting('x', '1'); res := res || 'FAIL 4b visitor ran admin_set_setting' || E'\n';
  exception when insufficient_privilege then res := res || 'PASS 4b visitor refused admin_set_setting' || E'\n'; end;
  begin perform tutor_schedule(coalesce(tut, gen_random_uuid()), now(), now() + interval '1 day');
    res := res || 'FAIL 4c visitor ran tutor_schedule' || E'\n';
  exception when insufficient_privilege then res := res || 'PASS 4c visitor refused tutor_schedule' || E'\n'; end;
  begin perform price_quote(coalesce(tut, gen_random_uuid()), 'high'); res := res || 'FAIL 4d visitor ran price_quote' || E'\n';
  exception when insufficient_privilege then res := res || 'PASS 4d visitor refused price_quote' || E'\n'; end;
  begin perform premium_tutor_ids(); res := res || 'FAIL 4e visitor ran premium_tutor_ids' || E'\n';
  exception when insufficient_privilege then res := res || 'PASS 4e visitor refused premium_tutor_ids' || E'\n'; end;
  begin perform confirm_payment(gen_random_uuid(), 'x', 'x', 1); res := res || 'FAIL 4f visitor ran confirm_payment' || E'\n';
  exception when insufficient_privilege then res := res || 'PASS 4f visitor refused confirm_payment' || E'\n'; end;
  execute 'reset role';

  -- 5. Sign-up still makes the profile (the auth.users trigger)
  begin
    insert into auth.users (id, email, raw_user_meta_data)
    values (usr, 'lockdown-' || usr || '@test.invalid', jsonb_build_object('role', 'student', 'birth_year', yr - 20, 'full_name', 'Lockdown'));
    select count(*) into n from profiles where id = usr;
    res := res || case when n = 1 then 'PASS' else 'FAIL' end || ' 5 sign-up still creates the profile' || E'\n';
  exception when others then res := res || 'FAIL 5 sign-up: ' || sqlerrm || E'\n'; end;

  -- 6. The new user, signed in, still runs the helpers inside the rules
  perform set_config('request.jwt.claims', json_build_object('sub', usr, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    perform is_admin(); perform me(); perform my_role(); perform is_active_user();
    perform count(*) from storage.objects;          -- rules there use is_admin()
    perform count(*) from lessons;                  -- rules there use me()/is_admin()
    if tut is not null then
      perform price_quote(tut, null);
      perform tutor_schedule(tut, now(), now() + interval '1 day');
    end if;
    perform * from search_tutors(p_limit => 1);
    res := res || 'PASS 6 signed-in user: helpers, rules, prices and schedule work' || E'\n';
  exception when others then res := res || 'FAIL 6 signed-in user: ' || sqlerrm || E'\n'; end;
  execute 'reset role';

  raise exception E'anon lockdown results (rolled back):\n%', res;
end $$;
