-- Batch 3 (9 Dec 2026): account and look.
--   3.3  change the year of birth from Edit profile (under 18 → 18+ waits for a parent / admin approval)
--   05.3 curricula offered at launch (hidden ones stay for tutors who chose them)
--   3.4  the app font (Tajawal, or IBM Plex Sans Arabic)
--   8.4  tutor search: filter by study level and curriculum
-- Safe to run more than once; deletes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 3.3 Year of birth changes
-- ─────────────────────────────────────────────────────────────────────────────
-- Every change is kept: done at once by the user ('self'), or waiting for the linked parent / an admin.
create table if not exists age_changes (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references profiles(id) on delete cascade,
  old_year    int,
  new_year    int not null check (new_year between 1900 and 2100),
  approver    text not null check (approver in ('self', 'parent', 'admin')),
  status      text not null default 'waiting' check (status in ('waiting', 'approved', 'refused', 'cancelled')),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid references profiles(id) on delete set null
);
create unique index if not exists age_changes_one_waiting on age_changes (user_id) where status = 'waiting';
create index if not exists age_changes_user on age_changes (user_id, created_at desc);
alter table age_changes enable row level security;
revoke all on age_changes from public, anon, authenticated;
grant select on age_changes to authenticated;
drop policy if exists own_read on age_changes;
create policy own_read on age_changes for select to authenticated using (
  user_id = (select auth.uid())
  or (select is_admin())
  or exists (select 1 from parent_links pl where pl.student_id = age_changes.user_id
             and pl.parent_id = (select auth.uid()) and pl.status = 'approved'));

-- The once-only rule of Round E stays for direct updates; the two functions below may change it.
create or replace function guard_birth_year() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.birth_year is not distinct from old.birth_year then return new; end if;
  if coalesce(current_setting('dars.age_change', true), '') = 'on' then return new; end if; -- Batch 3: checked change
  if current_user in ('authenticated', 'anon') and not is_admin() then
    if old.birth_year is not null then raise exception 'Your year of birth is already saved. Contact Dars to change it'; end if;
    if new.role in ('tutor', 'parent') and extract(year from now())::int - new.birth_year <= 18 then
      raise exception 'Tutor and parent accounts are for adults (18+)';
    end if;
    if extract(year from now())::int - new.birth_year <= 12 then
      raise exception 'Students under 13 use Dars through a parent''s account. Ask your parent to add you as a child';
    end if;
  end if;
  return new;
end $$;

create or replace function _set_birth_year(p_user uuid, p_year int) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('dars.age_change', 'on', true);
  update profiles set birth_year = p_year where id = p_user;
  perform set_config('dars.age_change', '', true);
end $$;
revoke execute on function _set_birth_year(uuid, int) from public, anon, authenticated;

