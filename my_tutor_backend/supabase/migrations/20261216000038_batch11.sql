-- Batch 11 (16 Dec 2026): teaching tools, all kept in ONE content store (teach_items).
--   14.8   games for every subject: multiple choice, true / false, matching, spot the mistake ("quiz" items).
--          Played live in the lesson room, given as homework, or played alone from the library.
--   14.9   the lesson plan in timed steps: plan templates ("plan" items), each lesson's own plan
--          (lesson_plans), and the steps not finished last time carried over to the next lesson.
--   14.10  the materials library by subject / grade / unit, with past baccalaureate and ninth-grade exams
--          ("material" items with a file). It starts EMPTY: the Dars team adds its own items from the
--          dashboard, and approves what tutors share (copyright rule below).
--   14.11  the level test per subject and grade: a "quiz" item marked as a level test; the server marks it,
--          keeps the result and gives a level (start / middle / strong).
-- Copyright rule for tutors' uploads (suggested for the owner to change, see docs/progress-11.md):
--   * "My materials" stay private: only their owner sees them and uses them in their own lessons.
--   * Sharing into the Dars library needs one of two answers: "I made it myself" ('own') or "official
--     public material of the Ministry of Education, e.g. past exam papers" ('official'). Pages of
--     commercial books or other people's work are not allowed. Nothing shows to others before the Dars
--     team approves it; anyone can report an item; Dars removes it when a rights holder complains.
-- Safe to run more than once; deletes no data. Old app versions don't use any of it (homework keeps every
-- old column; a game given as homework shows to an old app as a homework with a title and text).

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. The content store
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists teach_items (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid references profiles(id) on delete cascade,   -- null = an item of the Dars team
  kind           text not null check (kind in ('quiz', 'plan', 'material')),
  title          text not null check (char_length(title) between 1 and 120),
  subject_id     text references subjects(id),
  level_id       text references study_levels(id),
  grade          int check (grade between 1 and 12),                -- Syrian school year 1..12 (12 = baccalaureate)
  track          text check (track in ('scientific', 'literary')),  -- for the secondary years
  curriculum_id  text not null default 'syrian' references curricula(id),
  unit           text not null default '' check (char_length(unit) <= 80),
  body           jsonb not null default '{}'::jsonb,                -- quiz: {questions}, plan: {steps}, material: {note}
  file_path      text check (char_length(file_path) <= 300),        -- "library/<owner or dars>/<item>/<file>"
  file_name      text check (char_length(file_name) <= 160),
  material_type  text check (material_type in ('lesson', 'worksheet', 'summary', 'exam_bac', 'exam_ninth', 'other')),
  exam_year      int check (exam_year between 1990 and 2100),
  level_test     boolean not null default false,
  time_limit_min int check (time_limit_min between 1 and 180),
  library        text not null default 'no' check (library in ('no', 'pending', 'approved', 'rejected')),
  rights         text check (rights in ('own', 'official')),
  rights_at      timestamptz,
  review_note    text check (char_length(review_note) <= 500),
  reviewed_by    uuid references profiles(id) on delete set null,
  reviewed_at    timestamptz,
  copied_from    uuid references teach_items(id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  archived_at    timestamptz
);
create index if not exists teach_items_owner on teach_items (owner_id, kind, updated_at desc);
create index if not exists teach_items_library on teach_items (library, kind, subject_id, grade) where archived_at is null;
alter table teach_items enable row level security;   -- no policies: read and written only through the functions below
revoke all on teach_items from anon, authenticated;

create or replace function is_tutor() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tutor_profiles where user_id = auth.uid());
$$;
revoke execute on function is_tutor() from public, anon;
grant execute on function is_tutor() to authenticated;

