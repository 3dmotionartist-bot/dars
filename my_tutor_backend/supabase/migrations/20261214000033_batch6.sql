-- Batch 6 (14 Dec 2026): tutor page and booking.
--   9.5  «ماذا يحدث في الدرس الأول؟» — a text the tutor writes for the profile (reviewed like the "about" text)
--   9.5  «تم التحقق من السجل» — a badge the Dars team switches on after checking the tutor's record
--   12.2 lessons that start at quarter or half hours — the tutor's choice (on the hour stays the default)
-- Safe to run more than once; deletes no data. Old app versions keep working: they ignore the new columns
-- and keep offering whole-hour starts, which are still valid starts for every choice.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. New columns on the tutor profile
-- ─────────────────────────────────────────────────────────────────────────────
alter table tutor_profiles add column if not exists first_lesson_text text not null default ''
  check (char_length(first_lesson_text) <= 1000);
alter table tutor_profiles add column if not exists record_checked_at timestamptz;
-- Minutes between the start times a student can choose: 60 = on the hour, 30 = also half hours, 15 = quarters.
alter table tutor_profiles add column if not exists start_step int not null default 60
  check (start_step in (15, 30, 60));

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Only Dars sets the record check (same guard as verification and ratings, one more field).
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function guard_tutor_update() returns trigger
language plpgsql as $$
begin
  if current_user in ('authenticated', 'anon') and not is_admin() and (
       new.verification      is distinct from old.verification
    or new.rejection_reason  is distinct from old.rejection_reason
    or new.verified_at       is distinct from old.verified_at
    or new.rating_avg        is distinct from old.rating_avg
    or new.rating_count      is distinct from old.rating_count
    or new.minutes_taught    is distinct from old.minutes_taught
    or new.commission_rate   is distinct from old.commission_rate
    or new.record_checked_at is distinct from old.record_checked_at) then
    raise exception 'These tutor fields are managed by Dars';
  end if;
  -- Once approved, price/subject edits are allowed but the profile stays approved.
  return new;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The first-lesson text is public, so an approved tutor's change waits for the admin like the "about"
