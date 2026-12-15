-- AI lesson report draft with Google Gemini (16 Dec 2026), the part of batch 10 (14.5) that was left out.
--   The tutor presses «اكتب مسودة» in the lesson report screen. The edge function ai-lesson-draft reads what the
--   lesson has (subject, level, length, the participation totals, the shared notes, the lesson plan and the
--   tutor's own quick points), takes out names, phone numbers, e-mails and links, asks Gemini for a short draft
--   and saves it on the lesson. The tutor edits it; only the tutor's own text is ever sent (save_lesson_summary).
--   No audio is recorded or sent.
--   It works only when all of these are true:
--     * the Gemini key is set as the Supabase secret GEMINI_API_KEY (the owner adds it, never in chat or the repo);
--     * the edge function ai-lesson-draft is deployed;
--     * the app setting 'ai_report_enabled' is true (dashboard > Settings; it stays false until the owner turns it on);
--     * the tutor and the student both switched it on for themselves (set_ai_report_ok, batch 10).
--   Free-tier limit: at most 'ai_report_daily_cap' drafts in any 24 hours for the whole of Dars (default 200),
--   and at most 3 tries per lesson in 24 hours. Failed tries count too (they reached Google).
-- Safe to run more than once; deletes no data. Old app versions keep working: lesson_report_info only gains a key.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Settings (the dashboard can change them)
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('ai_report_daily_cap', '200'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_report_model', '"gemini-3.5-flash-lite"'::jsonb) on conflict (key) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. One row per try: no lesson content and no draft text, only who, when and how it went
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists ai_draft_log (
  id         uuid primary key default gen_random_uuid(),
  lesson_id  uuid not null references lessons(id) on delete cascade,
  tutor_id   uuid not null references profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  ok         boolean,                                   -- null = still running, true = draft saved, false = failed
  error      text check (char_length(error) <= 40)
);
create index if not exists ai_draft_log_time on ai_draft_log (created_at);
create index if not exists ai_draft_log_lesson on ai_draft_log (lesson_id, created_at);
alter table ai_draft_log enable row level security;   -- no policies: the functions below only
revoke all on ai_draft_log from anon, authenticated;

-- How many tries this lesson has left in the last 24 hours.
create or replace function ai_draft_tries_left(p_lesson uuid) returns int
language sql stable security definer set search_path = public as $$
  select greatest(0, 3 - (select count(*)::int from ai_draft_log
                          where lesson_id = p_lesson and created_at > now() - interval '24 hours'));
$$;
revoke execute on function ai_draft_tries_left(uuid) from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The edge function's two calls (service role only: the app cannot call them)
-- ─────────────────────────────────────────────────────────────────────────────
-- Checks every rule, counts the try, and returns the lesson's content for the prompt plus the two names
-- (the names are used by the function only to take them OUT of the text; they are never sent to Gemini).
-- A refusal returns {"error": "<code>"}: off, not_found, not_yet, consent, lesson_limit, daily_limit.
create or replace function ai_draft_start(p_user uuid, p_lesson uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare l lessons%rowtype; both_ok boolean; cap int; used int; log_id uuid; model text;
  subj subjects%rowtype; lvl study_levels%rowtype; notes text; plan jsonb; names jsonb;
begin
  if not ai_report_enabled() then return jsonb_build_object('error', 'off'); end if;
  if not exists (select 1 from profiles where id = p_user and status = 'active') then
    return jsonb_build_object('error', 'not_found');
  end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.tutor_id <> p_user then return jsonb_build_object('error', 'not_found'); end if;
  if l.status not in ('confirmed', 'delivered') or l.starts_at > now() then
    return jsonb_build_object('error', 'not_yet');
  end if;
  select coalesce(bool_and(ai_report_ok), false) and count(*) = 2 into both_ok
    from profiles where id in (l.tutor_id, l.student_id);
  if not both_ok then return jsonb_build_object('error', 'consent'); end if;

  -- one try at a time across Dars, so two tutors at the same moment cannot pass the cap together
  perform pg_advisory_xact_lock(hashtext('dars_ai_draft_cap'));
  if ai_draft_tries_left(l.id) <= 0 then return jsonb_build_object('error', 'lesson_limit'); end if;
  select greatest(coalesce((select (value #>> '{}')::int from app_settings where key = 'ai_report_daily_cap'), 200), 0) into cap;
  select count(*) into used from ai_draft_log where created_at > now() - interval '24 hours';
  if used >= cap then return jsonb_build_object('error', 'daily_limit'); end if;

  insert into ai_draft_log (lesson_id, tutor_id) values (l.id, p_user) returning id into log_id;

  select coalesce((select value #>> '{}' from app_settings where key = 'ai_report_model'), 'gemini-3.5-flash-lite') into model;
  select * into subj from subjects where id = l.subject_id;
  select * into lvl from study_levels where id = l.level_id;
  select left(body, 6000) into notes from lesson_notes where lesson_id = l.id;
  select coalesce(jsonb_agg(jsonb_build_object('title', left(s->>'title', 200), 'min', s->'min', 'done', s->'done')), '[]'::jsonb)
    into plan from lesson_plans p, jsonb_array_elements(p.steps) s where p.lesson_id = l.id;
  select jsonb_build_object(
           'student', (select full_name from profiles where id = l.student_id),
           'tutor', (select full_name from profiles where id = l.tutor_id))
    into names;
  return jsonb_build_object(
    'log_id', log_id,
    'model', model,
    'subject_ar', subj.name_ar, 'subject_en', subj.name_en,
    'level_ar', lvl.name_ar, 'level_en', lvl.name_en,
    'minutes', l.duration_min,
    'participation', lesson_participation_totals_of(l.id),
    'notes', coalesce(notes, ''),
    'plan', coalesce(plan, '[]'::jsonb),
    'names', names,
    'tries_left', ai_draft_tries_left(l.id));
end $$;

-- lesson_participation_totals() checks auth.uid(); the service role has none, so the same sums without the check.
create or replace function lesson_participation_totals_of(p_lesson uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'tutor_talk_sec', coalesce(sum(tutor_talk_sec), 0), 'student_talk_sec', coalesce(sum(student_talk_sec), 0),
           'room_sec', coalesce(sum(room_sec), 0),
           'tutor_board', coalesce(sum(tutor_board), 0), 'student_board', coalesce(sum(student_board), 0),
           'tutor_chars', coalesce(sum(tutor_chars), 0), 'student_chars', coalesce(sum(student_chars), 0),
           'sessions', count(*))
    from lesson_participation where lesson_id = p_lesson;
$$;
revoke execute on function lesson_participation_totals_of(uuid) from public, anon, authenticated;

revoke execute on function ai_draft_start(uuid, uuid) from public, anon, authenticated;
grant execute on function ai_draft_start(uuid, uuid) to service_role;

-- Saves the draft (or the failure) of one try. The draft lands on the lesson for the tutor to edit; it is never
-- sent to the student by itself.
create or replace function ai_draft_finish(p_log uuid, p_draft text, p_error text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare g ai_draft_log%rowtype; d text := nullif(btrim(coalesce(p_draft, '')), '');
begin
  select * into g from ai_draft_log where id = p_log;
  if g.id is null or g.ok is not null then return; end if;   -- unknown or already finished: nothing to do
  if d is not null then
    update lessons set ai_draft = left(d, 4000), ai_draft_at = now() where id = g.lesson_id;
    update ai_draft_log set ok = true where id = g.id;
  else
    update ai_draft_log set ok = false, error = left(coalesce(nullif(p_error, ''), 'empty'), 40) where id = g.id;
  end if;
end $$;
revoke execute on function ai_draft_finish(uuid, text, text) from public, anon, authenticated;
grant execute on function ai_draft_finish(uuid, text, text) to service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. The report screen also learns how many tries are left (old apps ignore the new key)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function lesson_report_info(p_lesson uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); l lessons%rowtype; on_ boolean := ai_report_enabled(); both_ok boolean;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  select coalesce(bool_and(ai_report_ok), false) and count(*) = 2 into both_ok
    from profiles where id in (l.tutor_id, l.student_id);
  return jsonb_build_object(
    'participation', lesson_participation_totals(l.id),
    'summary', l.summary,
    'ai_enabled', on_,
    'ai_both_ok', on_ and both_ok,
    'ai_draft', case when on_ and both_ok then l.ai_draft end,
    'ai_draft_at', case when on_ and both_ok then l.ai_draft_at end,
    'ai_tries_left', case when on_ and both_ok then ai_draft_tries_left(l.id) end);
end $$;
revoke execute on function lesson_report_info(uuid) from public, anon;
grant execute on function lesson_report_info(uuid) to authenticated;