-- Checks one game / test question. Shapes:
--   {"t":"mc",    "q":"…", "choices":["…","…"], "answer":1, "why":"…"}       (2–6 choices)
--   {"t":"tf",    "q":"…", "answer":true, "why":"…"}
--   {"t":"match", "q":"…", "pairs":[["…","…"],["…","…"]]}                       (2–8 pairs, right sides all different)
--   {"t":"fix",   "q":"…", "lines":["…","…","…"], "answer":2, "why":"…"}        (spot the mistake: the wrong line)
create or replace function check_quiz_question(x jsonb) returns void
language plpgsql immutable set search_path = public as $$
declare t text := x->>'t'; n int; e jsonb; rights text[] := '{}';
begin
  if coalesce(jsonb_typeof(x), '') <> 'object' or t not in ('mc', 'tf', 'match', 'fix') then raise exception 'Unknown kind of question'; end if;
  if char_length(coalesce(x->>'q', '')) > 600 or char_length(coalesce(x->>'why', '')) > 600 then raise exception 'The question is too long'; end if;
  if t in ('mc', 'tf', 'fix') and char_length(trim(coalesce(x->>'q', ''))) = 0 then raise exception 'Write the question'; end if;
  if t = 'mc' then
    if coalesce(jsonb_typeof(x->'choices'), '') <> 'array' then raise exception 'A multiple-choice question needs 2 to 6 choices'; end if;
    n := jsonb_array_length(x->'choices');
    if n not between 2 and 6 then raise exception 'A multiple-choice question needs 2 to 6 choices'; end if;
    for e in select * from jsonb_array_elements(x->'choices') loop
      if coalesce(jsonb_typeof(e), '') <> 'string' or char_length(trim(e #>> '{}')) = 0 or char_length(e #>> '{}') > 200 then
        raise exception 'Write every choice (200 letters at most)';
      end if;
    end loop;
    if coalesce(jsonb_typeof(x->'answer'), '') <> 'number' or (x->>'answer')::numeric not in (select generate_series(0, n - 1)) then raise exception 'Mark the right answer'; end if;
  elsif t = 'tf' then
    if coalesce(jsonb_typeof(x->'answer'), '') <> 'boolean' then raise exception 'Mark the right answer'; end if;
  elsif t = 'match' then
    if coalesce(jsonb_typeof(x->'pairs'), '') <> 'array' then raise exception 'A matching question needs 2 to 8 pairs'; end if;
    n := jsonb_array_length(x->'pairs');
    if n not between 2 and 8 then raise exception 'A matching question needs 2 to 8 pairs'; end if;
    for e in select * from jsonb_array_elements(x->'pairs') loop
      if coalesce(jsonb_typeof(e), '') <> 'array' or jsonb_array_length(e) <> 2 or coalesce(jsonb_typeof(e->0), '') <> 'string' or coalesce(jsonb_typeof(e->1), '') <> 'string'
         or char_length(trim(e->>0)) = 0 or char_length(trim(e->>1)) = 0 or char_length(e->>0) > 200 or char_length(e->>1) > 200 then
        raise exception 'Write both sides of every pair (200 letters at most)';
      end if;
      if trim(e->>1) = any(rights) then raise exception 'The right sides of a matching question must all be different'; end if;
      rights := rights || trim(e->>1);
    end loop;
  elsif t = 'fix' then
    if coalesce(jsonb_typeof(x->'lines'), '') <> 'array' then raise exception 'A spot-the-mistake question needs 2 to 10 lines'; end if;
    n := jsonb_array_length(x->'lines');
    if n not between 2 and 10 then raise exception 'A spot-the-mistake question needs 2 to 10 lines'; end if;
    for e in select * from jsonb_array_elements(x->'lines') loop
      if coalesce(jsonb_typeof(e), '') <> 'string' or char_length(trim(e #>> '{}')) = 0 or char_length(e #>> '{}') > 300 then
        raise exception 'Write every line (300 letters at most)';
      end if;
    end loop;
    if coalesce(jsonb_typeof(x->'answer'), '') <> 'number' or (x->>'answer')::numeric not in (select generate_series(0, n - 1)) then raise exception 'Mark the line with the mistake'; end if;
  end if;
end $$;

-- Checks the body of an item of this kind.
create or replace function check_teach_body(p_kind text, b jsonb) returns void
language plpgsql immutable set search_path = public as $$
declare e jsonb; n int; total int := 0;
begin
  if coalesce(jsonb_typeof(coalesce(b, '{}'::jsonb)), '') <> 'object' then raise exception 'The item could not be read'; end if;
  if p_kind = 'quiz' then
    if coalesce(jsonb_typeof(b->'questions'), '') <> 'array' then raise exception 'Add 1 to 50 questions'; end if;
    n := jsonb_array_length(b->'questions');
    if n not between 1 and 50 then raise exception 'Add 1 to 50 questions'; end if;
    for e in select * from jsonb_array_elements(b->'questions') loop perform check_quiz_question(e); end loop;
  elsif p_kind = 'plan' then
    if coalesce(jsonb_typeof(b->'steps'), '') <> 'array' then raise exception 'Add 1 to 30 steps'; end if;
    n := jsonb_array_length(b->'steps');
    if n not between 1 and 30 then raise exception 'Add 1 to 30 steps'; end if;
    for e in select * from jsonb_array_elements(b->'steps') loop
      if char_length(trim(coalesce(e->>'title', ''))) not between 1 and 120 then raise exception 'Write every step (120 letters at most)'; end if;
      if coalesce(jsonb_typeof(e->'min'), '') <> 'number' or (e->>'min')::int not between 1 and 180 then raise exception 'Each step takes 1 to 180 minutes'; end if;
      total := total + (e->>'min')::int;
    end loop;
    if total > 600 then raise exception 'A plan is 10 hours at most'; end if;
  elsif p_kind = 'material' then
    if char_length(coalesce(b->>'note', '')) > 4000 then raise exception 'The text is too long'; end if;
  end if;
  if octet_length(b::text) > 200000 then raise exception 'The item is too big'; end if;
end $$;

-- Saves (adds or changes) one item. Used by tutors for their own items (p_admin = false) and by the Dars
-- team for library items (p_admin = true). Internal: called by the two functions after it.
create or replace function save_teach_item_internal(p_item jsonb, p_admin boolean) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); old teach_items; iid uuid; k text := p_item->>'kind'; fp text := nullif(trim(coalesce(p_item->>'file_path', '')), '');
  g int := nullif(p_item->>'grade', '')::int; lt boolean := coalesce((p_item->>'level_test')::boolean, false);
  tl int := nullif(p_item->>'time_limit_min', '')::int; mt text := nullif(p_item->>'material_type', '');
begin
  if nullif(p_item->>'id', '') is not null then
    select * into old from teach_items where id = (p_item->>'id')::uuid;
    if old.id is null or old.archived_at is not null then raise exception 'Item not found'; end if;
    if p_admin then
      if old.owner_id is not null then raise exception 'Item not found'; end if;
    elsif old.owner_id is distinct from me then raise exception 'Item not found'; end if;
    k := old.kind;   -- the kind never changes
  end if;
  if k not in ('quiz', 'plan', 'material') then raise exception 'Unknown kind of item'; end if;
  if char_length(trim(coalesce(p_item->>'title', ''))) not between 1 and 120 then raise exception 'Write a title (120 letters at most)'; end if;
  if char_length(coalesce(p_item->>'unit', '')) > 80 then raise exception 'The unit name is too long'; end if;
  if nullif(p_item->>'subject_id', '') is not null and not exists (select 1 from subjects where id = p_item->>'subject_id') then raise exception 'Unknown subject'; end if;
  if nullif(p_item->>'level_id', '') is not null and not exists (select 1 from study_levels where id = p_item->>'level_id') then raise exception 'Unknown level'; end if;
  if g is not null and g not between 1 and 12 then raise exception 'Choose a school year from 1 to 12'; end if;
  if nullif(p_item->>'track', '') is not null and p_item->>'track' not in ('scientific', 'literary') then raise exception 'Unknown track'; end if;
  perform check_teach_body(k, coalesce(p_item->'body', '{}'::jsonb));
  if k = 'quiz' then
    if lt and nullif(p_item->>'subject_id', '') is null then raise exception 'A level test needs a subject'; end if;
    if tl is not null and tl not between 1 and 180 then raise exception 'The time limit is 1 to 180 minutes'; end if;
  else
    lt := false; tl := null;
  end if;
  if k = 'material' then
    if mt is not null and mt not in ('lesson', 'worksheet', 'summary', 'exam_bac', 'exam_ninth', 'other') then raise exception 'Unknown kind of material'; end if;
    if fp is null and char_length(trim(coalesce(p_item->'body'->>'note', ''))) = 0 then raise exception 'Add a file or write the text'; end if;
    if fp is not null then
      if p_admin and fp not like 'library/dars/%' then raise exception 'The file is not in the library folder'; end if;
      if not p_admin and fp not like 'library/' || me::text || '/%' then raise exception 'The file is not in your folder'; end if;
      if fp like '%..%' then raise exception 'The file is not in your folder'; end if;
    end if;
  else
    fp := null; mt := null;
  end if;
  if not p_admin and old.id is null and (select count(*) from teach_items where owner_id = me and archived_at is null) >= 500 then
    raise exception 'You have reached 500 items. Archive some first.';
  end if;

  if old.id is null then
    insert into teach_items (owner_id, kind, title, subject_id, level_id, grade, track, unit, body, file_path, file_name,
                             material_type, exam_year, level_test, time_limit_min, library, reviewed_by, reviewed_at)
    values (case when p_admin then null else me end, k, trim(p_item->>'title'), nullif(p_item->>'subject_id', ''),
            nullif(p_item->>'level_id', ''), g, nullif(p_item->>'track', ''), trim(coalesce(p_item->>'unit', '')),
            coalesce(p_item->'body', '{}'::jsonb), fp, nullif(trim(coalesce(p_item->>'file_name', '')), ''), mt,
            nullif(p_item->>'exam_year', '')::int, lt, tl,
            case when p_admin then 'approved' else 'no' end, case when p_admin then me end, case when p_admin then now() end)
    returning id into iid;
  else
    update teach_items set title = trim(p_item->>'title'), subject_id = nullif(p_item->>'subject_id', ''),
      level_id = nullif(p_item->>'level_id', ''), grade = g, track = nullif(p_item->>'track', ''),
      unit = trim(coalesce(p_item->>'unit', '')), body = coalesce(p_item->'body', '{}'::jsonb),
      file_path = fp, file_name = nullif(trim(coalesce(p_item->>'file_name', '')), ''), material_type = mt,
      exam_year = nullif(p_item->>'exam_year', '')::int, level_test = lt, time_limit_min = tl,
      -- a tutor's shared item that changes goes back to the Dars team before others see it again
      library = case when not p_admin and library in ('approved', 'pending') then 'pending' else library end,
      updated_at = now()
    where id = old.id returning id into iid;
  end if;
  return iid;
end $$;
revoke execute on function save_teach_item_internal(jsonb, boolean) from public, anon, authenticated;

create or replace function save_teach_item(p_item jsonb) returns uuid
language plpgsql volatile security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not is_tutor() then raise exception 'Tutors only'; end if;
  return save_teach_item_internal(p_item, false);
end $$;
revoke execute on function save_teach_item(jsonb) from public, anon;
grant execute on function save_teach_item(jsonb) to authenticated;

-- The Dars team adds or changes its own library items (approved at once).
create or replace function admin_save_library_item(p_item jsonb) returns uuid
language plpgsql volatile security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Admins only' using errcode = '42501'; end if;
  return save_teach_item_internal(p_item, true);
end $$;
revoke execute on function admin_save_library_item(jsonb) from public, anon;
grant execute on function admin_save_library_item(jsonb) to authenticated;

-- Archive (hide) an item: its owner, or the Dars team for any item. Nothing is deleted.
create or replace function archive_teach_item(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare it teach_items;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_id;
  if it.id is null or (it.owner_id is distinct from auth.uid() and not is_admin()) then raise exception 'Item not found'; end if;
  update teach_items set archived_at = coalesce(archived_at, now()), updated_at = now() where id = p_id;
end $$;
revoke execute on function archive_teach_item(uuid) from public, anon;
grant execute on function archive_teach_item(uuid) to authenticated;

-- A tutor shares an item into the Dars library: they choose why they may share it ('own' = made it myself,
-- 'official' = public material of the Ministry of Education). It waits for the Dars team.
create or replace function share_teach_item(p_id uuid, p_rights text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare it teach_items;
begin
  if auth.uid() is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_id;
  if it.id is null or it.owner_id is distinct from auth.uid() or it.archived_at is not null then raise exception 'Item not found'; end if;
  if p_rights is null or p_rights not in ('own', 'official') then raise exception 'Choose why you may share it'; end if;
  if it.subject_id is null then raise exception 'Choose the subject before sharing'; end if;
  update teach_items set library = case when library = 'approved' then 'approved' else 'pending' end,
    rights = p_rights, rights_at = now(), updated_at = now() where id = p_id;
end $$;
revoke execute on function share_teach_item(uuid, text) from public, anon;
grant execute on function share_teach_item(uuid, text) to authenticated;

-- The tutor takes an item back out of the library (it stays in "mine").
create or replace function unshare_teach_item(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  update teach_items set library = 'no', updated_at = now() where id = p_id and owner_id = auth.uid();
  if not found then raise exception 'Item not found'; end if;
end $$;
revoke execute on function unshare_teach_item(uuid) from public, anon;
grant execute on function unshare_teach_item(uuid) to authenticated;

-- The Dars team approves or refuses a shared item; the tutor gets a notification.
create or replace function admin_review_teach_item(p_id uuid, p_ok boolean, p_note text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare it teach_items;
begin
  if not is_admin() then raise exception 'Admins only' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_id;
  if it.id is null then raise exception 'Item not found'; end if;
  if not coalesce(p_ok, false) and char_length(trim(coalesce(p_note, ''))) = 0 then raise exception 'Write the reason'; end if;
  update teach_items set library = case when p_ok then 'approved' else 'rejected' end,
    review_note = nullif(trim(coalesce(p_note, '')), ''), reviewed_by = auth.uid(), reviewed_at = now() where id = p_id;
  if it.owner_id is not null then
    perform push_notification(it.owner_id,
      case when p_ok then 'Your item is in the Dars library' else 'Your item was not added to the library' end,
      it.title,
      jsonb_build_object('type', 'library', 'item_id', it.id,
        'title_ar', case when p_ok then 'أُضيف عنصرك إلى مكتبة درس' else 'لم يُضف عنصرك إلى المكتبة' end,
        'body_ar', it.title || coalesce(' — ' || nullif(trim(coalesce(p_note, '')), ''), '')));
  end if;
end $$;
revoke execute on function admin_review_teach_item(uuid, boolean, text) from public, anon;
grant execute on function admin_review_teach_item(uuid, boolean, text) to authenticated;

-- One item as the app reads it. Quiz answers only for its owner, a tutor, or the Dars team (students play
-- through quiz_for_play, which has no answers).
create or replace function teach_item_json(it teach_items, with_body boolean) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', it.id, 'owner_id', it.owner_id, 'owner_name', coalesce((select full_name from profiles where id = it.owner_id), ''),
    'kind', it.kind, 'title', it.title, 'subject_id', it.subject_id, 'level_id', it.level_id, 'grade', it.grade,
    'track', it.track, 'curriculum_id', it.curriculum_id, 'unit', it.unit,
    'body', case when with_body then it.body
                 when it.kind = 'quiz' then jsonb_build_object('count', jsonb_array_length(coalesce(it.body->'questions', '[]'::jsonb)))
                 else it.body end,
    'file_path', it.file_path, 'file_name', it.file_name, 'material_type', it.material_type, 'exam_year', it.exam_year,
    'level_test', it.level_test, 'time_limit_min', it.time_limit_min, 'library', it.library, 'rights', it.rights,
    'review_note', it.review_note, 'updated_at', it.updated_at, 'created_at', it.created_at);
$$;
revoke execute on function teach_item_json(teach_items, boolean) from public, anon, authenticated;

-- My own items (tutors).
create or replace function my_teach_items(p_kind text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(teach_item_json(t, true) order by t.updated_at desc)
    from teach_items t where t.owner_id = auth.uid() and t.archived_at is null and (p_kind is null or t.kind = p_kind)), '[]'::jsonb);
end $$;
revoke execute on function my_teach_items(text) from public, anon;
grant execute on function my_teach_items(text) to authenticated;

-- The library: approved items, filtered. Students see materials and games (no answers) and level tests;
-- plans are for tutors.
create or replace function library_items(p_kind text default null, p_subject text default null, p_grade int default null,
                                         p_material_type text default null, p_level_test boolean default null,
                                         p_query text default null, p_level text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare tutor_ boolean := is_tutor() or is_admin(); q text := nullif(trim(coalesce(p_query, '')), '');
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(teach_item_json(s.it, tutor_) order by (s.it).subject_id, (s.it).grade nulls last, (s.it).unit,
                                    (s.it).exam_year desc nulls last, (s.it).title)
    from (select t as it from teach_items t
          where t.library = 'approved' and t.archived_at is null
            and (tutor_ or t.kind <> 'plan')
            and (p_kind is null or t.kind = p_kind)
            and (p_subject is null or t.subject_id = p_subject)
            and (p_grade is null or t.grade = p_grade)
            and (p_level is null or t.level_id = p_level)
            and (p_material_type is null or t.material_type = p_material_type)
            and (p_level_test is null or t.level_test = p_level_test)
            and (q is null or t.title ilike '%' || q || '%' or t.unit ilike '%' || q || '%')
          order by t.updated_at desc limit 300) s), '[]'::jsonb);
end $$;
revoke execute on function library_items(text, text, int, text, boolean, text, text) from public, anon;
grant execute on function library_items(text, text, int, text, boolean, text, text) to authenticated;

-- A tutor copies a library game or plan into "mine" to change it.
create or replace function copy_teach_item(p_id uuid) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare it teach_items; nid uuid;
begin
  if auth.uid() is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not is_tutor() then raise exception 'Tutors only'; end if;
  select * into it from teach_items where id = p_id;
  if it.id is null or it.archived_at is not null or (it.library <> 'approved' and it.owner_id is distinct from auth.uid()) then
    raise exception 'Item not found';
  end if;
  if it.kind = 'material' then raise exception 'Materials are used from the library as they are'; end if;
  insert into teach_items (owner_id, kind, title, subject_id, level_id, grade, track, curriculum_id, unit, body, level_test, time_limit_min, copied_from)
  values (auth.uid(), it.kind, it.title, it.subject_id, it.level_id, it.grade, it.track, it.curriculum_id, it.unit, it.body,
          it.level_test, it.time_limit_min, it.id) returning id into nid;
  return nid;
end $$;
revoke execute on function copy_teach_item(uuid) from public, anon;
grant execute on function copy_teach_item(uuid) to authenticated;

-- The dashboard's library page.
create or replace function admin_library_items(p_state text default 'pending') returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Admins only' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(teach_item_json(s.it, true) || jsonb_build_object(
      'reports', (select count(*) from reports r where r.target_type = 'teach_item' and r.target_id = (s.it).id::text and r.status = 'open'))
      order by (s.it).updated_at desc)
    from (select t as it from teach_items t where t.archived_at is null
            and case p_state when 'pending' then t.library = 'pending'
                             when 'dars' then t.owner_id is null
                             when 'approved' then t.library = 'approved'
                             when 'reported' then exists (select 1 from reports r where r.target_type = 'teach_item' and r.target_id = t.id::text and r.status = 'open')
                             else t.library <> 'no' end
          order by t.updated_at desc limit 300) s), '[]'::jsonb);
