-- 20 Dec 2026, batch "20 Dec" part B (items 7-11), asked for by the owner on 20 Dec.
-- Run AFTER 20261220000052_batch20dec_a.sql and BEFORE merging the PR. Safe to run more than once. Deletes no data.
-- Older app builds keep working: new tables, one new column with no default work, new functions; admin_today keeps
-- its inputs and only gains a "problems" part.
--
-- 7. Tutor profile link: public_tutor_card(tutor) gives the public page only what a visitor may see: name, photo,
--    subjects, the lowest hourly price, rating and hours taught. Never a phone, e-mail, bio text or document.
--    Only approved, active tutors; anyone else gives nothing.
-- 8. Tutor start checklist: photo, bio, subjects and price, documents, working hours, "try the room"
--    (tutor_profiles.room_tried_at, set by mark_room_tried() when the tutor opens the practice room).
--    my_tutor_checklist() for the tutor's home, admin_tutor_checklists() for Admin -> Tutors.
-- 10. Report a problem: problem_reports (one line from the user, optional screenshot in the private bucket
--    "problem-shots", build, device, network type, last error). report_problem() blanks anything that looks like a
--    password, token or key before saving. Admins read them (Admin -> Problems and the Today page).
-- 11. Admin export: admin_export_month(kind, month) gives the rows of one month (Damascus time) for the CSV files:
--    bookings, payments, tutor earnings and refunds. Admins only.

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. The public tutor card (web page behind "Share my profile")
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function public_tutor_card(p_tutor uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', t.user_id,
    'name', p.full_name,
    'photo', nullif(p.avatar_url, ''),
    'subjects', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'ar', s.name_ar, 'en', s.name_en) order by s.sort)
                          from tutor_subjects ts join subjects s on s.id = ts.subject_id where ts.tutor_id = t.user_id), '[]'),
    'price_usd', least(t.hourly_price, (select min(lp.price) from tutor_level_prices lp where lp.tutor_id = t.user_id)),
    'usd_to_syp', (select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end from app_settings where key = 'usd_to_syp'),
    'rating', t.rating_avg, 'reviews', t.rating_count,
    'hours', round(t.minutes_taught::numeric / 60.0),
    'online', t.teaches_online, 'in_person', t.teaches_in_person)
  from tutor_profiles t join profiles p on p.id = t.user_id
  where t.user_id = p_tutor and t.verification = 'approved' and p.status = 'active'
$$;
revoke execute on function public_tutor_card(uuid) from public;
grant execute on function public_tutor_card(uuid) to anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. Tutor start checklist
-- ─────────────────────────────────────────────────────────────────────────────
alter table tutor_profiles add column if not exists room_tried_at timestamptz;

create or replace function mark_room_tried() returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  update tutor_profiles set room_tried_at = coalesce(room_tried_at, now()) where user_id = auth.uid();
end $$;
revoke execute on function mark_room_tried() from public, anon;
grant execute on function mark_room_tried() to authenticated;

-- One row per tutor: each step done or not, and the share done (0-100). Steps: photo, bio (at least 30 letters),
-- subjects and price, documents, working hours, try the room.
create or replace function tutor_checklists(p_tutor uuid default null)
returns table (tutor_id uuid, photo boolean, bio boolean, subjects boolean, documents boolean, hours boolean, room boolean, pct int)
language sql stable security definer set search_path = public as $$
  select x.user_id, x.photo, x.bio, x.subjects, x.documents, x.hours, x.room,
         (round(100.0 * ((x.photo::int) + (x.bio::int) + (x.subjects::int) + (x.documents::int) + (x.hours::int) + (x.room::int)) / 6))::int
  from (
    select t.user_id,
           coalesce(btrim(p.avatar_url), '') <> '' as photo,
           char_length(btrim(coalesce(t.about, ''))) >= 30 as bio,
           exists (select 1 from tutor_subjects s where s.tutor_id = t.user_id) and coalesce(t.hourly_price, 0) > 0 as subjects,
           exists (select 1 from tutor_documents d where d.tutor_id = t.user_id) as documents,
           exists (select 1 from availability_slots a where a.tutor_id = t.user_id) as hours,
           t.room_tried_at is not null as room
    from tutor_profiles t join profiles p on p.id = t.user_id
    where p_tutor is null or t.user_id = p_tutor
  ) x
