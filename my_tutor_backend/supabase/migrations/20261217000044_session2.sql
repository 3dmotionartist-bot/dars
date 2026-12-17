-- Session 2 fixes (test session 2 on build 82, 17 Dec 2026).
--   O.3 "Do not disturb" no longer switches "I'm available now" back on. The app now sends the switch as it is,
--       and can ask for 30 minutes: set_availability takes an extra p_dnd_minutes (when it is above 0 it wins
--       over p_dnd_hours). Older builds call it with one or two arguments and keep working the same way.
--   P.3 When the Dars team does not add a tutor's item to the library, the English notice now carries the
--       reason too (the Arabic one already did).
-- Safe to run twice. Deletes no data. Changes no table.

-- ─────────────────────────────────────────────────────────────────────────────
-- O.3 availability and do not disturb
-- ─────────────────────────────────────────────────────────────────────────────
drop function if exists set_availability(boolean, integer);
drop function if exists set_availability(boolean, integer, integer);
create function set_availability(p_available boolean, p_dnd_hours integer default 0, p_dnd_minutes integer default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update tutor_profiles set available_now = p_available,
         dnd_until = case
           when coalesce(p_dnd_minutes, 0) > 0 then now() + make_interval(mins => least(p_dnd_minutes, 24 * 60))
           when coalesce(p_dnd_hours, 0) > 0 then now() + make_interval(hours => p_dnd_hours)
           else null end
  where user_id = me();
end $$;
revoke all on function set_availability(boolean, integer, integer) from public, anon;
grant execute on function set_availability(boolean, integer, integer) to authenticated, service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- P.3 the reason reaches the tutor in English too
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_review_teach_item(p_id uuid, p_ok boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare it teach_items;
  note text := nullif(trim(coalesce(p_note, '')), '');
begin
  if not is_admin() then raise exception 'Admins only' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_id;
  if it.id is null then raise exception 'Item not found'; end if;
  if not coalesce(p_ok, false) and note is null then raise exception 'Write the reason'; end if;
  update teach_items set library = case when p_ok then 'approved' else 'rejected' end,
    review_note = note, reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
  if it.owner_id is not null then
    perform push_notification(it.owner_id,
      case when p_ok then 'Your item is in the Dars library' else 'Your item was not added to the library' end,
      it.title || case when p_ok then '' else coalesce(' — Reason: ' || note, '') end,
      jsonb_build_object('type', 'library', 'item_id', it.id,
        'title_ar', case when p_ok then 'أُضيف عنصرك إلى مكتبة درس' else 'لم يُضف عنصرك إلى المكتبة' end,
        'body_ar', it.title || case when p_ok then '' else coalesce(' — السبب: ' || note, '') end));
  end if;
end $$;
revoke all on function admin_review_teach_item(uuid, boolean, text) from public, anon;
grant execute on function admin_review_teach_item(uuid, boolean, text) to authenticated, service_role;
