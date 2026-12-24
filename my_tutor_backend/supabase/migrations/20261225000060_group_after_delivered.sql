-- 24 Dec 2026 (owner's night session on build 103, group lesson): group page after "Mark delivered".
-- 3. group_lesson_json also sends seats_booked (delivered seats count as booked), seats_confirmed (seats still to
--    mark delivered) and summary_written. The page showed "0 of 3 seats" after Mark delivered and still offered
--    Mark delivered and Summary.
--    mark_group_delivered now closes the group (status 'done') when no seat is left to deliver or to pay, so the
--    room button, Mark delivered and Cancel go away in old builds too. (The 5-minute job closed it only a day later.)
-- Old app builds keep working: new fields only, no signature changes.

create or replace function group_lesson_json(p_group uuid, p_full boolean default false) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', g.id, 'number', g.number, 'tutor_id', g.tutor_id, 'tutor_name', p.full_name, 'tutor_photo', nullif(p.avatar_url, ''),
    'rating', t.rating_avg, 'reviews', t.rating_count,
    'subject_id', g.subject_id, 'subject_ar', s.name_ar, 'subject_en', s.name_en,
    'level_id', g.level_id, 'level_ar', lv.name_ar, 'level_en', lv.name_en,
    'title', g.title, 'notes', g.notes, 'starts_at', g.starts_at, 'duration_min', g.duration_min,
    'capacity', g.capacity, 'min_students', g.min_students, 'price', g.price,
    'status', g.status, 'cutoff_at', g.cutoff_at, 'cancel_reason', g.cancel_reason,
    'seats_taken', group_seats_taken(g.id), 'seats_paid', group_seats_paid(g.id),
    -- night session 24 Dec (3): seats booked counting delivered ones, seats still to mark, summary sent
    'seats_booked', (select count(*)::int from lessons where group_id = g.id
                     and status in ('pending_payment', 'confirmed', 'delivered', 'no_show', 'disputed')),
    'seats_confirmed', (select count(*)::int from lessons where group_id = g.id and status = 'confirmed'),
    'summary_written', coalesce((select bool_and(nullif(btrim(coalesce(summary, '')), '') is not null) from lessons
                                 where group_id = g.id and status in ('confirmed', 'delivered')), false),
    'going_ahead', g.status = 'confirmed' or group_seats_paid(g.id) >= g.min_students,
    'my_seat', (select jsonb_build_object('lesson_id', l.id, 'number', l.number, 'status', l.status)
                from lessons l where l.group_id = g.id and l.student_id = auth.uid()
                order by (l.status in ('pending_payment', 'confirmed')) desc, l.created_at desc limit 1),
    'is_tutor', g.tutor_id = auth.uid(),
    'students', case when p_full and is_group_member(g.id) then
       coalesce((select jsonb_agg(jsonb_build_object(
                  'id', l.student_id, 'name', case when g.tutor_id = auth.uid() then sp.full_name else group_first_name(sp.full_name) end,
                  'photo', case when g.tutor_id = auth.uid() then nullif(sp.avatar_url, '') end,
                  'lesson_id', case when g.tutor_id = auth.uid() or l.student_id = auth.uid() then l.id end,
                  'status', case when g.tutor_id = auth.uid() then l.status::text end)
                  order by l.created_at)
                 from lessons l join profiles sp on sp.id = l.student_id
                 where l.group_id = g.id and l.status in ('pending_payment', 'confirmed', 'delivered', 'no_show', 'disputed')
                   and (g.tutor_id = auth.uid() or l.status <> 'pending_payment')), '[]') end)
  from group_lessons g
  join tutor_profiles t on t.user_id = g.tutor_id
  join profiles p on p.id = g.tutor_id
  left join subjects s on s.id = g.subject_id
  left join study_levels lv on lv.id = g.level_id
  where g.id = p_group;
$$;
revoke execute on function group_lesson_json(uuid, boolean) from public, anon, authenticated;

create or replace function mark_group_delivered(p_group uuid) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record; n int := 0;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or g.tutor_id <> me() then raise exception 'Group lesson not found'; end if;
  if now() < g.starts_at then raise exception 'The lesson has not started yet'; end if;
  for s in select id from lessons where group_id = g.id and status = 'confirmed' loop
    perform mark_lesson_delivered(s.id);
    n := n + 1;
  end loop;
  -- night session 24 Dec (3): nothing left to deliver or to pay: the group is finished now
  if g.status in ('open', 'confirmed')
     and exists (select 1 from lessons where group_id = g.id and status = 'delivered')
     and not exists (select 1 from lessons where group_id = g.id and status in ('pending_payment', 'confirmed')) then
    update group_lessons set status = 'done' where id = g.id;
  end if;
  return n;
end $$;
revoke execute on function mark_group_delivered(uuid) from public, anon;
grant execute on function mark_group_delivered(uuid) to authenticated;
