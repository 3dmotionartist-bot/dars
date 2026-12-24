-- 24 Dec: age check at sign-up (migration 059). Runs in one block and always rolls back: the last line raises
-- with the results, so nothing stays in the database. dars.check_signup_age = 'on' makes the sign-up trigger act
-- as it does for the sign-in service.
do $$
declare res text := ''; yr int := extract(year from now())::int; n int; uid uuid;
begin
  perform set_config('dars.check_signup_age', 'on', true);

  begin insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(), 'age-a@test.invalid', '{"role":"student"}');
    res := res || 'FAIL A no year was accepted' || E'\n';
  exception when others then res := res || 'PASS A no year refused: ' || sqlerrm || E'\n'; end;

  begin insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(), 'age-b@test.invalid', jsonb_build_object('role','student','birth_year', yr - 12));
    res := res || 'FAIL B student 12 accepted' || E'\n';
  exception when others then res := res || 'PASS B student under 13 refused: ' || sqlerrm || E'\n'; end;

  begin insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(), 'age-c@test.invalid', jsonb_build_object('role','parent','birth_year', yr - 16));
    res := res || 'FAIL C parent 16 accepted' || E'\n';
  exception when others then res := res || 'PASS C parent under 18 refused: ' || sqlerrm || E'\n'; end;

  begin insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(), 'age-d@test.invalid', jsonb_build_object('role','tutor','birth_year', yr - 18));
    res := res || 'FAIL D tutor year-diff 18 accepted' || E'\n';
  exception when others then res := res || 'PASS D tutor under 18 refused: ' || sqlerrm || E'\n'; end;

  begin insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(), 'age-g@test.invalid', '{"role":"student","birth_year":"abcd"}');
    res := res || 'FAIL G junk year accepted' || E'\n';
  exception when others then res := res || 'PASS G junk year refused' || E'\n'; end;

  uid := gen_random_uuid();
  insert into auth.users (id, email, raw_user_meta_data) values (uid, 'age-e@test.invalid', jsonb_build_object('role','student','birth_year', yr - 14));
  select birth_year into n from profiles where id = uid;
  res := res || case when n = yr - 14 then 'PASS' else 'FAIL' end || ' E student 14 created, year saved ' || coalesce(n::text,'null') || E'\n';

  uid := gen_random_uuid();
  insert into auth.users (id, email, raw_user_meta_data) values (uid, 'age-f@test.invalid', jsonb_build_object('role','parent','birth_year', (yr - 36)::text));
  select birth_year into n from profiles where id = uid;
  res := res || case when n = yr - 36 then 'PASS' else 'FAIL' end || ' F parent 36 created (year as text) ' || coalesce(n::text,'null') || E'\n';

  uid := gen_random_uuid();
  insert into auth.users (id, email, raw_user_meta_data) values (uid, 'age-t@test.invalid', jsonb_build_object('role','tutor','birth_year', yr - 30));
  res := res || case when exists (select 1 from tutor_profiles where user_id = uid) then 'PASS' else 'FAIL' end || ' T tutor 30 created with tutor profile' || E'\n';

  uid := gen_random_uuid();
  insert into auth.users (id, email, raw_user_meta_data, raw_app_meta_data) values (uid, 'age-x@test.invalid', '{"role":"student"}', '{"dars_age_exempt":true}');
  res := res || case when exists (select 1 from profiles where id = uid) then 'PASS' else 'FAIL' end || ' X admin-API exempt account created' || E'\n';

  -- SQL-made accounts (tests, demo data) are not checked
  perform set_config('dars.check_signup_age', '', true);
  uid := gen_random_uuid();
  insert into auth.users (id, email, raw_user_meta_data) values (uid, 'age-s@test.invalid', '{"role":"student"}');
  res := res || case when exists (select 1 from profiles where id = uid) then 'PASS' else 'FAIL' end || ' S SQL-made account without year still works' || E'\n';

  -- refusal counter: anon may call it; only the two reasons; capped at 30 a minute
  delete from signup_refusals;
  perform note_signup_refusal('student', 'under_13');
  perform note_signup_refusal('parent', 'adult_only');
  perform note_signup_refusal('student', 'something_else');
  perform note_signup_refusal('hacker', 'under_13');
  select count(*) into n from signup_refusals;
  res := res || case when n = 3 then 'PASS' else 'FAIL' end || ' R refusals written: ' || n || ' (bad reason ignored, unknown role kept as unknown)' || E'\n';
  for n in 1..40 loop perform note_signup_refusal('student', 'under_13'); end loop;
  select count(*) into n from signup_refusals;
  res := res || case when n = 30 then 'PASS' else 'FAIL' end || ' Q cap: ' || n || ' rows after 43 calls' || E'\n';
  res := res || case when has_function_privilege('anon', 'note_signup_refusal(text,text)', 'execute')
                      and not has_table_privilege('anon', 'signup_refusals', 'select')
                      and not has_function_privilege('anon', 'admin_today_age_refusals(int)', 'execute')
                 then 'PASS' else 'FAIL' end || ' P anon: may add a refusal, may not read them' || E'\n';
  begin perform admin_today_age_refusals(24); res := res || 'FAIL M non-admin read the list' || E'\n';
  exception when others then res := res || 'PASS M admin_today_age_refusals needs an admin' || E'\n'; end;

  raise exception E'RESULTS (rolled back)\n%', res;
end $$;
