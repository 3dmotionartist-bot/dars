-- Batch 5 — rating pop-up after the lesson (6.3), profile stats (9.1), quality badges (9.2).
-- Safe to run twice. Deletes no data. Older builds keep working: leave_review, public_tutors and search_tutors are
-- not changed; the new numbers come from tutor_extras().
--
-- Choices made for now (the owner can change them):
--   * Badges: the suggested list below (the owner can rename, hide or add in review_badges). A student picks up to 3.
--   * A lesson can be rated as soon as it has ended (it no longer waits for "delivered").
--   * Badges show once 2 students gave the same one; the profile shows them all, the search card the top 2.
--   * Stats show only with enough data: attendance after 5 lessons, lessons per student after 3 students,
--     response time after 3 answered chats.
--   * Reminders: the student 24 hours after the lesson if not rated; the tutor 30 minutes after the lesson if no summary.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Badges (9.2)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists review_badges (
  code    text primary key check (code ~ '^[a-z_]{2,30}$'),
  name_ar text not null,
  name_en text not null,
  sort    int  not null default 0,
  active  boolean not null default true
);
alter table review_badges enable row level security;
drop policy if exists public_read on review_badges;
create policy public_read on review_badges for select to anon, authenticated using (true);
drop policy if exists admin_write on review_badges;
create policy admin_write on review_badges for all to authenticated using ((select is_admin())) with check ((select is_admin()));

insert into review_badges (code, name_ar, name_en, sort) values
  ('clear',       'يشرح بوضوح',        'Explains clearly',  1),
  ('patient',     'صبور',              'Patient',           2),
  ('prepared',    'محضّر جيداً',        'Well prepared',     3),
  ('on_time',     'ملتزم بالوقت',       'On time',           4),
  ('encouraging', 'مشجّع',              'Encouraging',       5),
  ('fun',         'درسه ممتع',          'Fun lessons',       6),
  ('exam_ready',  'يجهّز للامتحان',     'Exam ready',        7)
on conflict (code) do nothing;

