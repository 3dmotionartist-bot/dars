-- Batch 9 (15 Dec 2026): the lesson room, part B, and the student's workspace.
--   13.4  shared notes of each lesson (Arabic and English, maths symbols): saved per lesson.
--   13.7  the room's board is saved per lesson too, so the student's workspace can show it again.
--   13.6  review cards with spaced repetition (the student reviews them on the phone).
--   13.7  homework with a due date, answered by photo (and text); the tutor writes feedback; the parent of a
--         linked teen can see it. The student's workspace lists lessons (notes, board, files), homework, cards.
--   14.4  a task before the lesson: homework of kind 'before_lesson', due when the lesson starts.
--   13.5  (corrections in the chat need nothing here: a correction is a quoted reply whose text starts with ✏️.)
--   14.3  (the PDF download is made in the app from the saved notes and board.)
-- Safe to run more than once; deletes no data. Old app versions don't use any of it.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Who may see what
-- ─────────────────────────────────────────────────────────────────────────────
-- The signed-in person is the approved parent of this (teen) account.
create or replace function is_parent_of(p_student uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from parent_links where student_id = p_student and parent_id = auth.uid() and status = 'approved');
$$;
revoke execute on function is_parent_of(uuid) from public, anon;
grant execute on function is_parent_of(uuid) to authenticated;

-- The signed-in person may read this lesson's saved notes and board: its tutor, its student, the student's
-- approved parent, or a Dars admin.
create or replace function can_read_lesson(p_lesson uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lessons l where l.id = p_lesson
                 and (auth.uid() in (l.student_id, l.tutor_id) or is_parent_of(l.student_id) or is_admin()));
$$;
revoke execute on function can_read_lesson(uuid) from public, anon;
grant execute on function can_read_lesson(uuid) to authenticated;

-- This tutor has (or had) a lesson with this student that was not cancelled.
create or replace function taught_together(p_tutor uuid, p_student uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lessons l where l.tutor_id = p_tutor and l.student_id = p_student and l.status <> 'cancelled');
$$;
revoke execute on function taught_together(uuid, uuid) from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Notes and board of each lesson (13.4, 13.7)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists lesson_notes (
  lesson_id  uuid primary key references lessons(id) on delete cascade,
  body       text not null default '' check (char_length(body) <= 20000),
  updated_by uuid references profiles(id),
  updated_at timestamptz not null default now()
);
alter table lesson_notes enable row level security;
drop policy if exists lesson_notes_read on lesson_notes;
create policy lesson_notes_read on lesson_notes for select to authenticated using (can_read_lesson(lesson_id));
revoke insert, update, delete on lesson_notes from anon, authenticated;
grant select on lesson_notes to authenticated;

create table if not exists lesson_boards (
  lesson_id  uuid primary key references lessons(id) on delete cascade,
  doc        jsonb not null,               -- {"v": 2, "ops": [...]}: the room's board as operations
  updated_by uuid references profiles(id),
  updated_at timestamptz not null default now()
);
alter table lesson_boards enable row level security;
drop policy if exists lesson_boards_read on lesson_boards;
create policy lesson_boards_read on lesson_boards for select to authenticated using (can_read_lesson(lesson_id));
revoke insert, update, delete on lesson_boards from anon, authenticated;
grant select on lesson_boards to authenticated;

-- The tutor or the student of the lesson saves its notes (the newest save wins).
create or replace function save_lesson_notes(p_lesson uuid, p_body text) returns timestamptz
language plpgsql volatile security definer set search_path = public as $$
declare l lessons;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or auth.uid() not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
  if char_length(coalesce(p_body, '')) > 20000 then raise exception 'The notes are longer than 20,000 characters'; end if;
  insert into lesson_notes (lesson_id, body, updated_by, updated_at) values (p_lesson, coalesce(p_body, ''), auth.uid(), now())
  on conflict (lesson_id) do update set body = excluded.body, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  return now();
end $$;
revoke execute on function save_lesson_notes(uuid, text) from public, anon;
grant execute on function save_lesson_notes(uuid, text) to authenticated;