end $$;
revoke execute on function admin_library_items(text) from public, anon;
grant execute on function admin_library_items(text) to authenticated;

-- Anyone signed in may report a library item (for example a copyright complaint).
do $$
begin
  alter table reports drop constraint if exists reports_target_type_check;
  alter table reports add constraint reports_target_type_check check (target_type in ('conversation', 'lesson', 'user', 'review', 'teach_item'));
end $$;

create or replace function report_teach_item(p_id uuid, p_reason text) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare rep uuid;
begin
  if auth.uid() is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not exists (select 1 from teach_items where id = p_id and library = 'approved' and archived_at is null) then raise exception 'Item not found'; end if;
  if char_length(trim(coalesce(p_reason, ''))) not between 3 and 1000 then raise exception 'Write the reason'; end if;
  if exists (select 1 from reports where reporter_id = auth.uid() and target_type = 'teach_item' and target_id = p_id::text and status = 'open') then
    raise exception 'You have already reported this item';
  end if;
  insert into reports (reporter_id, target_type, target_id, reason) values (auth.uid(), 'teach_item', p_id::text, trim(p_reason)) returning id into rep;
  return rep;
end $$;
revoke execute on function report_teach_item(uuid, text) from public, anon;
grant execute on function report_teach_item(uuid, text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Library files: storage "library/<owner id or 'dars'>/<item id>/<file>"
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function can_read_library_file(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select is_admin() or exists (select 1 from teach_items t where t.file_path = 'library/' || p_name
                                 and (t.owner_id = auth.uid() or (t.library = 'approved' and t.archived_at is null)));
$$;
revoke execute on function can_read_library_file(text) from public, anon;
grant execute on function can_read_library_file(text) to authenticated;

do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('library', 'library', false, 20 * 1024 * 1024, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

  execute $p$drop policy if exists "library write" on storage.objects$p$;
  execute $p$create policy "library write" on storage.objects for insert to authenticated
    with check (bucket_id = 'library'
                and (((storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_tutor()))
                     or ((storage.foldername(name))[1] = 'dars' and (select public.is_admin()))))$p$;
  execute $p$drop policy if exists "library update" on storage.objects$p$;
  execute $p$create policy "library update" on storage.objects for update to authenticated
    using (bucket_id = 'library'
           and (((storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_tutor()))
                or ((storage.foldername(name))[1] = 'dars' and (select public.is_admin()))))$p$;
  execute $p$drop policy if exists "library read" on storage.objects$p$;
  execute $p$create policy "library read" on storage.objects for select to authenticated
    using (bucket_id = 'library' and public.can_read_library_file(name))$p$;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Playing a game or a test (14.8, 14.11): the server keeps the answers and marks the result
-- ─────────────────────────────────────────────────────────────────────────────
alter table homework add column if not exists item_id uuid references teach_items(id) on delete set null;

create table if not exists quiz_results (
  id          uuid primary key default gen_random_uuid(),
  student_id  uuid not null references profiles(id) on delete cascade,
  item_id     uuid references teach_items(id) on delete set null,
  owner_id    uuid references profiles(id) on delete set null,      -- the item's owner then (null = Dars)
  homework_id uuid references homework(id) on delete set null,
  kind        text not null check (kind in ('level', 'homework', 'practice')),
  title       text not null default '',
  subject_id  text,
  grade       int,
  level_id    text,
  score       numeric(6,2) not null default 0,
  total       int not null default 0,
  percent     int not null default 0 check (percent between 0 and 100),
  band        text check (band in ('start', 'middle', 'strong')),
  answers     jsonb not null default '[]'::jsonb,
  started_at  timestamptz,
  finished_at timestamptz not null default now()
);
create index if not exists quiz_results_student on quiz_results (student_id, finished_at desc);
alter table quiz_results enable row level security;   -- read through quiz_results_of only
revoke all on quiz_results from anon, authenticated;

-- May the signed-in person play this item? Its owner; anyone for an approved library game; the student of a
-- homework that gives it.
create or replace function can_play_item(it teach_items, p_homework uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select it.id is not null and it.kind = 'quiz' and (
    it.owner_id = auth.uid()
    or (it.library = 'approved' and it.archived_at is null)
    -- a tutor's own students play his games in the lesson room
    or (it.archived_at is null and it.owner_id is not null and taught_together(it.owner_id, auth.uid()))
    or (p_homework is not null and exists (select 1 from homework h where h.id = p_homework and h.item_id = it.id
                                            and h.student_id = auth.uid() and h.cancelled_at is null)));
$$;
revoke execute on function can_play_item(teach_items, uuid) from public, anon, authenticated;

-- The questions without their answers (matching: the right sides mixed).
create or replace function quiz_for_play(p_item uuid, p_homework uuid default null) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare it teach_items; qs jsonb := '[]'::jsonb; x jsonb;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_item;
  if not coalesce(can_play_item(it, p_homework), false) then raise exception 'Item not found'; end if;
  for x in select * from jsonb_array_elements(it.body->'questions') loop
    qs := qs || jsonb_build_array(case x->>'t'
      when 'mc' then jsonb_build_object('t', 'mc', 'q', x->'q', 'choices', x->'choices')
      when 'tf' then jsonb_build_object('t', 'tf', 'q', x->'q')
      when 'fix' then jsonb_build_object('t', 'fix', 'q', x->'q', 'lines', x->'lines')
      else jsonb_build_object('t', 'match', 'q', coalesce(x->'q', '""'::jsonb),
             'left', (select jsonb_agg(p->0 order by i) from jsonb_array_elements(x->'pairs') with ordinality as a(p, i)),
             'right', (select jsonb_agg(p->1 order by random()) from jsonb_array_elements(x->'pairs') p))
      end);
  end loop;
  return jsonb_build_object('id', it.id, 'title', it.title, 'subject_id', it.subject_id, 'grade', it.grade,
    'level_test', it.level_test, 'time_limit_min', it.time_limit_min, 'questions', qs);
end $$;
revoke execute on function quiz_for_play(uuid, uuid) from public, anon;
grant execute on function quiz_for_play(uuid, uuid) to authenticated;

-- 0..1 for one answer. Matching: the share of pairs put right (the answer is the right side chosen for
-- each left side, in order).
create or replace function quiz_score(x jsonb, a jsonb) returns numeric
language plpgsql immutable set search_path = public as $$
declare n int; ok int := 0; i int;
begin
  if a is null or jsonb_typeof(a) = 'null' then return 0; end if;
  case x->>'t'
    when 'mc', 'fix' then
      return case when jsonb_typeof(a) = 'number' and (a #>> '{}')::numeric = (x->>'answer')::numeric then 1 else 0 end;
    when 'tf' then
      return case when jsonb_typeof(a) = 'boolean' and (a #>> '{}')::boolean = (x->>'answer')::boolean then 1 else 0 end;
    when 'match' then
      if coalesce(jsonb_typeof(a), '') <> 'array' then return 0; end if;
      n := jsonb_array_length(x->'pairs');
      for i in 0 .. n - 1 loop
        if trim(coalesce(a->>i, '')) = trim(x->'pairs'->i->>1) then ok := ok + 1; end if;
      end loop;
      return round(ok::numeric / n, 3);
    else return 0;
  end case;
end $$;

-- Owner question (chosen for now): the level from the percent: under 40 = start, 40–74 = middle, 75+ = strong.
create or replace function quiz_band(p_percent int) returns text
language sql immutable as $$
  select case when p_percent >= 75 then 'strong' when p_percent >= 40 then 'middle' else 'start' end;
$$;

-- The student hands in the answers (one per question, null = no answer). The server marks them, keeps the
-- result and gives back every question's mark with the right answer. A game given as homework is marked
-- answered (its score goes to the tutor).
create or replace function submit_quiz(p_item uuid, p_answers jsonb, p_homework uuid default null, p_started timestamptz default null) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); it teach_items; h homework; qs jsonb; n int; i int; s numeric; total numeric := 0; marks jsonb := '[]'::jsonb;
  pct int; k text; band_ text; rid uuid; x jsonb; shown jsonb;
begin
  if me is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_item;
  if not coalesce(can_play_item(it, p_homework), false) then raise exception 'Item not found'; end if;
  if coalesce(jsonb_typeof(coalesce(p_answers, 'null'::jsonb)), '') <> 'array' or octet_length(p_answers::text) > 20000 then
    raise exception 'The answers could not be read';
  end if;
  if (select count(*) from quiz_results where student_id = me and finished_at > now() - interval '1 day') >= 60 then
    raise exception 'You have handed in many tests today. Try again tomorrow.';
  end if;
  qs := it.body->'questions'; n := jsonb_array_length(qs);
  for i in 0 .. n - 1 loop
    x := qs->i;
    s := quiz_score(x, p_answers->i);
    total := total + s;
    shown := case x->>'t' when 'match' then x->'pairs' else x->'answer' end;
    marks := marks || jsonb_build_array(jsonb_build_object('score', s, 'answer', shown, 'why', coalesce(x->>'why', '')));
  end loop;
  pct := case when n = 0 then 0 else least(100, greatest(0, round(total * 100 / n)::int)) end;
  if p_homework is not null then
    select * into h from homework where id = p_homework and student_id = me and item_id = it.id and cancelled_at is null;
    if h.id is null then raise exception 'Not your homework'; end if;
    k := 'homework';
  elsif it.level_test then k := 'level';
  else k := 'practice';
  end if;
  band_ := case when k = 'level' then quiz_band(pct) end;
  insert into quiz_results (student_id, item_id, owner_id, homework_id, kind, title, subject_id, grade, level_id,
                            score, total, percent, band, answers, started_at)
  values (me, it.id, it.owner_id, h.id, k, it.title, it.subject_id, it.grade, it.level_id, round(total, 2), n, pct, band_,
          p_answers, case when p_started > now() - interval '1 day' and p_started <= now() then p_started end)
  returning id into rid;
  if h.id is not null and h.answered_at is null then
    update homework set answer_text = 'النتيجة: ' || trim(to_char(round(total, 1), 'FM990.0')) || ' / ' || n || ' (' || pct || '%)',
                        answered_at = now() where id = h.id;
    perform push_notification(h.tutor_id, 'Homework answered', h.title,
      jsonb_build_object('type', 'homework', 'homework_id', h.id, 'title_ar', 'تمت الإجابة على الواجب',
                         'body_ar', h.title || ' — ' || pct || '%'));
  end if;
  return jsonb_build_object('id', rid, 'kind', k, 'score', round(total, 2), 'total', n, 'percent', pct, 'band', band_, 'marks', marks);
end $$;
revoke execute on function submit_quiz(uuid, jsonb, uuid, timestamptz) from public, anon;
grant execute on function submit_quiz(uuid, jsonb, uuid, timestamptz) to authenticated;

-- Results of one student: the student and their approved parent see all; a tutor who teaches them sees
-- the level tests and the results of the tutor's own games.
create or replace function quiz_results_of(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); whole boolean;
begin
  if me is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  whole := me = p_student or is_parent_of(p_student) or is_admin();
  if not whole and not taught_together(me, p_student) then raise exception 'Not allowed' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'item_id', r.item_id, 'homework_id', r.homework_id, 'kind', r.kind, 'title', r.title,
      'subject_id', r.subject_id, 'grade', r.grade, 'score', r.score, 'total', r.total, 'percent', r.percent,
      'band', r.band, 'finished_at', r.finished_at) order by r.finished_at desc)
    from (select * from quiz_results where student_id = p_student
            and (whole or kind = 'level' or owner_id = me)
          order by finished_at desc limit 200) r), '[]'::jsonb);
end $$;
revoke execute on function quiz_results_of(uuid) from public, anon;
grant execute on function quiz_results_of(uuid) to authenticated;

-- The tutor gives one of his games (or a library game) as homework to a student he teaches.
create or replace function assign_quiz_homework(p_student uuid, p_item uuid, p_due timestamptz default null) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); it teach_items; hid uuid;
begin
  if me is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not is_tutor() then raise exception 'Tutors only'; end if;
  select * into it from teach_items where id = p_item;
  if it.id is null or it.kind <> 'quiz' or it.archived_at is not null or (it.owner_id is distinct from me and it.library <> 'approved') then
    raise exception 'Item not found';
  end if;
  if p_student is null or not taught_together(me, p_student) then raise exception 'Not your student'; end if;
  if p_due is not null and p_due < now() - interval '1 minute' then raise exception 'The due date has passed'; end if;
  insert into homework (tutor_id, student_id, kind, title, details, due_at, item_id)
  values (me, p_student, 'homework', left(it.title, 120),
          'لعبة من ' || jsonb_array_length(it.body->'questions') || ' أسئلة. افتحها في تطبيق درس والعب. / A game of '
            || jsonb_array_length(it.body->'questions') || ' questions: open it in the Dars app to play.',
          p_due, it.id) returning id into hid;
  perform push_notification(p_student, 'New homework', it.title,
    jsonb_build_object('type', 'homework', 'homework_id', hid, 'title_ar', 'واجب جديد', 'body_ar', it.title));
  return hid;