$$;
revoke execute on function tutor_checklists(uuid) from public, anon, authenticated;

create or replace function my_tutor_checklist() returns jsonb
language sql stable security definer set search_path = public as $$
  select to_jsonb(c) from tutor_checklists(auth.uid()) c
$$;
revoke execute on function my_tutor_checklist() from public, anon;
grant execute on function my_tutor_checklist() to authenticated;

create or replace function admin_tutor_checklists() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return coalesce((select jsonb_agg(to_jsonb(c)) from tutor_checklists(null) c), '[]');
end $$;
revoke execute on function admin_tutor_checklists() from public, anon;
grant execute on function admin_tutor_checklists() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 10. Report a problem
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists problem_reports (
  id          bigint generated always as identity primary key,
  user_id     uuid references profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  body        text not null check (char_length(body) between 1 and 1000),
  place       text not null default 'account' check (place in ('account', 'lesson_room')),
  shot_path   text,                -- "<user id>/<file>.png" in the private bucket problem-shots
  build       int,
  platform    text,
  device      text,
  network     text,
  last_error  text,
  lesson_id   uuid references lessons(id) on delete set null,
  status      text not null default 'new' check (status in ('new', 'seen', 'done')),
  handled_by  uuid references profiles(id),
  handled_at  timestamptz
);
create index if not exists problem_reports_created on problem_reports (created_at desc);
alter table problem_reports enable row level security;
revoke all on problem_reports from public, anon, authenticated;
drop policy if exists admin_read on problem_reports;
create policy admin_read on problem_reports for select to authenticated using ((select is_admin()));
grant select on problem_reports to authenticated;

-- Blanks anything that looks like a secret: password=..., token / key / secret / bearer values, JWTs (eyJ...),
-- Supabase keys (sb_...), long random strings, and e-mails, links and phone numbers (as the crash reports do).
create or replace function scrub_secrets(p text) returns text
language sql immutable set search_path = public as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
           coalesce(p, ''),
           '(pass(word)?|pwd|token|secret|api[_-]?key|apikey|authorization|bearer|access[_-]?key|refresh[_-]?token)(["'']?\s*[:=]\s*|\s+)\S+', '\1 <hidden>', 'gi'),
           'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)?', '<hidden>', 'g'),
           '\m(sb_(publishable|secret)_|sk_|pk_)[A-Za-z0-9_-]+', '<hidden>', 'g'),
           '[A-Za-z0-9_-]{32,}', '<hidden>', 'g'),
           '[[:alnum:]._%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}', '<email>', 'g'),
           'https?://\S+', '<link>', 'g'),
           '\+?\d[\d\s-]{6,}\d', '<number>', 'g')
$$;
revoke execute on function scrub_secrets(text) from public, anon, authenticated;

create or replace function report_problem(p_body text, p_place text default 'account', p_shot text default null,
  p_build int default null, p_platform text default null, p_device text default null, p_network text default null,
  p_last_error text default null, p_lesson uuid default null) returns bigint
