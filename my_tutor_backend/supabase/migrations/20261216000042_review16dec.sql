-- Review of 16 Dec 2026 — two security advisor findings. Safe to run twice. Deletes no data. Older builds keep working:
-- public_tutors keeps exactly the same name, columns, column types and rows.
--
-- 1. ERROR security_definer_view on public.public_tutors.
--    The view shows only public columns of approved, active tutors (name, photo, gender, country, headline, about,
--    experience, languages, online / in person, price, currency, package discount, instant booking, cancel hours,
--    available now, rating, hours taught, video, new, subjects, curricula, student count, trial price, first-lesson
--    text, record checked). No phone, email, birth year, ID or certificate files, commission, rejection reason, CV or
--    LinkedIn.
--    It can't simply become security_invoker with a public read policy: Round E removed public reads of
--    tutor_profiles on purpose (commission, rejection reason, CV, LinkedIn are in the same rows), profiles holds phone
--    and email, and the student count reads lessons. Row Level Security picks rows, not columns, so a read policy on
--    those tables would let anyone read the private columns directly.
--    So the safe-columns query moves, unchanged, into a view in a new schema `private` that the API does not serve
--    (only `public` is exposed), and public.public_tutors becomes a security_invoker view that reads it. Visitors and
--    signed-in users get the same rows as before; filters like id = … still reach the tables (no extra work); the
--    API offers no new endpoint. Write rights on public_tutors (never usable on this view) are removed.
-- 2. WARN function_search_path_mutable on 9 small functions: each gets a fixed search_path. Their code is unchanged.

-- ── 1. public_tutors ─────────────────────────────────────────────────────────────────────────────────────────────
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated, service_role;

-- Same query as public.public_tutors since batch 6 (20261214000033_batch6.sql). Owner rights: reads the tables directly.
create or replace view private.tutor_cards as
select t.user_id as id, p.full_name, p.avatar_url, p.gender, p.country,
       t.headline, t.about, t.years_experience, t.languages, t.teaches_online, t.teaches_in_person,
       t.hourly_price, t.currency, t.max_package_discount, t.instant_booking, t.cancel_hours,
       t.available_now and (t.dnd_until is null or t.dnd_until < now()) as available_now,
       t.rating_avg, t.rating_count, round(t.minutes_taught / 60.0) as hours_taught, t.video_url,
       (t.verified_at > now() - interval '30 days') as is_new,
       coalesce((select array_agg(s.subject_id order by s.subject_id) from tutor_subjects s where s.tutor_id = t.user_id), '{}') as subject_ids,
       coalesce((select array_agg(c.curriculum_id) from tutor_curricula c where c.tutor_id = t.user_id), '{}') as curriculum_ids,
       (select count(distinct l.student_id) from lessons l where l.tutor_id = t.user_id and l.status = 'delivered') as students,
       t.trial_price,
       t.first_lesson_text,
       (t.record_checked_at is not null) as record_checked
from tutor_profiles t join profiles p on p.id = t.user_id
where t.verification = 'approved' and p.status = 'active';
comment on view private.tutor_cards is
  'Public tutor cards (safe columns of approved, active tutors). Read only through public.public_tutors.';
revoke all on private.tutor_cards from public, anon, authenticated, service_role;
grant select on private.tutor_cards to anon, authenticated, service_role;

create or replace view public.public_tutors with (security_invoker = on) as
select id, full_name, avatar_url, gender, country, headline, about, years_experience, languages, teaches_online,
       teaches_in_person, hourly_price, currency, max_package_discount, instant_booking, cancel_hours, available_now,
       rating_avg, rating_count, hours_taught, video_url, is_new, subject_ids, curriculum_ids, students, trial_price,
       first_lesson_text, record_checked
from private.tutor_cards;
alter view public.public_tutors set (security_invoker = on);
revoke insert, update, delete, truncate, references, trigger on public.public_tutors from public, anon, authenticated;
grant select on public.public_tutors to anon, authenticated, service_role;

-- ── 2. Fixed search_path on the 9 functions the advisor lists ──────────────────────────────────────────────────────
-- (A later "create or replace function" of one of these must keep "set search_path = public, pg_temp".)
alter function public.guard_profile_update() set search_path = public, pg_temp;
alter function public.guard_tutor_update() set search_path = public, pg_temp;
alter function public.is_service() set search_path = public, pg_temp;
alter function public.pay_method_text(text, boolean) set search_path = public, pg_temp;
alter function public.quiz_band(integer) set search_path = public, pg_temp;
alter function public.reminder_choices() set search_path = public, pg_temp;
alter function public.reminder_due(timestamptz, timestamptz, integer[], timestamptz) set search_path = public, pg_temp;
alter function public.server_now() set search_path = public, pg_temp;
alter function public.sound_choices() set search_path = public, pg_temp;
