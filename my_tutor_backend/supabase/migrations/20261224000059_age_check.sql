-- 24 Dec 2026 (owner session on build 103): age check at sign-up.
-- 1. Every new account gives its year of birth when it is created (student, parent and tutor). The server refuses
--    the new account when the year is missing, when the person is under 13, or when a parent or tutor is not an
--    adult (18+). The check is in the sign-up trigger itself, so an old app or a bypassed app can't skip it.
--    Same year rules as the existing guard_birth_year (Round E3 / Batch 3):
--      under 13 = this year - birth year <= 12; adult = this year - birth year > 18.
--    Accounts made by the Supabase sign-in service with no year (every app build before this one) are refused,
--    so old builds can no longer create accounts; old builds keep signing in to existing accounts.
--    Accounts created with SQL (tests, demo data) are not checked. Accounts created with the admin API can skip
--    the check with app_metadata {"dars_age_exempt": true} (the load test passes a year instead).
-- 2. signup_refusals: one row per refused under-age sign-up, with only the account type, the reason and the time
--    (no name, e-mail, phone, year or device). The app writes it when its age step refuses (note_signup_refusal,
--    callable before sign-in, at most 20 rows a minute). A refusal by the trigger itself can't be written: the
--    refused sign-up is rolled back with everything in it.
-- 3. Admin -> Today: admin_today_age_refusals (count and times in the last N hours).
-- No existing function signature changes.

-- 2 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
create table if not exists signup_refusals (
  id     bigint generated always as identity primary key,
  at     timestamptz not null default now(),
  role   text not null check (role in ('student', 'parent', 'tutor', 'unknown')),
  reason text not null check (reason in ('under_13', 'adult_only', 'no_birth_year')),
  source text not null default 'app' check (source in ('app', 'server'))
);
create index if not exists signup_refusals_at on signup_refusals (at desc);
alter table signup_refusals enable row level security;
revoke all on signup_refusals from public, anon, authenticated;

create or replace function note_signup_refusal(p_role text, p_reason text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if p_reason not in ('under_13', 'adult_only') then return; end if;
  -- a cap, so a script can't inflate the Today count: at most 20 rows a minute (the rest are ignored)
  if (select count(*) from signup_refusals where at > now() - interval '1 minute') >= 20 then return; end if;
  insert into signup_refusals (role, reason, source)
  values (case when p_role in ('student', 'parent', 'tutor') then p_role else 'unknown' end, p_reason, 'app');
end $$;
revoke execute on function note_signup_refusal(text, text) from public;
grant execute on function note_signup_refusal(text, text) to anon, authenticated;

-- 1 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
-- The refusal text for a year of birth and an account type ('' = allowed). Used by the sign-up trigger.
create or replace function signup_age_refusal(p_role text, p_year int) returns text
language sql stable set search_path = public as $$
  select case
    when p_year is null then 'Enter your year of birth to create an account. Update Dars if you don''t see this step'
    when p_year < extract(year from now())::int - 110 or p_year > extract(year from now())::int then 'Enter a real year of birth'
    when p_role in ('parent', 'tutor') and extract(year from now())::int - p_year <= 18 then 'Tutor and parent accounts are for adults (18+)'
    when extract(year from now())::int - p_year <= 12 then 'Students under 13 use Dars through a parent''s account. Ask your parent to add you as a child'
    else '' end
$$;
revoke execute on function signup_age_refusal(text, int) from public, anon, authenticated;

create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  meta_role text := new.raw_user_meta_data->>'role';
  r user_role := case when meta_role in ('student', 'parent', 'tutor') then meta_role::user_role else 'student'::user_role end;
  y_txt text := btrim(coalesce(new.raw_user_meta_data->>'birth_year', ''));
  y int := case when y_txt ~ '^[0-9]{4}$' then y_txt::int end;
  why text;
begin
  -- 24 Dec: the sign-in service (sign-up from any app or web build) must send an allowed year of birth.
  -- session_user is the login role of the connection (not changed by security definer). dars.check_signup_age = 'on'
  -- turns the same check on in a SQL test (it can only add the check, never remove it).
  if (session_user = 'supabase_auth_admin' or coalesce(current_setting('dars.check_signup_age', true), '') = 'on')
     and coalesce(new.raw_app_meta_data->>'dars_age_exempt', '') <> 'true' then
    why := signup_age_refusal(r::text, y);
    if why <> '' then raise exception '%', why using errcode = 'check_violation'; end if;
  elsif y is not null and signup_age_refusal(r::text, y) <> '' then
    y := null; -- SQL-made accounts: a year that breaks the rules is simply not saved
  end if;
  insert into profiles (id, role, full_name, phone, email, birth_year)
  values (new.id, r,
          left(coalesce(new.raw_user_meta_data->>'full_name', ''), 120),
          nullif(trim(coalesce(new.phone, '')), ''),
          new.email, y);
  if r = 'tutor' then
    insert into tutor_profiles (user_id) values (new.id);
  end if;
  return new;
end $$;

-- 3 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
create or replace function admin_today_age_refusals(p_hours int default 24) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare since timestamptz := now() - make_interval(hours => least(greatest(coalesce(p_hours, 24), 1), 168));
begin
  perform require_admin();
  return jsonb_build_object(
    'count', (select count(*) from signup_refusals where at >= since),
    'list', coalesce((select jsonb_agg(to_jsonb(x) order by x.at desc) from (
      select at, role, reason from signup_refusals where at >= since order by at desc limit 10) x), '[]'));
end $$;
revoke execute on function admin_today_age_refusals(int) from public, anon;
grant execute on function admin_today_age_refusals(int) to authenticated;

-- What the sign-in service shows when the trigger refuses (it hides the trigger's own text). Old builds read
-- these Arabic texts from the server, so an old build that tries to sign up sees why.
insert into server_texts (id, pattern, ar) values
  (2827, 'Database error saving new user', 'تعذّر إنشاء الحساب. حدّث تطبيق درس، ثم أنشئ الحساب وأدخل سنة ميلادك'),
  (2828, 'Enter your year of birth to create an account\. Update Dars if you don''t see this step', 'أدخل سنة ميلادك لإنشاء حساب. حدّث تطبيق درس إن لم تظهر لك هذه الخطوة'),
  (2829, 'Enter a real year of birth', 'أدخل سنة ميلاد صحيحة'),
  (2830, 'Signups not allowed for otp', 'لا يوجد حساب بهذا الرقم. ارجع واضغط «ابدأ الآن» لإنشاء حساب جديد'),
  (2831, 'Tutor and parent accounts are for adults \(18\+\)', 'حسابات المعلّمين وأولياء الأمور للبالغين فقط (18 سنة فأكثر)')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