--    text (Round E #18). Same functions as Round E with one more field.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function hold_tutor_profile_edit() returns trigger
language plpgsql set search_path = public as $$
declare c jsonb := '{}';
begin
  if not tutor_edit_held(old.user_id) then return new; end if;
  if new.headline is distinct from old.headline then c := c || jsonb_build_object('headline', new.headline); new.headline := old.headline; end if;
  if new.about is distinct from old.about then c := c || jsonb_build_object('about', new.about); new.about := old.about; end if;
  if new.video_url is distinct from old.video_url then c := c || jsonb_build_object('video_url', new.video_url); new.video_url := old.video_url; end if;
  if new.hourly_price is distinct from old.hourly_price then c := c || jsonb_build_object('hourly_price', new.hourly_price); new.hourly_price := old.hourly_price; end if;
  if new.first_lesson_text is distinct from old.first_lesson_text then
    c := c || jsonb_build_object('first_lesson_text', new.first_lesson_text); new.first_lesson_text := old.first_lesson_text;
  end if;
  perform hold_tutor_change(old.user_id, c);
  return new;
end $$;

create or replace function admin_review_tutor_changes(p_tutor uuid, p_approve boolean, p_reason text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare c jsonb; e record;
begin
  perform require_admin();
  select changes into c from tutor_pending_changes where tutor_id = p_tutor for update;
  if not found then raise exception 'No changes waiting'; end if;
  if not p_approve and coalesce(btrim(p_reason), '') = '' then raise exception 'Write the reason for the tutor'; end if;
  if p_approve then
    update tutor_profiles set
      headline          = case when c ? 'headline' then c->>'headline' else headline end,
      about             = case when c ? 'about' then c->>'about' else about end,
      video_url         = case when c ? 'video_url' then c->>'video_url' else video_url end,
      hourly_price      = case when c ? 'hourly_price' then (c->>'hourly_price')::numeric else hourly_price end,
      first_lesson_text = case when c ? 'first_lesson_text' then coalesce(c->>'first_lesson_text', '') else first_lesson_text end
    where user_id = p_tutor;
    if c ? 'full_name' then update profiles set full_name = c->>'full_name' where id = p_tutor; end if;
    for e in select key, value from jsonb_each(coalesce(c->'level_prices', '{}')) loop
      insert into tutor_level_prices (tutor_id, level_id, price) values (p_tutor, e.key, (e.value #>> '{}')::numeric)
      on conflict (tutor_id, level_id) do update set price = excluded.price;
    end loop;
    perform push_notification(p_tutor, 'Profile changes approved', 'Your changes are now on your public profile.', jsonb_build_object('tutor_changes', 'approved'));
  else
    perform push_notification(p_tutor, 'Profile changes not approved', btrim(p_reason), jsonb_build_object('tutor_changes', 'rejected'));
  end if;
  delete from tutor_pending_changes where tutor_id = p_tutor;
  perform audit('tutor_changes', p_tutor::text, jsonb_build_object('approved', p_approve, 'changes', c, 'reason', p_reason));
end $$;
revoke execute on function admin_review_tutor_changes(uuid, boolean, text) from public, anon;
grant execute on function admin_review_tutor_changes(uuid, boolean, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Admin: switch the «تم التحقق من السجل» badge on or off (kept in the audit log).
--    On keeps the first date it was checked; off clears it.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_set_record_checked(p_tutor uuid, p_checked boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  perform require_admin();
  update tutor_profiles
     set record_checked_at = case when coalesce(p_checked, false) then coalesce(record_checked_at, now()) else null end
   where user_id = p_tutor;
  if not found then raise exception 'Tutor not found'; end if;
  perform audit('tutor_record_check', p_tutor::text, jsonb_build_object('checked', coalesce(p_checked, false)));
end $$;
revoke execute on function admin_set_record_checked(uuid, boolean) from public, anon;
grant execute on function admin_set_record_checked(uuid, boolean) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Public profile: the first-lesson text and the badge (columns added at the end of the view, so the
--    view is replaced in place and old apps that read it see the same columns as before).
-- ─────────────────────────────────────────────────────────────────────────────
create or replace view public_tutors as
select t.user_id as id, p.full_name, p.avatar_url, p.gender, p.country,
       t.headline, t.about, t.years_experience, t.languages, t.teaches_online, t.teaches_in_person,
       t.hourly_price, t.currency, t.max_package_discount, t.instant_booking, t.cancel_hours,
       t.available_now and (t.dnd_until is null or t.dnd_until < now()) as available_now,
       t.rating_avg, t.rating_count, round(t.minutes_taught / 60.0) as hours_taught, t.video_url,
       (t.verified_at > now() - interval '30 days') as is_new,
       coalesce((select array_agg(subject_id order by subject_id) from tutor_subjects s where s.tutor_id = t.user_id), '{}') as subject_ids,
       coalesce((select array_agg(curriculum_id) from tutor_curricula c where c.tutor_id = t.user_id), '{}') as curriculum_ids,
       (select count(distinct student_id) from lessons l where l.tutor_id = t.user_id and l.status = 'delivered') as students,
       t.trial_price,
       t.first_lesson_text,
       (t.record_checked_at is not null) as record_checked
from tutor_profiles t join profiles p on p.id = t.user_id
where t.verification = 'approved' and p.status = 'active';
grant select on public_tutors to anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Booking: the schedule tells the app which start times to offer (start_step). Same function as before
--    with one more key; old apps ignore it.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function tutor_schedule(p_tutor uuid, p_from timestamptz default now(), p_to timestamptz default now() + interval '15 days')
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'tz_offset', (select tz_offset_min from tutor_profiles where user_id = p_tutor),
    'start_step', coalesce((select start_step from tutor_profiles where user_id = p_tutor), 60),
    'slots', coalesce((select jsonb_agg(jsonb_build_object('weekday', weekday, 'start', to_char(start_time, 'HH24:MI'), 'end', to_char(end_time, 'HH24:MI')) order by weekday, start_time)
                       from availability_slots where tutor_id = p_tutor), '[]'::jsonb),
    'busy', coalesce((select jsonb_agg(jsonb_build_object('start', starts_at, 'end', starts_at + make_interval(mins => duration_min)))
                      from lessons where tutor_id = p_tutor and status in ('pending_payment', 'confirmed')
                        and starts_at < p_to and starts_at + make_interval(mins => duration_min) > p_from), '[]'::jsonb));
$$;
grant execute on function tutor_schedule(uuid, timestamptz, timestamptz) to anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. Admin list of tutors: built from tp.*, which Postgres fixes when the view is made, so it is made again
--    to show the new columns (same definition as Round E).
-- ─────────────────────────────────────────────────────────────────────────────
drop view if exists admin_tutors;
create view admin_tutors with (security_invoker = true) as
select tp.*, p.full_name, p.phone, p.email, p.city, p.country, p.status as account_status, p.created_at as joined_at,
       coalesce((select array_agg(subject_id) from tutor_subjects s where s.tutor_id = tp.user_id), '{}') as subject_ids,
       p.avatar_url,
       coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'file_path', d.file_path, 'created_at', d.created_at)
                                  order by d.created_at)
                 from tutor_documents d where d.tutor_id = tp.user_id), '[]') as documents,
       pc.changes as pending_changes, pc.submitted_at as pending_since
from tutor_profiles tp
join profiles p on p.id = tp.user_id
left join tutor_pending_changes pc on pc.tutor_id = tp.user_id;
grant select on admin_tutors to authenticated;