end $$;
revoke execute on function assign_quiz_homework(uuid, uuid, timestamptz) from public, anon;
grant execute on function assign_quiz_homework(uuid, uuid, timestamptz) to authenticated;

-- The workspace (batch 9) now also says which homework is a game (item_id). Everything else is as before.
create or replace function student_workspace(p_student uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); whole boolean;
begin
  if me is null then raise exception 'Sign in first'; end if;
  whole := me = p_student or is_parent_of(p_student) or is_admin();
  if not whole and not taught_together(me, p_student) then raise exception 'Not allowed' using errcode = '42501'; end if;
  return jsonb_build_object(
    'lessons', coalesce((select jsonb_agg(jsonb_build_object(
        'id', l.id, 'number', l.number, 'starts_at', l.starts_at, 'duration_min', l.duration_min, 'status', l.status,
        'subject_id', l.subject_id, 'tutor_id', l.tutor_id, 'tutor_name', t.full_name, 'student_name', s.full_name,
        'has_notes', n.lesson_id is not null and n.body <> '', 'has_board', b.lesson_id is not null,
        'saved_at', greatest(n.updated_at, b.updated_at),
        'files', (select count(*) from lesson_files f where f.lesson_id = l.id)) order by l.starts_at desc)
      from (select * from lessons where student_id = p_student and (whole or tutor_id = me)
              and status in ('confirmed', 'delivered') order by starts_at desc limit 100) l
      join profiles t on t.id = l.tutor_id
      join profiles s on s.id = l.student_id
      left join lesson_notes n on n.lesson_id = l.id
      left join lesson_boards b on b.lesson_id = l.id), '[]'),
    'homework', coalesce((select jsonb_agg(jsonb_build_object(
        'id', h.id, 'tutor_id', h.tutor_id, 'tutor_name', t.full_name, 'student_id', h.student_id, 'lesson_id', h.lesson_id,
        'kind', h.kind, 'title', h.title, 'details', h.details, 'due_at', h.due_at, 'answer_text', h.answer_text,
        'answer_files', to_jsonb(h.answer_files), 'answered_at', h.answered_at, 'feedback', h.feedback,
        'reviewed_at', h.reviewed_at, 'created_at', h.created_at, 'item_id', h.item_id) order by h.created_at desc)
      from (select * from homework where student_id = p_student and cancelled_at is null and (whole or tutor_id = me)
              order by created_at desc limit 200) h
      join profiles t on t.id = h.tutor_id), '[]'),
    'cards', jsonb_build_object(
      'total', (select count(*) from review_cards where student_id = p_student and archived_at is null and (whole or created_by = me)),
      'due', (select count(*) from review_cards where student_id = p_student and archived_at is null and due_at <= now()
                and (whole or created_by = me))));
