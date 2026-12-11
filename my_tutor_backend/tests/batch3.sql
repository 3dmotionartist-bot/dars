-- Batch 3: change the year of birth (3.3), curricula at launch (05.3), search by level and curriculum (8.4).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set ta    '00000000-0000-0000-0000-0000000000b7'
\set tb    '00000000-0000-0000-0000-0000000000b8'
\set ad    '00000000-0000-0000-0000-0000000000b9'
\set par   '00000000-0000-0000-0000-0000000000d7'
\set par2  '00000000-0000-0000-0000-0000000000d8'
select extract(year from now())::int as yr \gset

\echo '--- Batch 3 (3.3) change the year of birth'
reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'ta',   null, '+963900000071', '{"full_name":"Teen With Parent","role":"student"}'),
  (:'tb',   null, '+963900000072', '{"full_name":"Teen Alone","role":"student"}'),
  (:'ad',   null, '+963900000073', '{"full_name":"Adult Student","role":"student"}'),
  (:'par',  null, '+963900000074', '{"full_name":"Linked Parent","role":"parent"}'),
  (:'par2', null, '+963900000075', '{"full_name":"Other Parent","role":"parent"}');
update profiles set birth_year = :yr - 15 where id in (:'ta', :'tb');
update profiles set birth_year = :yr - 30 where id in (:'ad', :'par', :'par2');
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'ta', :'par', 'BATCH3PA', 'approved', now());

-- direct updates keep the Round E rule
select t_as(:'ad'); set role authenticated;
select t_err(format($$update profiles set birth_year = %s where id = auth.uid()$$, :yr - 31), 'already saved', 'a direct update still cannot change the year');
-- same side of 18: saved at once, then once per 30 days
select t_ok((change_birth_year(:yr - 32) ->> 'saved')::boolean, 'adult → adult: saved at once');
reset role;
select t_ok((select birth_year from profiles where id = :'ad') = :yr - 32, 'the new year is saved');
select t_as(:'ad'); set role authenticated;
select t_err(format('select change_birth_year(%s)', :yr - 33), 'once every 30 days', 'a second change within 30 days is refused');
select t_ok((change_birth_year(:yr - 32) ->> 'saved')::boolean, 'the same year again is fine (nothing changes)');
reset role;
-- under 13 and adults-only roles
select t_as(:'tb'); set role authenticated;
select t_err(format('select change_birth_year(%s)', :yr - 11), 'through a parent', 'under 13 is refused');
select t_err(format('select change_birth_year(%s)', :yr + 1), 'valid year', 'a future year is refused');
reset role;
select t_as(:'tut'); set role authenticated;
select t_err(format('select change_birth_year(%s)', :yr - 16), 'for adults', 'a tutor cannot become under 18');
reset role;
select t_as(:'par2'); set role authenticated;
select t_err(format('select change_birth_year(%s)', :yr - 17), 'for adults', 'a parent cannot become under 18');
reset role;

-- under 18 → 18+ with a linked parent: waits for the parent
select t_as(:'ta'); set role authenticated;
select t_ok((change_birth_year(:yr - 20) ->> 'approver') = 'parent', 'teen → 18+ waits for the linked parent');
select t_err(format('select change_birth_year(%s)', :yr - 21), 'still waiting', 'only one waiting change at a time');
select t_ok((select count(*) from age_changes where user_id = auth.uid() and status = 'waiting') = 1, 'the teen sees the waiting request');
reset role;
select t_ok((select birth_year from profiles where id = :'ta') = :yr - 15 and is_minor(:'ta'), 'the old year stays meanwhile (still a minor)');
select t_ok(exists (select 1 from notifications where user_id = :'par' and data ->> 'type' = 'age_change'), 'the parent gets a notification');
select id as req1 from age_changes where user_id = :'ta' and status = 'waiting' \gset
select t_as(:'ta'); set role authenticated;
select t_err(format('select decide_age_change(%s, true)', :req1), 'linked parent or Dars', 'the teen cannot approve his own change');
reset role;
select t_as(:'par2'); set role authenticated;
select t_err(format('select decide_age_change(%s, true)', :req1), 'linked parent or Dars', 'another parent cannot approve');
select t_ok((select count(*) from age_changes where user_id = :'ta') = 0, 'another parent cannot see the request');
reset role;
select t_as(:'par'); set role authenticated;
select t_ok((select count(*) from age_changes where user_id = :'ta' and status = 'waiting') = 1, 'the linked parent sees the request');
select decide_age_change(:req1, true);
reset role;
select t_ok((select birth_year from profiles where id = :'ta') = :yr - 20 and not is_minor(:'ta'), 'approved: the new year is saved');
select t_ok(exists (select 1 from notifications where user_id = :'ta' and title = 'Year of birth changed'), 'the teen is told');
select t_as(:'par'); set role authenticated;
select t_err(format('select decide_age_change(%s, false)', :req1), 'no longer waiting', 'a decided request cannot be decided again');
reset role;

