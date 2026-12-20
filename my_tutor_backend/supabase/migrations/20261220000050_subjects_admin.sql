-- Subjects follow the admin list (20 Dec 2026).
--   1. Admin → Subjects & levels gets an "Add subject" button: admin_add_subject(Arabic name, English name) adds a
--      subject, shown in the app at once, at the end of the list, with a colour of its own.
--   2. The app reads the list from the server (new builds). A subject unticked in "Shown in app" disappears from
--      the app's choices; old bookings, lessons and profiles keep their subject and still show its name, so every
--      subject's name can be read now (hidden ones too). Names are not private: the list was always public for the
--      subjects that are shown.
--   3. Level price factors are not touched.
-- Older builds keep their built-in list of 12 subjects (they never read this table): they do not show subjects
-- added here, and still offer the hidden ones.
-- Run BEFORE merging the pull request. Safe to run more than once; changes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Every subject's name can be read (the app hides the ones the admin hid)
-- ─────────────────────────────────────────────────────────────────────────────
drop policy if exists read_all on subjects;
create policy read_all on subjects for select to anon, authenticated using (true);

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Add a subject (admins only)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_add_subject(p_name_ar text, p_name_en text) returns text
language plpgsql security definer set search_path = public as $$
declare
  ar text := btrim(regexp_replace(coalesce(p_name_ar, ''), '\s+', ' ', 'g'));
  en text := btrim(regexp_replace(coalesce(p_name_en, ''), '\s+', ' ', 'g'));
  base text;
  nid text;
  n int := 1;
  palette text[] := array['#2F6BFF', '#7B61FF', '#0E8F7E', '#F59E0B', '#22B573', '#E5484D', '#FF7A45', '#0A6E61',
                          '#5B45D6', '#0EA5E9', '#EC4899', '#12203A'];
begin
  if not is_admin() then raise exception 'Only an admin can add subjects'; end if;
  if ar = '' or en = '' then raise exception 'Type both the Arabic and the English name'; end if;
  if length(ar) > 40 or length(en) > 40 then raise exception 'A subject name is at most 40 characters'; end if;
  if exists (select 1 from subjects where lower(name_en) = lower(en) or name_ar = ar) then
    raise exception 'This subject is already in the list';
  end if;
  -- The id comes from the English name ("Computer Science" → computer-science); never reused.
  base := left(btrim(regexp_replace(lower(en), '[^a-z0-9]+', '-', 'g'), '-'), 30);
  if base = '' then base := 'subject'; end if;
  nid := base;
  while exists (select 1 from subjects where id = nid) loop
    n := n + 1;
    nid := base || '-' || n;
  end loop;
  insert into subjects (id, name_ar, name_en, icon, color, sort, active)
  values (nid, ar, en, 'menu_book',
          palette[1 + ((select count(*) from subjects)::int % array_length(palette, 1))],
          coalesce((select max(sort) from subjects), 0) + 1, true);
  return nid;
end $$;
revoke execute on function admin_add_subject(text, text) from public, anon;
grant execute on function admin_add_subject(text, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Arabic for the new refusals (the dashboard and the app show the Arabic one)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2301, 'Only an admin can add subjects', 'فقط المشرف يمكنه إضافة المواد'),
  (2302, 'Type both the Arabic and the English name', 'اكتب الاسمين بالعربية والإنجليزية'),
  (2303, 'A subject name is at most 40 characters', 'اسم المادة 40 حرفاً على الأكثر'),
  (2304, 'This subject is already in the list', 'هذه المادة موجودة في القائمة')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