-- The tutor or the student of the lesson saves its board (2 MB at most).
create or replace function save_lesson_board(p_lesson uuid, p_doc jsonb) returns timestamptz
language plpgsql volatile security definer set search_path = public as $$
declare l lessons;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or auth.uid() not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
  if p_doc is null or jsonb_typeof(p_doc) <> 'object' or coalesce(jsonb_typeof(p_doc -> 'ops'), '') <> 'array' then
    raise exception 'The board could not be read';
  end if;
  if octet_length(p_doc::text) > 2 * 1024 * 1024 then raise exception 'The board is too big to save'; end if;
  insert into lesson_boards (lesson_id, doc, updated_by, updated_at) values (p_lesson, p_doc, auth.uid(), now())
  on conflict (lesson_id) do update set doc = excluded.doc, updated_by = excluded.updated_by, updated_at = excluded.updated_at;
  return now();
end $$;
revoke execute on function save_lesson_board(uuid, jsonb) from public, anon;
grant execute on function save_lesson_board(uuid, jsonb) to authenticated;

-- One lesson's saved notes, board and files (for the workspace and the PDF download).
create or replace function lesson_saved(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not can_read_lesson(p_lesson) then raise exception 'Not allowed' using errcode = '42501'; end if;
  return jsonb_build_object(
    'notes', (select body from lesson_notes where lesson_id = p_lesson),
    'notes_at', (select updated_at from lesson_notes where lesson_id = p_lesson),
    'board', (select doc from lesson_boards where lesson_id = p_lesson),
    'board_at', (select updated_at from lesson_boards where lesson_id = p_lesson),
    'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name, 'kind', f.kind, 'pages', f.pages)
                                        order by f.created_at)
                       from lesson_files f where f.lesson_id = p_lesson), '[]'));
end $$;
revoke execute on function lesson_saved(uuid) from public, anon;
grant execute on function lesson_saved(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Review cards with spaced repetition (13.6)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists review_cards (
  id             uuid primary key default gen_random_uuid(),
  student_id     uuid not null references profiles(id) on delete cascade,
  created_by     uuid not null references profiles(id),
  lesson_id      uuid references lessons(id) on delete set null,
  front          text not null check (char_length(front) between 1 and 500),
  back           text not null check (char_length(back) between 1 and 1000),
  due_at         timestamptz not null default now(),
  interval_days  numeric(9,3) not null default 0,
  ease           numeric(4,2) not null default 2.5,
  reps           int not null default 0,
  lapses         int not null default 0,
  last_grade     int,
  last_review_at timestamptz,
  archived_at    timestamptz,
  created_at     timestamptz not null default now()
);
create index if not exists review_cards_due on review_cards (student_id, due_at) where archived_at is null;
alter table review_cards enable row level security;
drop policy if exists review_cards_read on review_cards;
create policy review_cards_read on review_cards for select to authenticated
  using (student_id = (select auth.uid()) or created_by = (select auth.uid()) or is_parent_of(student_id) or (select is_admin()));
revoke insert, update, delete on review_cards from anon, authenticated;
grant select on review_cards to authenticated;

-- A new card for a student: the student for himself, or a tutor for one of his students. With a lesson, the
-- student is that lesson's student.
create or replace function add_review_card(p_student uuid, p_front text, p_back text, p_lesson uuid default null) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); l lessons; s uuid := p_student; new_id uuid;
begin
  if me is null then raise exception 'Sign in first'; end if;
  if p_lesson is not null then
    select * into l from lessons where id = p_lesson;
    if not found or me not in (l.student_id, l.tutor_id) then raise exception 'Not your lesson'; end if;
    s := l.student_id;
  end if;
  if s is null then raise exception 'Not your student'; end if;
  if me <> s and not taught_together(me, s) then raise exception 'Not your student'; end if;
  if char_length(trim(coalesce(p_front, ''))) = 0 or char_length(trim(coalesce(p_back, ''))) = 0 then
    raise exception 'Write both sides of the card';
  end if;
  if char_length(p_front) > 500 or char_length(p_back) > 1000 then raise exception 'The card is too long'; end if;
  if (select count(*) from review_cards where student_id = s and archived_at is null) >= 2000 then
    raise exception 'Too many review cards';
  end if;
  insert into review_cards (student_id, created_by, lesson_id, front, back)
  values (s, me, p_lesson, trim(p_front), trim(p_back)) returning id into new_id;
  return new_id;
end $$;
revoke execute on function add_review_card(uuid, text, text, uuid) from public, anon;
grant execute on function add_review_card(uuid, text, text, uuid) to authenticated;

