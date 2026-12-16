-- Review 16 Dec 2026: public_tutors without a definer view in the API schema; fixed search_path on 9 functions.
\set QUIET on
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\set ta    '00000000-0000-0000-0000-000000006a01'
\set tp    '00000000-0000-0000-0000-000000006a02'

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'ta', null, '+963900000601', '{"full_name":"Review Approved Tutor","role":"tutor"}'),
  (:'tp', null, '+963900000602', '{"full_name":"Review Pending Tutor","role":"tutor"}');
update tutor_profiles set verification = 'approved', verified_at = now() - interval '90 days', hourly_price = 12
  where user_id = :'ta';

-- The view itself
select t_ok((select 'security_invoker=on' = any(c.reloptions) or 'security_invoker=true' = any(c.reloptions)
             from pg_class c where c.oid = 'public.public_tutors'::regclass),
            'public_tutors is a security_invoker view (advisor ERROR gone)');
select t_ok(not exists (select 1 from pg_namespace n where n.nspname = 'private'
                          and has_schema_privilege('public', n.oid, 'USAGE')),
            'schema private is not open to everyone');
select t_ok((select string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' order by attnum)
             from pg_attribute where attrelid = 'public.public_tutors'::regclass and attnum > 0 and not attisdropped)
          = 'id:uuid,full_name:text,avatar_url:text,gender:text,country:text,headline:text,about:text,years_experience:integer,'
            'languages:jsonb,teaches_online:boolean,teaches_in_person:boolean,hourly_price:numeric(10,2),currency:text,'
            'max_package_discount:integer,instant_booking:boolean,cancel_hours:integer,available_now:boolean,'
            'rating_avg:numeric(3,2),rating_count:integer,hours_taught:numeric,video_url:text,is_new:boolean,'
            'subject_ids:text[],curriculum_ids:text[],students:bigint,trial_price:numeric,first_lesson_text:text,'
            'record_checked:boolean',
            'public_tutors keeps the same 28 columns and types (older builds keep working)');
select t_ok(not exists (select 1 from pg_attribute where attrelid = 'public.public_tutors'::regclass
              and attname in ('commission_rate','rejection_reason','cv_url','linkedin_url','phone','email')),
            'no private column is in public_tutors');
select t_ok(not has_table_privilege('anon', 'public.public_tutors', 'INSERT')
        and not has_table_privilege('anon', 'public.public_tutors', 'UPDATE')
        and not has_table_privilege('anon', 'public.public_tutors', 'DELETE')
        and not has_table_privilege('authenticated', 'public.public_tutors', 'INSERT')
        and not has_table_privilege('authenticated', 'public.public_tutors', 'UPDATE')
        and not has_table_privilege('authenticated', 'public.public_tutors', 'DELETE')
        and not has_table_privilege('authenticated', 'public.public_tutors', 'TRUNCATE'),
            'visitors and users cannot write to public_tutors');

-- A visitor (signed out)
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false) is null as x \gset
select t_ok((select count(*) from public_tutors where id = :'ta') = 1, 'a visitor sees an approved tutor by id');
select t_ok((select hourly_price from public_tutors where id = :'ta') = 12, 'a visitor reads the card price');
select t_ok((select count(*) from public_tutors where id = :'tp') = 0, 'a visitor does not see a pending tutor');
select t_ok((select count(*) from tutor_profiles) = 0, 'a visitor still cannot read tutor_profiles directly');
select t_ok((select count(*) from profiles) = 0, 'a visitor still cannot read profiles directly');
select t_err($$update public_tutors set hourly_price = 1$$, 'view', 'a visitor cannot change public_tutors');

-- A signed-in student
reset role;
select t_as('00000000-0000-0000-0000-0000000000b1'); set role authenticated;
select t_ok((select count(*) from public_tutors where id = :'ta') = 1, 'a signed-in user sees an approved tutor');
select t_ok((select count(*) from public_tutors where id = :'tp') = 0, 'a signed-in user does not see a pending tutor');
select t_ok((select count(*) from tutor_profiles where user_id = :'ta') = 0, 'a signed-in user cannot read another tutor''s private row');
select t_err($$delete from public_tutors$$, 'view', 'a signed-in user cannot delete from public_tutors');

-- A tutor still sees only his own private row, and his card shows once approved
reset role;
select t_as(:'tp'); set role authenticated;
select t_ok((select count(*) from tutor_profiles) = 1, 'a tutor reads only his own private row');
select t_err($$update tutor_profiles set verification = 'approved' where user_id = auth.uid()$$, 'managed by Dars',
             'the tutor guard still blocks self-approval (guard_tutor_update with fixed search_path)');
select t_err($$update profiles set role = 'admin' where id = auth.uid()$$, 'Only an admin',
             'the profile guard still blocks self-promotion (guard_profile_update with fixed search_path)');
reset role;

-- The 9 functions
select t_ok((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public'
               and p.proname in ('guard_profile_update','guard_tutor_update','is_service','pay_method_text','quiz_band',
                                 'reminder_choices','reminder_due','server_now','sound_choices')
               and 'search_path=public, pg_temp' = any(p.proconfig)) = 9,
            'the 9 functions have a fixed search_path');
select t_ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public'
               and p.proname in ('guard_profile_update','guard_tutor_update','is_service','pay_method_text','quiz_band',
                                 'reminder_choices','reminder_due','server_now','sound_choices')
               and (p.proconfig is null or not ('search_path=public, pg_temp' = any(p.proconfig)))),
            'no other version of those functions is left without it');
select t_ok(server_now() is not null and quiz_band(80) is not null and reminder_choices() is not null
            and sound_choices() is not null, 'the small helpers still answer');