language plpgsql volatile security definer set search_path = public as $$
declare uid uuid := auth.uid(); b text := btrim(coalesce(p_body, '')); nid bigint; shot text := nullif(btrim(coalesce(p_shot, '')), '');
begin
  if uid is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if b = '' then raise exception 'Write a line about the problem'; end if;
  if (select count(*) from problem_reports where user_id = uid and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'Too many reports, please try again later';
  end if;
  -- only a screenshot in the person's own folder
  if shot is not null and split_part(shot, '/', 1) <> uid::text then shot := null; end if;
  insert into problem_reports (user_id, body, place, shot_path, build, platform, device, network, last_error, lesson_id)
  values (uid, left(scrub_secrets(b), 1000), case when p_place = 'lesson_room' then 'lesson_room' else 'account' end, shot,
          p_build, left(p_platform, 20), left(scrub_secrets(p_device), 80), left(p_network, 20),
          nullif(left(scrub_secrets(p_last_error), 1000), ''),
          (select id from lessons where id = p_lesson and uid in (student_id, tutor_id)))
  returning id into nid;
  return nid;
end $$;
revoke execute on function report_problem(text, text, text, int, text, text, text, text, uuid) from public, anon;
grant execute on function report_problem(text, text, text, int, text, text, text, text, uuid) to authenticated;

create or replace function admin_problem_reports(p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
    select r.*, p.full_name as user_name, p.role::text as user_role, l.number as lesson_number
    from problem_reports r left join profiles p on p.id = r.user_id left join lessons l on l.id = r.lesson_id
    order by r.created_at desc limit least(greatest(coalesce(p_limit, 200), 1), 1000)) x), '[]');
end $$;
revoke execute on function admin_problem_reports(int) from public, anon;
grant execute on function admin_problem_reports(int) to authenticated;

