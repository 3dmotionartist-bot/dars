-- Dars load test: setup for the TEST project (dars-test) only. NOT a migration; never run it on the live project.
-- Run once in the dars-test SQL editor after all migrations. Safe to run again.
-- Bots are accounts whose e-mail ends in @loadtest.dars.invalid (.invalid can never receive mail).

-- Guard: refuse on any project that has a real (non-bot) account, so the live project can never get these functions.
do $$ begin
  if exists (select 1 from auth.users where coalesce(email, '') not like '%@loadtest.dars.invalid') then
    raise exception 'STOP: this project has real accounts. The load-test setup runs only on the empty dars-test project.';
  end if;
end $$;

-- Catalog data (same lists as the app). Safe to run more than once.
insert into subjects (id, name_ar, name_en, icon, color, sort) values
  ('math',        'الرياضيات',          'Math',            'calculate',   '#2F6BFF', 1),
  ('english',     'اللغة الإنجليزية',    'English',         'translate',   '#7B61FF', 2),
  ('arabic',      'اللغة العربية',       'Arabic',          'menu_book',   '#0E8F7E', 3),
  ('physics',     'الفيزياء',           'Physics',         'bolt',        '#F59E0B', 4),
  ('chemistry',   'الكيمياء',           'Chemistry',       'science',     '#22B573', 5),
  ('biology',     'الأحياء',            'Biology',         'biotech',     '#E5484D', 6),
  ('exams',       'اختبارات دولية',      'Test prep',       'assignment',  '#FF7A45', 7),
  ('programming', 'البرمجة',            'Programming',     'code',        '#12203A', 8),
  ('quran',       'القرآن والتجويد',     'Quran & Tajweed', 'auto_stories','#0A6E61', 9),
  ('accounting',  'المحاسبة والمالية',    'Accounting',      'account_balance','#5B45D6', 10),
  ('french',      'اللغة الفرنسية',      'French',          'language',    '#0EA5E9', 11),
  ('kids',        'تأسيس الأطفال',       'Kids foundation', 'child_care',  '#EC4899', 12)
on conflict (id) do update set name_ar = excluded.name_ar, name_en = excluded.name_en, icon = excluded.icon, color = excluded.color, sort = excluded.sort;

insert into study_levels (id, name_ar, name_en, price_factor, sort) values
  ('kids',       'رياض الأطفال',     'Pre-school',             0.80, 1),
  ('elementary', 'ابتدائي',          'Elementary',             0.85, 2),
  ('middle',     'إعدادي / متوسط',   'Middle school',          0.90, 3),
  ('high',       'ثانوي',            'High school',            1.00, 4),
  ('university', 'جامعي',            'University',             1.20, 5),
  ('adult',      'مهنيون وبالغون',   'Adults & professionals', 1.30, 6)
on conflict (id) do update set name_ar = excluded.name_ar, name_en = excluded.name_en, price_factor = excluded.price_factor, sort = excluded.sort;

insert into curricula (id, name_ar, name_en, sort) values
  ('syrian',    'المنهج السوري',        'Syrian curriculum',           1),
  ('saudi',     'المنهج السعودي',       'Saudi curriculum',            2),
  ('uae',       'المنهج الإماراتي',     'UAE curriculum',              3),
  ('egyptian',  'المنهج المصري',        'Egyptian curriculum',         4),
  ('jordanian', 'المنهج الأردني',       'Jordanian curriculum',        5),
  ('american',  'المنهج الأمريكي',      'American curriculum',         6),
  ('british',   'المنهج البريطاني IG',  'British IGCSE',               7),
  ('ib',        'البكالوريا الدولية IB', 'International Baccalaureate', 8),
  ('other',     'غير ذلك',              'Other',                       9)
on conflict (id) do update set name_ar = excluded.name_ar, name_en = excluded.name_en, sort = excluded.sort;

-- Prepares every bot: tutors approved with prices, subjects and all-day working hours; students get wallet credit.
create or replace function public.loadtest_prepare() returns jsonb
language plpgsql security definer set search_path = public as $$
declare subj text[] := array['math','english','arabic','physics','chemistry','biology','programming','french'];
        t record; n int := 0; s int := 0;
begin
  update profiles set birth_year = 1995
   where email like '%@loadtest.dars.invalid' and birth_year is distinct from 1995;
  for t in select p.id, row_number() over (order by p.email) as i
             from profiles p join tutor_profiles tp on tp.user_id = p.id
            where p.email like 'tutor-%@loadtest.dars.invalid' loop
    update tutor_profiles set verification = 'approved', verified_at = coalesce(verified_at, now()),
           headline = 'Load test tutor ' || t.i, about = 'Automatic test account.',
           hourly_price = 5 + (t.i % 10), tz_offset_min = 180, available_now = true, instant_booking = true
     where user_id = t.id;
    insert into tutor_subjects (tutor_id, subject_id) values (t.id, subj[1 + (t.i % 8)]), (t.id, subj[1 + ((t.i + 3) % 8)])
    on conflict do nothing;
    if not exists (select 1 from availability_slots where tutor_id = t.id) then
      insert into availability_slots (tutor_id, weekday, start_time, end_time)
      select t.id, d, '00:00', '24:00' from generate_series(0, 6) d;
    end if;
    n := n + 1;
  end loop;
  insert into wallet_transactions (user_id, amount, kind, note)
  select p.id, 100000 - wallet_balance(p.id), 'adjustment', 'Load test credit'
    from profiles p where p.email like 'student-%@loadtest.dars.invalid' and wallet_balance(p.id) < 50000;
  get diagnostics s = row_count;
  return jsonb_build_object('tutors_ready', n, 'students_credited', s);
