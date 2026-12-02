-- =====================================================================================================
-- Round I1 (tasks-v2/01): privacy and urgent fixes. Safe to run once; deletes no data; old app versions
-- keep working.
-- =====================================================================================================

-- ── 1.1 Notifications reach only their own person ─────────────────────────────────────────────────────
-- Cause (2 Dec 2026): the rule "admin_all" (security migration) also let admins READ every notification.
-- The app's live connection receives every new row its user may read, so an admin account used in the app
-- (the owner's test student "معاذ تنسيق وادارة" is an admin) popped up other people's booking
-- notifications, e.g. the tutor's "New booking" when another student booked.
-- The admin dashboard never reads notifications, and the server writes them in its own functions
-- (security definer), so admins lose nothing. Each person still reads and marks only their own rows.
drop policy if exists admin_all on notifications;

-- ── 1.5 (first half, already done by hand on the live project on 30 Nov) ──────────────────────────────
-- The admin "Students" page reads the account-deletion list; the view had no read grant (403).
grant select on admin_account_deletions to authenticated;

-- ── 1.4 The student moves a lesson to another day AND time ───────────────────────────────────────────
-- The app now offers the same day + free-time picker as booking (it used to keep the old hour). The server
-- keeps every check (only the student, before the tutor's notice period, inside working hours, no clash) and
-- adds: at most `max_reschedules` moves per lesson (owner's setting, default 2), and the tutor is told
-- "moved from … to …" in the tutor's own time.
insert into app_settings (key, value) values ('max_reschedules', '2') on conflict (key) do nothing;
alter table lessons add column if not exists reschedule_count int not null default 0;

create or replace function reschedule_lesson(p_lesson uuid, p_starts_at timestamptz)
returns void language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype; hrs int; mx int; off int; fmt text := 'YYYY-MM-DD HH24:MI';
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or u <> l.student_id then raise exception 'Only the student can reschedule'; end if;
  if l.status not in ('pending_payment', 'confirmed') then raise exception 'This lesson cannot be rescheduled'; end if;
  select coalesce(cancel_hours, 0), tz_offset_min into hrs, off from tutor_profiles where user_id = l.tutor_id;
  if now() > l.starts_at - make_interval(hours => coalesce(hrs, 0)) then
    raise exception 'It is too late to reschedule this lesson (less than % hours before it starts)', coalesce(hrs, 0);
  end if;
  mx := coalesce((select (value #>> '{}')::int from app_settings where key = 'max_reschedules'), 2);
  if l.reschedule_count >= mx then
    raise exception 'This lesson was already moved % times, the most allowed', mx;
  end if;
  if p_starts_at = l.starts_at then raise exception 'Choose a different time'; end if;
  update lessons set starts_at = p_starts_at, status = 'cancelled' where id = l.id;   -- free the old slot for the check
  begin
    perform assert_slot_free(l.tutor_id, p_starts_at, l.duration_min);
  exception when others then
    update lessons set starts_at = l.starts_at, status = l.status where id = l.id;
    raise;
  end;
  update lessons set status = l.status, reschedule_count = l.reschedule_count + 1 where id = l.id;
  perform push_notification(l.tutor_id, 'Lesson rescheduled',
    'Lesson #' || l.number || ' moved from '
      || to_char((l.starts_at at time zone 'UTC') + make_interval(mins => coalesce(off, 180)), fmt) || ' to '
      || to_char((p_starts_at at time zone 'UTC') + make_interval(mins => coalesce(off, 180)), fmt) || '.',
    jsonb_build_object('lesson_id', l.id, 'from', l.starts_at, 'to', p_starts_at));
end $$;
revoke execute on function reschedule_lesson(uuid, timestamptz) from public, anon;
grant execute on function reschedule_lesson(uuid, timestamptz) to authenticated;

insert into server_texts (id, pattern, ar) values
  (1101, 'Lesson #(.+) moved from (.+) to (.+)\.', 'تم نقل الدرس رقم \1 من \2 إلى \3.'),
  (1102, 'This lesson was already moved (.+) times, the most allowed', 'تم تغيير موعد هذا الدرس \1 مرات، وهذا هو الحد المسموح'),
  (1103, 'Choose a different time', 'اختر موعداً مختلفاً')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