alter table reviews add column if not exists badges text[] not null default '{}';

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. One-tap rating (6.3): stars first, badges and a comment later (each call keeps what it does not send)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function rate_lesson(p_lesson uuid, p_stars int, p_badges text[] default null, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype; r reviews%rowtype; b text[]; existed boolean;
begin
  select * into l from lessons where id = p_lesson;
  if l.id is null or l.student_id is distinct from u then raise exception 'Lesson not found'; end if;
  if not (l.status = 'delivered'
          or (l.status = 'confirmed' and l.starts_at + make_interval(mins => l.duration_min) <= now())) then
    raise exception 'You can rate a lesson after it ends';
  end if;
  if p_stars is null or p_stars not between 1 and 5 then raise exception 'Pick 1 to 5 stars'; end if;
  if p_badges is not null then
    select coalesce(array_agg(distinct x), '{}') into b from unnest(p_badges) x where x is not null and x <> '';
    if cardinality(b) > 3 then raise exception 'Pick at most 3 badges'; end if;
    if exists (select 1 from unnest(b) x where not exists (select 1 from review_badges rb where rb.code = x and rb.active)) then
      raise exception 'Invalid badge';
    end if;
  end if;
  existed := exists (select 1 from reviews where lesson_id = l.id);
  insert into reviews (lesson_id, student_id, tutor_id, stars, comment, badges)
  values (l.id, u, l.tutor_id, p_stars, nullif(btrim(coalesce(p_comment, '')), ''), coalesce(b, '{}'))
  on conflict (lesson_id) do update set
    stars   = excluded.stars,
    badges  = case when p_badges is null then reviews.badges else excluded.badges end,
    comment = case when p_comment is null then reviews.comment else excluded.comment end
  returning * into r;
  if not existed then
    perform push_notification(l.tutor_id, 'New review received', p_stars || '★', jsonb_build_object('review_id', r.id));
  end if;
  return jsonb_build_object('review_id', r.id, 'stars', r.stars, 'badges', to_jsonb(r.badges), 'comment', r.comment);
end $$;
revoke execute on function rate_lesson(uuid, int, text[], text) from public, anon;
grant execute on function rate_lesson(uuid, int, text[], text) to authenticated;

-- What the student already gave for a lesson (to open the sheet again and add a comment later).
create or replace function my_lesson_review(p_lesson uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('stars', r.stars, 'badges', to_jsonb(r.badges), 'comment', r.comment)
  from reviews r where r.lesson_id = p_lesson and r.student_id = auth.uid();
$$;
revoke execute on function my_lesson_review(uuid) from public, anon;
grant execute on function my_lesson_review(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Profile stats and badge counts (9.1, 9.2), kept in their own table so tutors' own edits never touch them
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists tutor_stats (
  tutor_id            uuid primary key references tutor_profiles(user_id) on delete cascade,
  attendance_pct      int,            -- lessons the tutor kept, of the last 180 days
  attendance_n        int not null default 0,
  lessons_per_student numeric(6,1),
  students            int not null default 0,
  response_minutes    int,            -- median time to answer a student's message, last 90 days
  response_n          int not null default 0,
  badges              jsonb not null default '[]',   -- [{code, n}], most given first
  updated_at          timestamptz not null default now()
);
alter table tutor_stats enable row level security;
drop policy if exists public_read on tutor_stats;
create policy public_read on tutor_stats for select to anon, authenticated using (true);
revoke insert, update, delete, truncate on tutor_stats from anon, authenticated;

create or replace function tutor_badge_counts(p_tutor uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', code, 'n', n) order by n desc, sort), '[]')
  from (select x as code, count(*)::int as n, min(rb.sort) as sort
        from reviews r cross join unnest(r.badges) x join review_badges rb on rb.code = x and rb.active
        where r.tutor_id = p_tutor and r.status = 'visible'
        group by x) s;
$$;
revoke execute on function tutor_badge_counts(uuid) from public, anon, authenticated;

create or replace function refresh_tutor_stats(p_tutor uuid) returns void
language plpgsql security definer set search_path = public as $$
declare kept int; counted int; lessons_n int; students_n int; resp numeric; resp_n int;
begin
  if not exists (select 1 from tutor_profiles where user_id = p_tutor) then return; end if;
  -- Attendance: lessons that reached their time in the last 180 days. Kept = delivered, or the student did not come.
  -- Missed = cancelled by the tutor, or reported by the student as "Tutor did not show up".
  with l as (
    select l.status, l.cancelled_by,
           exists (select 1 from reports rp where rp.target_type = 'lesson' and rp.target_id = l.id::text
                     and rp.reason = 'Tutor did not show up') as tutor_absent
    from lessons l
    where l.tutor_id = p_tutor and l.starts_at > now() - interval '180 days'
      and l.starts_at + make_interval(mins => l.duration_min) < now()
  )
  select count(*) filter (where status in ('delivered', 'no_show') and not tutor_absent),
         count(*) filter (where (status in ('delivered', 'no_show') and not tutor_absent)
                                or (status = 'cancelled' and cancelled_by = p_tutor) or tutor_absent)
  into kept, counted from l;

  select count(*), count(distinct student_id) into lessons_n, students_n
  from lessons where tutor_id = p_tutor and status = 'delivered';

  -- Response time: each time a student writes after the tutor (or first), how long until the tutor answers.
  -- Not answered within 2 days counts as 2 days.
  with m as (
    select c.id as conv, msg.sender_id = c.tutor_id as from_tutor, msg.created_at,
           lag(msg.sender_id = c.tutor_id) over (partition by c.id order by msg.created_at, msg.id) as prev_tutor
    from conversations c join messages msg on msg.conversation_id = c.id
    where c.tutor_id = p_tutor and msg.sender_id is not null and msg.deleted_at is null
      and msg.created_at > now() - interval '90 days'
  ), turns as (
    select m.conv, m.created_at,
           (select min(m2.created_at) from m m2 where m2.conv = m.conv and m2.from_tutor and m2.created_at > m.created_at) as answered
    from m where not m.from_tutor and coalesce(m.prev_tutor, true)
  )
  select percentile_cont(0.5) within group (order by least(extract(epoch from coalesce(answered, now()) - created_at) / 60, 2880)),
         count(*)
  into resp, resp_n
  from turns where coalesce(answered, now()) <= now() and (answered is not null or created_at < now() - interval '2 days');

  insert into tutor_stats as s (tutor_id, attendance_pct, attendance_n, lessons_per_student, students,
                                response_minutes, response_n, badges, updated_at)
  values (p_tutor,
          case when counted > 0 then round(100.0 * kept / counted)::int end, counted,
          case when students_n > 0 then round(lessons_n::numeric / students_n, 1) end, students_n,
          case when resp_n > 0 then greatest(round(resp)::int, 1) end, resp_n,
          tutor_badge_counts(p_tutor), now())
  on conflict (tutor_id) do update set
    attendance_pct = excluded.attendance_pct, attendance_n = excluded.attendance_n,
    lessons_per_student = excluded.lessons_per_student, students = excluded.students,
    response_minutes = excluded.response_minutes, response_n = excluded.response_n,
    badges = excluded.badges, updated_at = now();
end $$;
revoke execute on function refresh_tutor_stats(uuid) from public, anon, authenticated;

create or replace function refresh_all_tutor_stats() returns int
language plpgsql security definer set search_path = public as $$
declare t uuid; n int := 0;
begin
  for t in select user_id from tutor_profiles where verification = 'approved' loop
    perform refresh_tutor_stats(t);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function refresh_all_tutor_stats() from public, anon, authenticated;

-- Badge counts change at once with a review; the other stats every hour.
create or replace function reviews_refresh_badges() returns trigger
language plpgsql security definer set search_path = public as $$
declare t uuid := coalesce(new.tutor_id, old.tutor_id);
begin
  insert into tutor_stats (tutor_id, badges) values (t, tutor_badge_counts(t))
  on conflict (tutor_id) do update set badges = excluded.badges, updated_at = now();
  return null;
end $$;
drop trigger if exists reviews_badges on reviews;
create trigger reviews_badges after insert or update of badges, status or delete on reviews
  for each row execute function reviews_refresh_badges();

-- What the profile and the card show: only numbers with enough behind them.
create or replace function tutor_public_stats(p_tutor uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((
    select jsonb_strip_nulls(jsonb_build_object(
      'attendance_pct', case when s.attendance_n >= 5 then s.attendance_pct end,
      'lessons_per_student', case when s.students >= 3 then s.lessons_per_student end,
      'response_minutes', case when s.response_n >= 3 then s.response_minutes end))
    from tutor_stats s where s.tutor_id = p_tutor), '{}');
$$;
grant execute on function tutor_public_stats(uuid) to anon, authenticated;

create or replace function tutor_public_badges(p_tutor uuid, p_min int default 2) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_agg(b) from tutor_stats s, jsonb_array_elements(s.badges) b
                   where s.tutor_id = p_tutor and (b->>'n')::int >= p_min), '[]');
$$;
grant execute on function tutor_public_badges(uuid, int) to anon, authenticated;

-- Stats and badges for the tutors on a screen, in one call (the search list, a profile). Kept out of
-- public_tutors and search_tutors so their columns stay exactly as older builds and older steps expect.
create or replace function tutor_extras(p_ids uuid[]) returns table (id uuid, stats jsonb, badges jsonb)
language sql stable security definer set search_path = public as $$
  select t.user_id, tutor_public_stats(t.user_id), tutor_public_badges(t.user_id)
  from tutor_profiles t join profiles p on p.id = t.user_id
  where t.user_id = any (coalesce(p_ids, '{}')) and t.verification = 'approved' and p.status = 'active'
  limit 100;
$$;
grant execute on function tutor_extras(uuid[]) to anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. After the lesson: one reminder to rate (student, 24 h) and one to write the summary (tutor, 30 min)
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists lesson_followups (
  lesson_id uuid not null references lessons(id) on delete cascade,
  kind      text not null check (kind in ('rate', 'summary')),
  sent_at   timestamptz not null default now(),
  primary key (lesson_id, kind)
);
alter table lesson_followups enable row level security;   -- no policies: only server functions use it
revoke all on lesson_followups from anon, authenticated;

-- Lessons that ended before this step never get a late reminder.
insert into lesson_followups (lesson_id, kind)
select l.id, k from lessons l cross join (values ('rate'), ('summary')) v(k)
where l.starts_at + make_interval(mins => l.duration_min) < now()
on conflict do nothing;

create or replace function send_lesson_followups() returns int
language plpgsql security definer set search_path = public as $$
declare l record; n int := 0;
begin
  -- Student: 24 hours after the end, not rated yet.
  for l in
    select x.*, p.full_name as tutor_name from lessons x join profiles p on p.id = x.tutor_id
    where x.status in ('confirmed', 'delivered')
      and x.starts_at + make_interval(mins => x.duration_min) between now() - interval '72 hours' and now() - interval '24 hours'
      and not exists (select 1 from reviews r where r.lesson_id = x.id)
      and not exists (select 1 from lesson_followups f where f.lesson_id = x.id and f.kind = 'rate')
  loop
    insert into lesson_followups (lesson_id, kind) values (l.id, 'rate') on conflict do nothing;
    perform push_notification(l.student_id, 'How was your lesson?',
      'Rate lesson #' || l.number || ' with ' || coalesce(nullif(btrim(l.tutor_name), ''), 'your tutor') || ' in one tap.',
      jsonb_build_object('type', 'rate_lesson', 'lesson_id', l.id));
    n := n + 1;
  end loop;
  -- Tutor: 30 minutes after the end, no summary yet.
  for l in
    select x.* from lessons x
    where x.status in ('confirmed', 'delivered')
      and x.starts_at + make_interval(mins => x.duration_min) between now() - interval '72 hours' and now() - interval '30 minutes'
      and coalesce(btrim(x.summary), '') = ''
      and not exists (select 1 from lesson_followups f where f.lesson_id = x.id and f.kind = 'summary')
  loop
    insert into lesson_followups (lesson_id, kind) values (l.id, 'summary') on conflict do nothing;
    perform push_notification(l.tutor_id, 'Write the lesson summary',
      'Lesson #' || l.number || ': a short summary helps your student remember what to practise.',
      jsonb_build_object('type', 'lesson_summary', 'lesson_id', l.id));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function send_lesson_followups() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('dars-lesson-followups', '*/10 * * * *', 'select public.send_lesson_followups()');
    perform cron.schedule('dars-tutor-stats', '41 * * * *', 'select public.refresh_all_tutor_stats()');
  end if;
end $$;

-- First fill of the stats table.
select refresh_all_tutor_stats();

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Arabic for the new texts (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (1801, 'You can rate a lesson after it ends', 'يمكنك تقييم الدرس بعد انتهائه'),
  (1802, 'Pick 1 to 5 stars', 'اختر من نجمة إلى 5 نجوم'),
  (1803, 'Pick at most 3 badges', 'اختر 3 صفات على الأكثر'),
  (1804, 'Invalid badge', 'صفة غير صحيحة'),
  (1805, 'How was your lesson\?', 'كيف كان درسك؟'),
  (1806, 'Rate lesson #(\d+) with (.+) in one tap\.', 'قيّم الدرس رقم \1 مع \2 بلمسة واحدة.'),
  (1807, 'Write the lesson summary', 'اكتب ملخص الدرس'),
  (1808, 'Lesson #(\d+): a short summary helps your student remember what to practise\.', 'الدرس رقم \1: ملخص قصير يساعد طالبك على تذكّر ما يتدرّب عليه.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