end $$;

-- Database figures for the report (connections, size, work done).
create or replace function public.loadtest_db_stats() returns jsonb
language sql security definer set search_path = public as $$
  select jsonb_build_object(
    'connections', (select count(*) from pg_stat_activity),
    'active', (select count(*) from pg_stat_activity where state = 'active'),
    'db_mb', round(pg_database_size(current_database()) / 1048576.0, 1),
    'commits', (select xact_commit from pg_stat_database where datname = current_database()),
    'rows_read', (select tup_fetched from pg_stat_database where datname = current_database()),
    'messages', (select count(*) from messages),
    'lessons', (select count(*) from lessons));
$$;

-- Removes the bots' lessons, chats and money rows (the accounts stay for the next run).
create or replace function public.loadtest_reset() returns jsonb
language plpgsql security definer set search_path = public as $$
declare bots uuid[] := array(select id from profiles where email like '%@loadtest.dars.invalid'); m int; l int;
begin
  delete from messages where conversation_id in (select id from conversations where student_id = any(bots) or tutor_id = any(bots));
  get diagnostics m = row_count;
  delete from notifications where user_id = any(bots);
  delete from conversations where student_id = any(bots) or tutor_id = any(bots);
  delete from wallet_transactions where lesson_id in (select id from lessons where student_id = any(bots));
  delete from payments where lesson_id in (select id from lessons where student_id = any(bots));
  delete from lessons where student_id = any(bots);
  get diagnostics l = row_count;
  return jsonb_build_object('messages_removed', m, 'lessons_removed', l);
end $$;

revoke execute on function public.loadtest_prepare(), public.loadtest_db_stats(), public.loadtest_reset() from public, anon, authenticated;
grant execute on function public.loadtest_prepare(), public.loadtest_db_stats(), public.loadtest_reset() to service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 19 Dec (build 87 test): lesson room lessons and a place for the report.
-- ─────────────────────────────────────────────────────────────────────────────

-- One confirmed lesson that started 5 minutes ago for each of the first p_pairs students (tutors shared round the
-- list), so the bots can open the lesson room (dars-call-lesson-<id> and dars-room-lesson-<id>) and record attendance.
-- Earlier room lessons of the bots are removed first. Only bot accounts are touched.
create or replace function public.loadtest_room_lessons(p_pairs int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare out jsonb;
begin
  if exists (select 1 from auth.users where coalesce(email, '') not like '%@loadtest.dars.invalid') then
    raise exception 'STOP: real accounts on this project';
  end if;
  delete from lesson_attendance where lesson_id in (select id from lessons where notes = 'loadtest-room');
  delete from lessons where notes = 'loadtest-room';
  with s as (
    select p.id, row_number() over (order by p.email) as i
      from profiles p where p.email like 'student-%@loadtest.dars.invalid' order by p.email limit greatest(p_pairs, 0)
  ), t as (
    select p.id, row_number() over (order by p.email) - 1 as k, count(*) over () as n
      from profiles p join tutor_profiles tp on tp.user_id = p.id where p.email like 'tutor-%@loadtest.dars.invalid'
  ), ins as (
    insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, notes)
    select s.id, t.id, now() - interval '5 minutes', 60, 'confirmed', 0, 'loadtest-room'
      from s join t on t.k = (s.i - 1) % t.n
    returning id, student_id, tutor_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('lesson', id, 'student', student_id, 'tutor', tutor_id)), '[]'::jsonb) into out from ins;
  return out;
end $$;

-- Each run's report is kept here, so it can be read without downloading the GitHub artifact.
create table if not exists public.loadtest_reports (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  channels text,
  report jsonb,
  summary text
);
alter table public.loadtest_reports enable row level security;   -- no policies: only the secret key reads it

create or replace function public.loadtest_save_report(p_report jsonb, p_summary text) returns bigint
language sql security definer set search_path = public as $$
  insert into loadtest_reports (channels, report, summary)
  values (p_report #>> '{settings,CHANNELS}', p_report, p_summary) returning id;
$$;

revoke execute on function public.loadtest_room_lessons(int), public.loadtest_save_report(jsonb, text) from public, anon, authenticated;
grant execute on function public.loadtest_room_lessons(int), public.loadtest_save_report(jsonb, text) to service_role;