-- The student answers a card: 0 = again, 1 = hard, 2 = good, 3 = easy (the same rule as review_rule.dart).
create or replace function review_card(p_card uuid, p_grade int) returns timestamptz
language plpgsql volatile security definer set search_path = public as $$
declare c review_cards; iv numeric; e numeric; r int; lp int; due timestamptz;
begin
  select * into c from review_cards where id = p_card and archived_at is null for update;
  if not found or c.student_id <> auth.uid() then raise exception 'Not your card'; end if;
  if p_grade is null or p_grade not between 0 and 3 then raise exception 'Wrong answer'; end if;
  iv := c.interval_days; e := c.ease; r := c.reps; lp := c.lapses;
  if p_grade = 0 then
    r := 0; lp := lp + 1; e := greatest(1.3, e - 0.2); iv := 0;
    due := now() + interval '10 minutes';
  else
    if p_grade = 1 then
      iv := case when r = 0 then 1 else greatest(1, round(iv * 1.2, 3)) end;
      e := greatest(1.3, e - 0.15);
    elsif p_grade = 2 then
      iv := case when r = 0 then 1 when r = 1 then 3 else round(iv * e, 3) end;
    else
      iv := case when r = 0 then 3 else round(iv * e * 1.3, 3) end;
      e := least(3.5, e + 0.15);
    end if;
    iv := least(365, iv);
    r := r + 1;
    due := now() + make_interval(secs => (iv * 86400)::double precision);
  end if;
  update review_cards set interval_days = iv, ease = e, reps = r, lapses = lp, last_grade = p_grade,
         last_review_at = now(), due_at = due
  where id = p_card;
  return due;
end $$;
revoke execute on function review_card(uuid, int) from public, anon;
grant execute on function review_card(uuid, int) to authenticated;

