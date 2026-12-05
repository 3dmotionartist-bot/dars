-- Batch 2 (5 Dec 2026): tutors teach lessons from the computer; laptop calls.
-- Safe to run more than once; deletes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 11.0 (owner, 5 Dec): a tutor teaches booked and trial lessons from the Dars Windows app (or the web app
-- on a real computer), so the lesson is the best it can be for the student. Everything else stays on the
-- phone. Admin switch for everyone + an exception list of tutors (e.g. one without a laptop).
-- The app enforces it on "Join lesson"; the server records which device joined, for the Dars team.
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values
  ('tutor_lessons_computer_only', 'true'),
  ('tutor_phone_lesson_exceptions', '[]')
on conflict (key) do nothing;

-- For the signed-in tutor: must lessons be taught from the computer?
create or replace function my_teaching_rule() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'computer_only',
      coalesce((select (value #>> '{}')::boolean from app_settings where key = 'tutor_lessons_computer_only'), false)
      and exists (select 1 from profiles where id = auth.uid() and role = 'tutor')
      and not coalesce((select value from app_settings where key = 'tutor_phone_lesson_exceptions'), '[]'::jsonb)
              ? coalesce(auth.uid()::text, ''));
$$;
revoke execute on function my_teaching_rule() from public, anon;
grant execute on function my_teaching_rule() to authenticated;

-- Which device joined a lesson (windows / web-desktop / web-phone / android / other).
alter table lesson_attendance add column if not exists device text;
create or replace function log_lesson_attendance(p_lesson uuid, p_event text, p_device text)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  perform log_lesson_attendance(p_lesson, p_event);
  update lesson_attendance set device = left(coalesce(p_device, ''), 20)
  where id = (select max(id) from lesson_attendance where lesson_id = p_lesson and user_id = auth.uid() and event = p_event
              and at > now() - interval '5 seconds');
end $$;
revoke execute on function log_lesson_attendance(uuid, text, text) from public, anon;
grant execute on function log_lesson_attendance(uuid, text, text) to authenticated;

drop view if exists admin_lessons;
create view admin_lessons with (security_invoker = true) as
select l.*, s.full_name as student_name, s.phone as student_phone, t.full_name as tutor_name,
       coalesce((select jsonb_agg(jsonb_build_object('who', case when a.user_id = l.tutor_id then 'tutor' else 'student' end,
                                                     'event', a.event, 'at', a.at, 'device', a.device) order by a.at)
                 from lesson_attendance a where a.lesson_id = l.id), '[]') as attendance
from lessons l
join profiles s on s.id = l.student_id
join profiles t on t.id = l.tutor_id;
grant select on admin_lessons to authenticated;