-- Edit profile → year of birth. Returns {"saved": true} or {"waiting": true, "approver": "parent" | "admin"}.
create or replace function change_birth_year(p_year int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  u uuid := auth.uid(); p profiles%rowtype; y int := extract(year from now())::int;
  was_minor boolean; now_minor boolean; who text; par uuid;
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if p_year is null or p_year < 1900 or p_year > y then raise exception 'Choose a valid year of birth'; end if;
  select * into p from profiles where id = u;
  if p.birth_year is not distinct from p_year then return jsonb_build_object('saved', true); end if;
  if y - p_year <= 12 then
    raise exception 'Students under 13 use Dars through a parent''s account. Ask your parent to add you as a child';
  end if;
  if p.role in ('tutor', 'parent') and y - p_year <= 18 then raise exception 'Tutor and parent accounts are for adults (18+)'; end if;
  if exists (select 1 from age_changes where user_id = u and status = 'waiting') then
    raise exception 'Your last change of the year of birth is still waiting for approval';
  end if;
  -- first time: saved at once (the sign-up rule of Round E)
  if p.birth_year is null then
    perform _set_birth_year(u, p_year);
    insert into age_changes (user_id, old_year, new_year, approver, status, decided_at, decided_by)
      values (u, null, p_year, 'self', 'approved', now(), u);
    return jsonb_build_object('saved', true);
  end if;
  if exists (select 1 from age_changes where user_id = u and status = 'approved' and old_year is not null
             and decided_at > now() - interval '30 days') then
    raise exception 'You can change your year of birth once every 30 days';
  end if;
  was_minor := y - p.birth_year <= 18;
  now_minor := y - p_year <= 18;
  if p.role = 'student' and was_minor and not now_minor then
    -- under 18 → 18+: the old year stays until the linked parent (or an admin) approves
    select parent_id into par from parent_links where student_id = u and status = 'approved';
    who := case when par is null then 'admin' else 'parent' end;
    insert into age_changes (user_id, old_year, new_year, approver) values (u, p.birth_year, p_year, who);
    if par is not null then
      perform push_notification(par, 'Age change to approve',
        coalesce(nullif(p.full_name, ''), 'Your child') || ' asked to change the year of birth to ' || p_year,
        jsonb_build_object('type', 'age_change', 'user_id', u));
    end if;
    perform audit('age_change_requested', u::text, jsonb_build_object('old', p.birth_year, 'new', p_year, 'approver', who));
    return jsonb_build_object('waiting', true, 'approver', who);
  end if;
  perform _set_birth_year(u, p_year);
  insert into age_changes (user_id, old_year, new_year, approver, status, decided_at, decided_by)
    values (u, p.birth_year, p_year, 'self', 'approved', now(), u);
  perform audit('age_changed', u::text, jsonb_build_object('old', p.birth_year, 'new', p_year));
  return jsonb_build_object('saved', true);
end $$;
revoke execute on function change_birth_year(int) from public, anon;
grant execute on function change_birth_year(int) to authenticated;

-- The user takes back a waiting change.
create or replace function cancel_age_change() returns void
language sql security definer set search_path = public as $$
  update age_changes set status = 'cancelled', decided_at = now(), decided_by = auth.uid()
  where user_id = auth.uid() and status = 'waiting';
$$;
revoke execute on function cancel_age_change() from public, anon;
grant execute on function cancel_age_change() to authenticated;

-- The linked parent (for 'parent' requests) or an admin (any request) approves or refuses.
create or replace function decide_age_change(p_id bigint, p_approve boolean) returns void
language plpgsql security definer set search_path = public as $$
declare r age_changes%rowtype; u uuid := auth.uid(); ok boolean;
begin
  select * into r from age_changes where id = p_id for update;
  if r.id is null or r.status <> 'waiting' then raise exception 'This request is no longer waiting'; end if;
  ok := is_admin() or (r.approver = 'parent' and is_active_user() and exists (
          select 1 from parent_links where student_id = r.user_id and parent_id = u and status = 'approved'));
  if not ok then raise exception 'Only the linked parent or Dars can decide this' using errcode = '42501'; end if;
  update age_changes set status = case when p_approve then 'approved' else 'refused' end,
         decided_at = now(), decided_by = u where id = p_id;
  if p_approve then perform _set_birth_year(r.user_id, r.new_year); end if;
  perform push_notification(r.user_id,
    case when p_approve then 'Year of birth changed' else 'Year of birth not changed' end,
    case when p_approve then 'Your year of birth is now ' || r.new_year
         else 'Your request to change the year of birth to ' || r.new_year || ' was refused' end,
    jsonb_build_object('type', 'age_change'));
  perform audit(case when p_approve then 'age_change_approved' else 'age_change_refused' end, r.user_id::text,
                jsonb_build_object('id', p_id, 'new', r.new_year));
end $$;
revoke execute on function decide_age_change(bigint, boolean) from public, anon;
grant execute on function decide_age_change(bigint, boolean) to authenticated;

-- Admin → Age changes: the waiting ones (and the last 100 decided).
drop view if exists admin_age_changes;
create view admin_age_changes with (security_invoker = true) as
  select a.id, a.user_id, p.full_name, p.role::text as role, a.old_year, a.new_year, a.approver, a.status,
         a.created_at, a.decided_at, d.full_name as decided_by_name,
         (select pp.full_name from parent_links pl join profiles pp on pp.id = pl.parent_id
           where pl.student_id = a.user_id and pl.status = 'approved') as parent_name
  from age_changes a
  join profiles p on p.id = a.user_id
  left join profiles d on d.id = a.decided_by
  where a.approver <> 'self' and (select is_admin());
grant select on admin_age_changes to authenticated;

insert into server_texts (id, pattern, ar) values
  (1201, 'Choose a valid year of birth', 'اختر سنة ميلاد صحيحة'),
  (1202, 'Your last change of the year of birth is still waiting for approval', 'طلبك السابق لتغيير سنة الميلاد ما زال بانتظار الموافقة'),
  (1203, 'You can change your year of birth once every 30 days', 'يمكنك تغيير سنة الميلاد مرة واحدة كل 30 يوماً'),
  (1204, 'This request is no longer waiting', 'هذا الطلب لم يعد بانتظار القرار'),
  (1205, 'Only the linked parent or Dars can decide this', 'هذا القرار لوليّ الأمر المرتبط أو لفريق درس فقط'),
  (1206, 'Age change to approve', 'تغيير عمر بانتظار موافقتك'),
  (1207, '(.+) asked to change the year of birth to (\d+)', '\1 طلب تغيير سنة الميلاد إلى \2'),
  (1208, 'Year of birth changed', 'تم تغيير سنة الميلاد'),
  (1209, 'Year of birth not changed', 'لم يتم تغيير سنة الميلاد'),
  (1210, 'Your year of birth is now (\d+)', 'سنة ميلادك الآن \1'),
  (1211, 'Your request to change the year of birth to (\d+) was refused', 'رُفض طلبك تغيير سنة الميلاد إلى \1'),
  (1212, 'Sign in first', 'سجّل الدخول أولاً')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;

-- ─────────────────────────────────────────────────────────────────────────────
-- 05.3 Curricula offered at launch (owner, 10 Dec: Syrian, IGCSE, IB, Other) and 3.4 the app font (Tajawal).
-- Both are settings, changed in Admin → Settings (with "last change: name · time"). A hidden curriculum stays
-- for the tutors and students who chose it. A second run keeps whatever the admin has set since.
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values
  ('hidden_curricula', '["saudi", "uae", "egyptian", "jordanian", "american"]'::jsonb),
  ('app_font', '"tajawal"'::jsonb)
on conflict (key) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8.4 Tutor search: study level and curriculum. A tutor with no level prices / no curricula teaches all.
-- The old signature is replaced (old apps call it with fewer named arguments, which still match).
-- ─────────────────────────────────────────────────────────────────────────────
drop function if exists search_tutors(text, text, text, numeric, numeric, text, int, int, boolean, boolean, boolean, boolean, text[]);
drop function if exists search_tutors(text, text, text, numeric, numeric, text, int, int, boolean, boolean, boolean, boolean, text[], text, text); -- re-run after Batch 3-fix2
create or replace function search_tutors(
  p_query      text    default null,
  p_subject    text    default null,
  p_gender     text    default null,
  p_price_min  numeric default null,
  p_price_max  numeric default null,
  p_sort       text    default 'best',
  p_limit      int     default 30,
  p_offset     int     default 0,
  p_available  boolean default false,
  p_instant    boolean default false,
  p_packages   boolean default false,
  p_in_person  boolean default false,
  p_interests  text[]  default null,
  p_level      text    default null,   -- Batch 3: teaches this study level
  p_curriculum text    default null    -- Batch 3: knows this curriculum
) returns table (
  id uuid, full_name text, avatar_url text, gender text, country text, headline text,
  years_experience int, languages jsonb, teaches_online boolean, teaches_in_person boolean,
  hourly_price numeric, currency text, max_package_discount int, instant_booking boolean,
  cancel_hours int, available_now boolean, rating_avg numeric, rating_count int, hours_taught numeric,
  video_url text, is_new boolean, subject_ids text[], students bigint,
  total_count bigint
)
language sql stable security definer set search_path = public as $$
  with q as (
    select nullif(replace(replace(replace(dars_norm(trim(p_query)), '\', '\\'), '%', '\%'), '_', '\_'), '') as q
  ), m as (
    select t.user_id, p.full_name, p.avatar_url, p.gender, p.country, t.headline, t.years_experience, t.languages,
           t.teaches_online, t.teaches_in_person, t.hourly_price, t.currency, t.max_package_discount, t.instant_booking,
           t.cancel_hours, t.available_now and (t.dnd_until is null or t.dnd_until < now()) as available_now,
           t.rating_avg, t.rating_count, round(t.minutes_taught::numeric / 60.0) as hours_taught, t.video_url,
           t.verified_at > now() - interval '30 days' as is_new
    from tutor_profiles t
    join profiles p on p.id = t.user_id
    cross join q
    where t.verification = 'approved' and p.status = 'active'
      and (p_subject is null or p_subject = ''
           or exists (select 1 from tutor_subjects s where s.tutor_id = t.user_id and s.subject_id = p_subject))
      and (p_gender is null or p_gender in ('', 'all') or p.gender = p_gender)
      and (p_price_min is null or t.hourly_price >= p_price_min)
      and (p_price_max is null or t.hourly_price <= p_price_max)
      and (not coalesce(p_available, false) or (t.available_now and (t.dnd_until is null or t.dnd_until < now())))
      and (not coalesce(p_instant, false) or t.instant_booking)
      and (not coalesce(p_packages, false) or coalesce(t.max_package_discount, 0) > 0)
      and (not coalesce(p_in_person, false) or t.teaches_in_person)
      and (p_level is null or p_level in ('', 'all')
           or not exists (select 1 from tutor_level_prices lp where lp.tutor_id = t.user_id)
           or exists (select 1 from tutor_level_prices lp where lp.tutor_id = t.user_id and lp.level_id = p_level))
      and (p_curriculum is null or p_curriculum in ('', 'all')
           or not exists (select 1 from tutor_curricula tc where tc.tutor_id = t.user_id)
           or exists (select 1 from tutor_curricula tc where tc.tutor_id = t.user_id and tc.curriculum_id = p_curriculum))
      and (q.q is null or dars_norm(concat_ws(' ', p.full_name, t.headline,
            (select string_agg(s.name_ar || ' ' || s.name_en, ' ') from tutor_subjects ts join subjects s on s.id = ts.subject_id
              where ts.tutor_id = t.user_id))) like '%' || q.q || '%')
  ), r as (
    select m.*, count(*) over () as total_count,
           row_number() over (order by
             case when p_sort = 'price' then m.hourly_price end asc nulls last,
             case when p_sort = 'rating' then m.rating_avg end desc nulls last,
             case when p_sort = 'rating' then m.rating_count end desc nulls last,
             case when coalesce(p_sort, 'best') not in ('price', 'rating') then
               coalesce(m.rating_avg, 0) * 6 + case when m.available_now then 4 else 0 end
               + 8 * (select count(*) from tutor_subjects s where s.tutor_id = m.user_id and s.subject_id = any (coalesce(p_interests, '{}')))
             end desc nulls last,
             m.rating_count desc nulls last,
             m.user_id) as n
    from m
  )
  select r.user_id, r.full_name, r.avatar_url, r.gender, r.country, r.headline, r.years_experience, r.languages,
         r.teaches_online, r.teaches_in_person, r.hourly_price, r.currency, r.max_package_discount, r.instant_booking,
         r.cancel_hours, r.available_now, r.rating_avg, r.rating_count, r.hours_taught, r.video_url, r.is_new,
         coalesce((select array_agg(s.subject_id order by s.subject_id) from tutor_subjects s where s.tutor_id = r.user_id), '{}'),
         (select count(distinct l.student_id) from lessons l where l.tutor_id = r.user_id and l.status = 'delivered'),
         r.total_count
  from r
  where r.n > greatest(coalesce(p_offset, 0), 0)
    and r.n <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 30), 1), 50)
  order by r.n
$$;
grant execute on function search_tutors(text, text, text, numeric, numeric, text, int, int, boolean, boolean, boolean, boolean, text[], text, text) to anon, authenticated;