-- under 18 → 18+ without a parent: waits for an admin; refused keeps the old year; cancel
select t_as(:'tb'); set role authenticated;
select t_ok((change_birth_year(:yr - 25) ->> 'approver') = 'admin', 'a teen without a parent waits for Dars');
select cancel_age_change();
select t_ok((select status from age_changes where user_id = auth.uid() order by id desc limit 1) = 'cancelled', 'the teen can take it back');
select t_ok((change_birth_year(:yr - 25) ->> 'waiting')::boolean, 'and ask again');
reset role;
select id as req2 from age_changes where user_id = :'tb' and status = 'waiting' \gset
select t_as(:'par'); set role authenticated;
select t_err(format('select decide_age_change(%s, true)', :req2), 'linked parent or Dars', 'a parent cannot decide an admin request');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok(exists (select 1 from admin_age_changes where id = :req2 and status = 'waiting' and full_name = 'Teen Alone'), 'the admin page lists the waiting change');
select decide_age_change(:req2, false);
reset role;
select t_ok((select birth_year from profiles where id = :'tb') = :yr - 15 and is_minor(:'tb'), 'refused: the old year stays');
select t_ok(exists (select 1 from notifications where user_id = :'tb' and title = 'Year of birth not changed'), 'the teen is told it was refused');
select t_as(:'tb'); set role authenticated;
select t_ok((select count(*) from admin_age_changes) = 0, 'a student sees nothing in the admin list');
-- 18+ → under 18 (stricter) is saved at once
reset role;
select t_as(:'ad'); set role authenticated;
reset role;
update age_changes set decided_at = now() - interval '31 days' where user_id = :'ad';
select t_as(:'ad'); set role authenticated;
select t_ok((change_birth_year(:yr - 16) ->> 'saved')::boolean, 'an adult student may move under 18 at once (stricter)');
reset role;
select t_ok(is_minor(:'ad'), 'and is a minor now');
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_err(format('select change_birth_year(%s)', :yr - 20), 'permission denied', 'a visitor cannot call it');
reset role;

\echo '--- Batch 3 (05.3 / 3.4) curricula and font settings'
select t_ok((select value from app_settings where key = 'hidden_curricula') = '["saudi", "uae", "egyptian", "jordanian", "american"]'::jsonb,
  'launch: Syrian, IGCSE, IB and Other are offered; the rest are hidden');
select t_ok((select value from app_settings where key = 'app_font') = '"tajawal"'::jsonb, 'the app font is Tajawal');
set role anon;
select t_ok((select count(*) from app_settings where key in ('hidden_curricula', 'app_font')) = 2, 'a visitor (sign-in screen) can read both');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_set_setting('app_font', '"plex"'::jsonb);
select t_ok((select changed_by from admin_setting_history('app_font', 1)) = (select full_name from profiles where id = :'admin'), 'a font change shows who made it');
select admin_set_setting('app_font', '"tajawal"'::jsonb);
reset role;

\echo '--- Batch 3 (8.4) search by level and curriculum'
reset role;
delete from tutor_level_prices where tutor_id = :'tut';
delete from tutor_curricula where tutor_id = :'tut';
select t_ok(exists (select 1 from search_tutors(p_level => 'university') where id = :'tut'), 'a tutor with no levels set shows for every level');
insert into tutor_level_prices (tutor_id, level_id, price) values (:'tut', 'high', 15);
insert into tutor_curricula (tutor_id, curriculum_id) values (:'tut', 'syrian');
select t_ok(exists (select 1 from search_tutors(p_level => 'high') where id = :'tut'), 'shows for a level he teaches');
select t_ok(not exists (select 1 from search_tutors(p_level => 'university') where id = :'tut'), 'hidden for a level he does not teach');
select t_ok(exists (select 1 from search_tutors(p_curriculum => 'syrian') where id = :'tut'), 'shows for his curriculum');
select t_ok(not exists (select 1 from search_tutors(p_curriculum => 'british') where id = :'tut'), 'hidden for another curriculum');
select t_ok(exists (select 1 from search_tutors(p_level => 'all', p_curriculum => '') where id = :'tut'), '"all" means no filter');
select t_ok(exists (select 1 from search_tutors(p_subject => null, p_sort => 'best') where id = :'tut'), 'old apps (without the new arguments) still search');
delete from tutor_level_prices where tutor_id = :'tut' and level_id = 'high';
delete from tutor_curricula where tutor_id = :'tut' and curriculum_id = 'syrian';