-- The student, or whoever made the card, puts it away (it stays stored).
create or replace function archive_review_card(p_card uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  update review_cards set archived_at = coalesce(archived_at, now())
  where id = p_card and auth.uid() in (student_id, created_by);
  if not found then raise exception 'Not your card'; end if;
end $$;
revoke execute on function archive_review_card(uuid) from public, anon;
grant execute on function archive_review_card(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Homework and the task before the lesson (13.7, 14.4)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists homework (
  id           uuid primary key default gen_random_uuid(),
  tutor_id     uuid not null references profiles(id),
  student_id   uuid not null references profiles(id) on delete cascade,
  lesson_id    uuid references lessons(id) on delete set null,
  kind         text not null default 'homework' check (kind in ('homework', 'before_lesson')),
  title        text not null check (char_length(title) between 1 and 120),
  details      text not null default '' check (char_length(details) <= 2000),
  due_at       timestamptz,
  answer_text  text not null default '' check (char_length(answer_text) <= 4000),
  answer_files text[] not null default '{}',
  answered_at  timestamptz,
  feedback     text not null default '' check (char_length(feedback) <= 2000),
  reviewed_at  timestamptz,
  cancelled_at timestamptz,
  created_at   timestamptz not null default now()
);
create index if not exists homework_student on homework (student_id, created_at desc);
create index if not exists homework_tutor on homework (tutor_id, created_at desc);
create unique index if not exists homework_one_task_per_lesson on homework (lesson_id)
  where kind = 'before_lesson' and cancelled_at is null;
alter table homework enable row level security;
drop policy if exists homework_read on homework;
create policy homework_read on homework for select to authenticated
  using (tutor_id = (select auth.uid()) or student_id = (select auth.uid()) or is_parent_of(student_id) or (select is_admin()));
revoke insert, update, delete on homework from anon, authenticated;
grant select on homework to authenticated;

-- The tutor gives homework to one of his students, or a task before one of his coming lessons (one task a
-- lesson: giving it again changes it). The student gets a notification.
create or replace function assign_homework(p_student uuid, p_title text, p_details text, p_due timestamptz,
                                           p_lesson uuid default null, p_kind text default 'homework') returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); l lessons; s uuid := p_student; due timestamptz := p_due; hid uuid; k text := coalesce(p_kind, 'homework');
begin
  if me is null then raise exception 'Sign in first'; end if;
  if not exists (select 1 from tutor_profiles where user_id = me) then raise exception 'Tutors only'; end if;
  if k not in ('homework', 'before_lesson') then raise exception 'Wrong kind of homework'; end if;
  if k = 'before_lesson' and p_lesson is null then raise exception 'Choose the lesson'; end if;
  if p_lesson is not null then
    select * into l from lessons where id = p_lesson;
    if not found or l.tutor_id <> me then raise exception 'Not your lesson'; end if;
    s := l.student_id;
  end if;
  if s is null or not taught_together(me, s) then raise exception 'Not your student'; end if;
  if char_length(trim(coalesce(p_title, ''))) = 0 then raise exception 'Write a title'; end if;
  if char_length(p_title) > 120 or char_length(coalesce(p_details, '')) > 2000 then raise exception 'The homework text is too long'; end if;
  if k = 'before_lesson' then
    if l.status not in ('confirmed', 'pending_payment') or l.starts_at <= now() then
      raise exception 'The lesson has already started';
    end if;
    due := l.starts_at;
    select id into hid from homework where lesson_id = p_lesson and kind = 'before_lesson' and cancelled_at is null;
    if hid is not null then
      update homework set title = trim(p_title), details = coalesce(p_details, ''), due_at = due where id = hid;
      return hid;
    end if;
  elsif due is not null and due < now() - interval '1 minute' then
    raise exception 'The due date has passed';
  end if;
  insert into homework (tutor_id, student_id, lesson_id, kind, title, details, due_at)
  values (me, s, p_lesson, k, trim(p_title), coalesce(p_details, ''), due) returning id into hid;
  perform push_notification(s,
    case when k = 'before_lesson' then 'A task before your lesson' else 'New homework' end,
    trim(p_title),
    jsonb_build_object('type', 'homework', 'homework_id', hid,
                       'title_ar', case when k = 'before_lesson' then 'مهمة قبل الدرس' else 'واجب جديد' end,
                       'body_ar', trim(p_title)));
  return hid;
end $$;
revoke execute on function assign_homework(uuid, text, text, timestamptz, uuid, text) from public, anon;
grant execute on function assign_homework(uuid, text, text, timestamptz, uuid, text) to authenticated;

-- The tutor takes back homework that was not answered yet (it stays stored, marked cancelled).
create or replace function cancel_homework(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare h homework;
begin
  select * into h from homework where id = p_id;
  if not found or h.tutor_id <> auth.uid() then raise exception 'Not your homework'; end if;
  if h.answered_at is not null then raise exception 'The student has already answered'; end if;
  update homework set cancelled_at = coalesce(cancelled_at, now()) where id = p_id;
end $$;
revoke execute on function cancel_homework(uuid) from public, anon;
grant execute on function cancel_homework(uuid) to authenticated;

-- The student answers (text and up to 6 photos or PDFs from his homework folder). He may answer again until
-- the tutor has reviewed it. The tutor gets a notification.
create or replace function answer_homework(p_id uuid, p_text text, p_files text[] default '{}') returns timestamptz
language plpgsql volatile security definer set search_path = public as $$
declare h homework; f text; files text[] := coalesce(p_files, '{}');
begin
  select * into h from homework where id = p_id and cancelled_at is null;
  if not found or h.student_id <> auth.uid() then raise exception 'Not your homework'; end if;
  if h.reviewed_at is not null then raise exception 'The tutor has already reviewed it'; end if;
  if char_length(trim(coalesce(p_text, ''))) = 0 and cardinality(files) = 0 then raise exception 'Write an answer or add a photo'; end if;
  if char_length(coalesce(p_text, '')) > 4000 then raise exception 'The answer is too long'; end if;
  if cardinality(files) > 6 then raise exception 'At most 6 files'; end if;
  foreach f in array files loop
    if f not like 'homework/' || auth.uid()::text || '/' || p_id::text || '/%' or f like '%..%' then
      raise exception 'Wrong file place';
    end if;
  end loop;
  update homework set answer_text = coalesce(p_text, ''), answer_files = files, answered_at = now() where id = p_id;
  perform push_notification(h.tutor_id, 'Homework answered', h.title,
    jsonb_build_object('type', 'homework', 'homework_id', p_id, 'title_ar', 'تمت الإجابة على الواجب', 'body_ar', h.title));
  return now();
end $$;
revoke execute on function answer_homework(uuid, text, text[]) from public, anon;
grant execute on function answer_homework(uuid, text, text[]) to authenticated;

-- The tutor writes feedback on an answer. The student gets a notification.
create or replace function review_homework(p_id uuid, p_feedback text) returns timestamptz
language plpgsql volatile security definer set search_path = public as $$
declare h homework;
begin
  select * into h from homework where id = p_id and cancelled_at is null;
  if not found or h.tutor_id <> auth.uid() then raise exception 'Not your homework'; end if;
  if h.answered_at is null then raise exception 'Nothing to review yet'; end if;
  if char_length(coalesce(p_feedback, '')) > 2000 then raise exception 'The homework text is too long'; end if;
  update homework set feedback = coalesce(p_feedback, ''), reviewed_at = now() where id = p_id;
  perform push_notification(h.student_id, 'Your homework was reviewed', h.title,
    jsonb_build_object('type', 'homework', 'homework_id', p_id, 'title_ar', 'تمت مراجعة واجبك', 'body_ar', h.title));
  return now();
end $$;
revoke execute on function review_homework(uuid, text) from public, anon;
grant execute on function review_homework(uuid, text) to authenticated;

-- Storage: "homework/<student>/<homework id>/<file>" — the student writes his own folder of his own homework;
-- the tutor of that homework and the student's approved parent can read it.
create or replace function can_read_homework_file(p_owner text, p_homework text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare re text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if p_owner is null or p_homework is null or p_owner !~* re or p_homework !~* re then return false; end if;
  return exists (select 1 from homework h where h.id = p_homework::uuid and h.student_id = p_owner::uuid
                 and (auth.uid() in (h.student_id, h.tutor_id) or is_parent_of(h.student_id) or is_admin()));
end $$;
revoke execute on function can_read_homework_file(text, text) from public, anon;
grant execute on function can_read_homework_file(text, text) to authenticated;

do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('homework', 'homework', false, 10 * 1024 * 1024,
          array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
                                 allowed_mime_types = excluded.allowed_mime_types;

  execute $p$drop policy if exists "homework write" on storage.objects$p$;
  execute $p$create policy "homework write" on storage.objects for insert to authenticated
    with check (bucket_id = 'homework'
                and (storage.foldername(name))[1] = (select auth.uid())::text
                and public.can_read_homework_file((storage.foldername(name))[1], (storage.foldername(name))[2]))$p$;
  execute $p$drop policy if exists "homework read" on storage.objects$p$;
  execute $p$create policy "homework read" on storage.objects for select to authenticated
    using (bucket_id = 'homework' and public.can_read_homework_file((storage.foldername(name))[1], (storage.foldername(name))[2]))$p$;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. The student's workspace (13.7): lessons with their notes, board and files, homework, review cards.
--    The student and his approved parent see all of it; a tutor sees only what is between him and the student.
-- ─────────────────────────────────────────────────────────────────────────────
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
        'reviewed_at', h.reviewed_at, 'created_at', h.created_at) order by h.created_at desc)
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
-- 6. Arabic for the new refusals (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1401, 'The notes are longer than 20,000 characters', 'الملاحظات أطول من 20,000 حرف'),
  (1402, 'The board could not be read', 'تعذّرت قراءة اللوح'),
  (1403, 'The board is too big to save', 'اللوح أكبر من أن يُحفظ'),
  (1404, 'Not your student', 'هذا ليس طالبك'),
  (1405, 'Write both sides of the card', 'اكتب وجهي البطاقة'),
  (1406, 'The card is too long', 'البطاقة طويلة جداً'),
  (1407, 'Too many review cards', 'بطاقات مراجعة كثيرة'),
  (1408, 'Not your card', 'هذه ليست بطاقتك'),
  (1409, 'Wrong answer', 'إجابة غير صحيحة'),
  (1410, 'Tutors only', 'للمعلمين فقط'),
  (1411, 'Wrong kind of homework', 'نوع واجب غير صحيح'),
  (1412, 'Write a title', 'اكتب عنواناً'),
  (1413, 'The homework text is too long', 'نص الواجب طويل جداً'),
  (1414, 'Choose the lesson', 'اختر الدرس'),
  (1415, 'The lesson has already started', 'بدأ الدرس بالفعل'),
  (1416, 'The due date has passed', 'موعد التسليم مضى'),
  (1417, 'Not your homework', 'هذا ليس واجبك'),
  (1418, 'The student has already answered', 'أجاب الطالب بالفعل'),
  (1419, 'The tutor has already reviewed it', 'راجعه المعلّم بالفعل'),
  (1420, 'Write an answer or add a photo', 'اكتب إجابة أو أضف صورة'),
  (1421, 'The answer is too long', 'الإجابة طويلة جداً'),
  (1422, 'At most 6 files', '6 ملفات كحد أقصى'),
  (1423, 'Nothing to review yet', 'لا يوجد ما يُراجع بعد'),
  (1424, 'A task before your lesson', 'مهمة قبل الدرس'),
  (1425, 'New homework', 'واجب جديد'),
  (1426, 'Homework answered', 'تمت الإجابة على الواجب'),
  (1427, 'Your homework was reviewed', 'تمت مراجعة واجبك')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
