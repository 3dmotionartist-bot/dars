-- Launch fixes (test round 1c, 12 Dec 2026). Safe to run more than once; deletes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Cancel: what will really happen, shown before the student confirms. The cancel box always said
--    «سيُعاد المبلغ إلى رصيدك», but a late cancel (inside the tutor's notice, more than the free minutes after
--    booking) refunds nothing and pays the tutor. cancel_preview() uses the same rules as cancel_lesson()
--    (Round I1b) and changes nothing.
--    outcome: 'refund' (amount back to the balance) · 'no_refund' (late: the tutor is paid) ·
--             'package' (the minutes go back to the package) · 'nothing_paid' (nothing was paid yet)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function cancel_preview(p_lesson uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  u uuid := auth.uid(); l lessons%rowtype; hrs int; late boolean; fresh boolean; paid numeric; waiting numeric;
  free_min int := coalesce(setting_num('free_cancel_minutes')::int, 10);
begin
  select * into l from lessons where id = p_lesson;
  if l.id is null or u is null or u not in (l.student_id, l.tutor_id) then raise exception 'Lesson not found'; end if;
  if l.status not in ('pending_payment', 'confirmed') then raise exception 'This lesson can no longer be cancelled'; end if;
  select cancel_hours into hrs from tutor_profiles where user_id = l.tutor_id;
  hrs := coalesce(hrs, 0);
  fresh := free_min > 0 and now() <= l.created_at + make_interval(mins => free_min)
           and l.starts_at > l.created_at + make_interval(mins => free_min);
  late := (u = l.student_id and l.status = 'confirmed' and now() > l.starts_at - make_interval(hours => hrs) and not fresh);
  paid := coalesce((select -sum(amount) from wallet_transactions where lesson_id = l.id and kind = 'booking'), 0)
        + coalesce((select sum(amount) from payments where lesson_id = l.id and status = 'paid'), 0);
  waiting := coalesce((select sum(amount) from payments where lesson_id = l.id and status in ('pending', 'under_review')), 0);
  return jsonb_build_object(
    'outcome', case when late then 'no_refund'
                    when l.package_id is not null then 'package'
                    when paid > 0 then 'refund'
                    else 'nothing_paid' end,
    'refund', case when late or l.package_id is not null then 0 else greatest(paid, 0) end,
    'paid', greatest(paid, 0),
    'waiting_transfer', waiting,           -- a transfer not confirmed yet: it is cancelled with the lesson
    'package_minutes', case when l.package_id is not null and not late then l.duration_min else 0 end,
    'late', late,
    'free_after_booking', fresh,
    'free_minutes', free_min,
    'notice_hours', hrs,
    'by_tutor', u = l.tutor_id,
    'starts_at', l.starts_at);
end $$;
revoke execute on function cancel_preview(uuid) from public, anon;
grant execute on function cancel_preview(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Admin → Lessons: the device of each join. The device was written by a second statement that looked
--    the row up again by time (and could miss it); now the row is written once, with its device.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function log_lesson_attendance(p_lesson uuid, p_event text, p_device text)
returns void language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); l lessons%rowtype;
begin
  if not is_active_user() then raise exception 'Not allowed' using errcode = '42501'; end if;
  if p_event not in ('join', 'leave') then raise exception 'Unknown event'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or u is null or u not in (l.student_id, l.tutor_id) then raise exception 'Lesson not found'; end if;
  if now() < l.starts_at - interval '1 hour' or now() > l.starts_at + make_interval(mins => l.duration_min) + interval '6 hours' then
    return;      -- outside the lesson's day window: not recorded
  end if;
  if (select count(*) from lesson_attendance where lesson_id = p_lesson and user_id = u) >= 200 then return; end if;
  insert into lesson_attendance (lesson_id, user_id, event, device)
  values (p_lesson, u, p_event, nullif(left(coalesce(p_device, ''), 20), ''));
end $$;
revoke execute on function log_lesson_attendance(uuid, text, text) from public, anon;
grant execute on function log_lesson_attendance(uuid, text, text) to authenticated;