create or replace function admin_set_problem_status(p_id bigint, p_status text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  perform require_admin();
  if p_status not in ('new', 'seen', 'done') then raise exception 'Unknown status'; end if;
  update problem_reports set status = p_status, handled_by = auth.uid(), handled_at = now() where id = p_id;
end $$;
revoke execute on function admin_set_problem_status(bigint, text) from public, anon;
grant execute on function admin_set_problem_status(bigint, text) to authenticated;

do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('problem-shots', 'problem-shots', false, 3 * 1024 * 1024, array['image/png', 'image/jpeg'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                                 allowed_mime_types = excluded.allowed_mime_types;
  execute $p$drop policy if exists "problem shots write" on storage.objects$p$;
  execute $p$create policy "problem shots write" on storage.objects for insert to authenticated
    with check (bucket_id = 'problem-shots' and (storage.foldername(name))[1] = (select auth.uid())::text)$p$;
  execute $p$drop policy if exists "problem shots read" on storage.objects$p$;
  execute $p$create policy "problem shots read" on storage.objects for select to authenticated
    using (bucket_id = 'problem-shots' and (select public.is_admin()))$p$;
end $$;

-- The Today page gains the problem reports (same inputs, same parts as before, one more count and list).
create or replace function admin_today_problems(p_since timestamptz) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'count', (select count(*) from problem_reports where created_at >= p_since),
    'new', (select count(*) from problem_reports where status = 'new'),
    'list', coalesce((select jsonb_agg(to_jsonb(x) order by x.at desc) from (
      select r.id, r.created_at as at, left(r.body, 160) as body, r.place, r.platform, r.build, r.status,
             coalesce(p.full_name, '') as who
      from problem_reports r left join profiles p on p.id = r.user_id
      where r.created_at >= p_since order by r.created_at desc limit 5) x), '[]'))
$$;
revoke execute on function admin_today_problems(timestamptz) from public, anon, authenticated;

-- admin_today from part A, with the problems added (same inputs, one more part).
create or replace function admin_today(p_hours int default 24) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare since timestamptz := now() - make_interval(hours => least(greatest(coalesce(p_hours, 24), 1), 168)); res jsonb;
begin
  perform require_admin();
  with
  pay as (
    select py.id, py.created_at, py.amount, py.method::text as method, py.status::text as status, p.full_name as who
    from payments py join profiles p on p.id = py.user_id
    where py.status in ('pending', 'under_review')
  ),
  bk as (
    select l.id, l.number, n.created_at as at, case n.title when 'Booking declined' then 'refused' else 'expired' end as kind,
           s.full_name as student, t.full_name as tutor, l.cancel_reason as reason
    from notifications n
    join lessons l on l.id = (n.data->>'lesson_id')::uuid and n.user_id = l.student_id
    join profiles s on s.id = l.student_id join profiles t on t.id = l.tutor_id
    where n.title in ('Booking declined', 'Booking request expired') and n.created_at >= since
  ),
  calls as (
    select e.created_at as at, 'failed' as kind, coalesce(p.full_name, '') as who, left(e.message, 200) as detail,
           e.platform, e.build
    from app_errors e left join profiles p on p.id = e.user_id
    where e.context = 'call' and e.created_at >= since
    union all
    select n.created_at, 'missed', p.full_name, 'from ' || n.body, null, null
    from notifications n join profiles p on p.id = n.user_id
    where n.title = 'Missed call' and n.data->>'type' = 'missed_call' and n.created_at >= since
  ),
  crash as (
    select e.id, e.created_at as at, e.build, e.platform, left(e.message, 200) as message, coalesce(p.full_name, '') as who
    from app_errors e left join profiles p on p.id = e.user_id
    where coalesce(e.context, '') <> 'call' and e.created_at >= since
  ),
  fl as (
    select f.id, f.created_at as at, f.kind, coalesce(p.full_name, '') as sender, left(f.excerpt, 160) as excerpt, f.status
    from message_flags f left join profiles p on p.id = f.sender_id
    where f.created_at >= since
  ),
  rep as (
    select r.id, r.created_at as at, r.target_type, left(r.reason, 160) as reason, r.status::text as status, p.full_name as reporter
    from reports r join profiles p on p.id = r.reporter_id
    where r.created_at >= since
  ),
  lv as (
    select r.id, r.created_at as at, p.full_name as student, r.subject_id, left(coalesce(r.body, ''), 120) as body
    from live_requests r join profiles p on p.id = r.student_id
    where r.status = 'open' and r.expires_at > now()
  ),
  inv as (
    select i.id, i.created_at as at, a.full_name as inviter, f.full_name as friend, i.flags, i.status
    from invite_redemptions i join profiles a on a.id = i.inviter_id join profiles f on f.id = i.friend_id
    where (cardinality(i.flags) > 0 or not i.discount_ok) and i.created_at >= since
  )
  select jsonb_build_object(
    'since', since, 'hours', extract(epoch from now() - since) / 3600,
    'counts', jsonb_build_object(
      'payments_waiting', (select count(*) from pay),
      'bookings_refused', (select count(*) from bk where kind = 'refused'),
      'bookings_expired', (select count(*) from bk where kind = 'expired'),
      'calls_failed', (select count(*) from calls where kind = 'failed'),
      'calls_missed', (select count(*) from calls where kind = 'missed'),
      'crashes', (select count(*) from crash),
      'contact_flags', (select count(*) from fl),
      'contact_flags_new', (select count(*) from fl where status = 'new'),
      'user_reports', (select count(*) from rep),
      'user_reports_open', (select count(*) from rep where status = 'open'),
      'live_waiting', (select count(*) from lv),
      'invite_flags', (select count(*) from inv)),
    'payments', (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at), '[]') from (select * from pay order by created_at limit 5) x),
    'bookings', (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from bk order by at desc limit 5) x),
    'calls',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from calls order by at desc limit 5) x),
    'crashes',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from crash order by at desc limit 5) x),
    'flags',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from fl order by at desc limit 5) x),
    'reports',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from rep order by at desc limit 5) x),
    'live',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.at), '[]') from (select * from lv order by at limit 5) x),
    'problems', admin_today_problems(since),
    'invites',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from inv order by at desc limit 5) x)
  ) into res;
  return res;