end $$;
revoke execute on function student_workspace(uuid) from public, anon;
grant execute on function student_workspace(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Each lesson's plan in timed steps (14.9), the tutor's only
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists lesson_plans (
  lesson_id  uuid primary key references lessons(id) on delete cascade,
  tutor_id   uuid not null references profiles(id) on delete cascade,
  steps      jsonb not null default '[]'::jsonb,   -- [{"id":"s1","title":"…","min":10,"done":false,"carried":false}]
  updated_at timestamptz not null default now()
);
alter table lesson_plans enable row level security;   -- no policies: through the functions only
revoke all on lesson_plans from anon, authenticated;

create or replace function save_lesson_plan(p_lesson uuid, p_steps jsonb) returns timestamptz
language plpgsql volatile security definer set search_path = public as $$
declare l lessons; e jsonb; n int; total int := 0; clean jsonb := '[]'::jsonb;
begin
  if auth.uid() is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.tutor_id <> auth.uid() then raise exception 'Lesson not found'; end if;
  if coalesce(jsonb_typeof(coalesce(p_steps, 'null'::jsonb)), '') <> 'array' then raise exception 'The plan could not be read'; end if;
  n := jsonb_array_length(p_steps);
  if n > 30 then raise exception 'Add 1 to 30 steps'; end if;
  for e in select * from jsonb_array_elements(p_steps) loop
    if char_length(trim(coalesce(e->>'title', ''))) not between 1 and 120 then raise exception 'Write every step (120 letters at most)'; end if;
    if coalesce(jsonb_typeof(e->'min'), '') <> 'number' or (e->>'min')::int not between 1 and 180 then raise exception 'Each step takes 1 to 180 minutes'; end if;
    total := total + (e->>'min')::int;
    clean := clean || jsonb_build_array(jsonb_build_object('id', left(coalesce(e->>'id', ''), 40), 'title', trim(e->>'title'),
      'min', (e->>'min')::int, 'done', coalesce((e->>'done')::boolean, false), 'carried', coalesce((e->>'carried')::boolean, false)));
  end loop;
  if total > 600 then raise exception 'A plan is 10 hours at most'; end if;
  insert into lesson_plans (lesson_id, tutor_id, steps, updated_at) values (l.id, l.tutor_id, clean, now())
  on conflict (lesson_id) do update set steps = excluded.steps, updated_at = now();
  return now();
end $$;
revoke execute on function save_lesson_plan(uuid, jsonb) from public, anon;
grant execute on function save_lesson_plan(uuid, jsonb) to authenticated;

-- The lesson's plan, and the steps not done in the last earlier lesson with the same student that had a
-- plan (the app offers them at the top of a new plan).
create or replace function lesson_plan(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l lessons; p lesson_plans; prev record;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.tutor_id <> auth.uid() then raise exception 'Lesson not found'; end if;
  select * into p from lesson_plans where lesson_id = l.id;
  select lp.steps, l2.id, l2.starts_at into prev from lessons l2 join lesson_plans lp on lp.lesson_id = l2.id
    where l2.tutor_id = l.tutor_id and l2.student_id = l.student_id and l2.id <> l.id and l2.starts_at < l.starts_at
      and l2.status <> 'cancelled'
    order by l2.starts_at desc limit 1;
  return jsonb_build_object(
    'saved', p.lesson_id is not null,
    'steps', coalesce(p.steps, '[]'::jsonb),
    'updated_at', p.updated_at,
    'carried', coalesce((select jsonb_agg(s - 'done' || jsonb_build_object('done', false, 'carried', true))
                         from jsonb_array_elements(coalesce(prev.steps, '[]'::jsonb)) s
                         where not coalesce((s->>'done')::boolean, false)), '[]'::jsonb),
    'carried_from', prev.id, 'carried_from_at', prev.starts_at);
end $$;
revoke execute on function lesson_plan(uuid) from public, anon;
grant execute on function lesson_plan(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Arabic for the new refusals (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1601, 'Unknown kind of question', 'نوع سؤال غير معروف'),
  (1602, 'The question is too long', 'السؤال طويل جداً'),
  (1603, 'Write the question', 'اكتب السؤال'),
  (1604, 'A multiple-choice question needs 2 to 6 choices', 'سؤال الاختيار من متعدد يحتاج من 2 إلى 6 خيارات'),
  (1605, 'Write every choice \(200 letters at most\)', 'اكتب كل الخيارات (200 حرف كحد أقصى)'),
  (1606, 'Mark the right answer', 'حدّد الإجابة الصحيحة'),
  (1607, 'A matching question needs 2 to 8 pairs', 'سؤال التوصيل يحتاج من 2 إلى 8 أزواج'),
  (1608, 'Write both sides of every pair \(200 letters at most\)', 'اكتب طرفي كل زوج (200 حرف كحد أقصى)'),
  (1609, 'The right sides of a matching question must all be different', 'يجب أن تختلف كل الأطراف الثانية في سؤال التوصيل'),
  (1610, 'A spot-the-mistake question needs 2 to 10 lines', 'سؤال اكتشف الخطأ يحتاج من 2 إلى 10 أسطر'),
  (1611, 'Write every line \(300 letters at most\)', 'اكتب كل الأسطر (300 حرف كحد أقصى)'),
  (1612, 'Mark the line with the mistake', 'حدّد السطر الذي فيه الخطأ'),
  (1613, 'The item could not be read', 'تعذّرت قراءة العنصر'),
  (1614, 'Add 1 to 50 questions', 'أضف من 1 إلى 50 سؤالاً'),
  (1615, 'Add 1 to 30 steps', 'أضف من 1 إلى 30 خطوة'),
  (1616, 'Write every step \(120 letters at most\)', 'اكتب كل الخطوات (120 حرفاً كحد أقصى)'),
  (1617, 'Each step takes 1 to 180 minutes', 'مدة كل خطوة من 1 إلى 180 دقيقة'),
  (1618, 'A plan is 10 hours at most', 'الخطة 10 ساعات كحد أقصى'),
  (1619, 'The text is too long', 'النص طويل جداً'),
  (1620, 'The item is too big', 'العنصر كبير جداً'),
  (1621, 'Item not found', 'العنصر غير موجود'),
  (1622, 'Unknown kind of item', 'نوع عنصر غير معروف'),
  (1623, 'Write a title \(120 letters at most\)', 'اكتب عنواناً (120 حرفاً كحد أقصى)'),
  (1624, 'The unit name is too long', 'اسم الوحدة طويل جداً'),
  (1625, 'Unknown subject', 'مادة غير معروفة'),
  (1626, 'Unknown level', 'مرحلة غير معروفة'),
  (1627, 'Choose a school year from 1 to 12', 'اختر صفاً من 1 إلى 12'),
  (1628, 'Unknown track', 'فرع غير معروف'),
  (1629, 'A level test needs a subject', 'اختبار تحديد المستوى يحتاج مادة'),
  (1630, 'The time limit is 1 to 180 minutes', 'الوقت المحدد من 1 إلى 180 دقيقة'),
  (1631, 'Unknown kind of material', 'نوع مادة غير معروف'),
  (1632, 'Add a file or write the text', 'أضف ملفاً أو اكتب النص'),
  (1633, 'The file is not in your folder', 'الملف ليس في مجلدك'),
  (1634, 'The file is not in the library folder', 'الملف ليس في مجلد المكتبة'),
  (1635, 'You have reached 500 items. Archive some first\.', 'وصلت إلى 500 عنصر. أرشف بعضها أولاً.'),
  (1636, 'Choose why you may share it', 'اختر لماذا يحق لك مشاركته'),
  (1637, 'Choose the subject before sharing', 'اختر المادة قبل المشاركة'),
  (1638, 'Write the reason', 'اكتب السبب'),
  (1639, 'Materials are used from the library as they are', 'المواد تُستخدم من المكتبة كما هي'),
  (1640, 'You have already reported this item', 'أبلغت عن هذا العنصر من قبل'),
  (1641, 'The answers could not be read', 'تعذّرت قراءة الإجابات'),
  (1642, 'You have handed in many tests today. Try again tomorrow\.', 'سلّمت اختبارات كثيرة اليوم. حاول غداً.'),
  (1643, 'The plan could not be read', 'تعذّرت قراءة الخطة'),
  (1644, 'Your item is in the Dars library', 'أُضيف عنصرك إلى مكتبة درس'),
  (1645, 'Your item was not added to the library', 'لم يُضف عنصرك إلى المكتبة')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