end $$;
revoke execute on function admin_today(int) from public, anon;
grant execute on function admin_today(int) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 11. Monthly export for the accountant (admins only)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_export_month(p_kind text, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a timestamptz; b timestamptz; rate numeric; res jsonb;
begin
  perform require_admin();
  if p_month is null then raise exception 'Pick a month'; end if;
  a := (date_trunc('month', p_month)::date)::timestamp at time zone 'Asia/Damascus';
  b := ((date_trunc('month', p_month) + interval '1 month')::date)::timestamp at time zone 'Asia/Damascus';
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into rate from app_settings where key = 'usd_to_syp';
  if p_kind = 'bookings' then
    select coalesce(jsonb_agg(x order by x->>'starts_at'), '[]') into res from (
      select jsonb_build_object('lesson', l.number, 'booked_at', to_char(l.created_at at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI'),
        'starts_at', to_char(l.starts_at at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI'), 'minutes', l.duration_min,
        'status', l.status, 'student', s.full_name, 'tutor', t.full_name, 'subject', sub.name_en,
        'price_usd', l.price, 'student_paid_usd', l.price - coalesce(l.invite_discount, 0), 'commission_usd', l.commission,
        'tutor_share_usd', l.price - l.commission, 'package', l.package_id is not null, 'trial', coalesce(l.is_trial, false),
        'cancel_reason', l.cancel_reason) as x
      from lessons l join profiles s on s.id = l.student_id join profiles t on t.id = l.tutor_id left join subjects sub on sub.id = l.subject_id
      where l.starts_at >= a and l.starts_at < b) q;
  elsif p_kind = 'payments' then
    select coalesce(jsonb_agg(x order by x->>'created_at'), '[]') into res from (
      select jsonb_build_object('payment', py.id, 'created_at', to_char(py.created_at at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI'),
        'paid_at', to_char(py.paid_at at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI'), 'person', p.full_name,
        'method', py.method, 'status', py.status, 'amount_usd', py.amount, 'currency', py.currency, 'reference', coalesce(py.reference, py.provider_ref),
        'lesson', l.number, 'package', py.package_id is not null, 'purpose', py.purpose) as x
      from payments py join profiles p on p.id = py.user_id left join lessons l on l.id = py.lesson_id
      where py.created_at >= a and py.created_at < b) q;
  elsif p_kind = 'earnings' then
    select coalesce(jsonb_agg(x order by x->>'at'), '[]') into res from (
      select jsonb_build_object('at', to_char(w.created_at at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI'), 'tutor', p.full_name,
        'kind', w.kind, 'amount_usd', w.amount, 'lesson', l.number, 'note', w.note) as x
      from wallet_transactions w join profiles p on p.id = w.user_id left join lessons l on l.id = w.lesson_id
      where w.kind in ('earning', 'payout') and p.role = 'tutor' and w.created_at >= a and w.created_at < b) q;
  elsif p_kind = 'refunds' then
    select coalesce(jsonb_agg(x order by x->>'at'), '[]') into res from (
      select jsonb_build_object('at', to_char(w.created_at at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI'), 'person', p.full_name,
        'amount_usd', w.amount, 'lesson', l.number, 'package', w.package_id is not null, 'note', w.note) as x
      from wallet_transactions w join profiles p on p.id = w.user_id left join lessons l on l.id = w.lesson_id
      where w.kind = 'refund' and w.created_at >= a and w.created_at < b) q;
  else
    raise exception 'Unknown export';
  end if;
  return jsonb_build_object('kind', p_kind, 'month', to_char(p_month, 'YYYY-MM'), 'usd_to_syp', rate, 'rows', res);
end $$;
revoke execute on function admin_export_month(text, date) from public, anon;
grant execute on function admin_export_month(text, date) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- Arabic for the new messages (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2501, 'Write a line about the problem', 'اكتب سطراً عن المشكلة'),
  (2502, 'Too many reports, please try again later', 'بلاغات كثيرة، حاول لاحقاً'),
  (2503, 'Unknown status', 'حالة غير معروفة'),
  (2504, 'Pick a month', 'اختر شهراً'),
  (2505, 'Unknown export', 'قائمة تصدير غير معروفة')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
