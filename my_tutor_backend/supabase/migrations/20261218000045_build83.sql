-- Build 83 full app test fixes (18 Dec 2026). Safe to run twice; deletes no data.
--  1. "Student no-show" is refused when the student was in the lesson room (lesson_attendance).
--  2. A tutor who cancels: full refund (as before), the student is told the amount and the reason, and it is
--     counted in the tutor's record (lessons.tutor_cancelled, tutor_stats.tutor_cancels).
--  3. Packages keep the subject the student picked (packages.subject_id); lessons from the package use it.
--  4. Search: the price filter and the price sort use the price of the chosen study level.
--  5. A declined booking request tells the student the tutor's reason.
--  6. Chat files keep their own (cleaned) file name, so a PDF shows its name instead of a bare 📎.
--  7. A trial lesson never costs more a minute than a normal lesson at the same level.
--  8. A missed call while "Do not disturb" is on is marked dnd (the phone shows it quietly).

-- ── 1. No-show only when the student never joined ─────────────────────────────────────────────────────────────
create or replace function report_student_no_show(p_lesson uuid)
returns void language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype;
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  if l.status <> 'confirmed' or now() < l.starts_at + interval '15 minutes' then
    raise exception 'You can report a no-show 15 minutes after the start time';
  end if;
  -- Build 83 (9.2): the student was in the lesson room, so they did come.
  if exists (select 1 from lesson_attendance a where a.lesson_id = l.id and a.user_id = l.student_id and a.event = 'join') then
    raise exception 'The student joined this lesson, so it cannot be marked as a no-show';
  end if;
  update lessons set status = 'no_show', no_show_at = now() where id = l.id;
  perform credit_tutor_internal(l.id);         -- held like every earning; the student can dispute for 48 hours
  perform push_notification(l.student_id, 'Missed lesson',
    'Lesson #' || l.number || ' was marked as no-show. If you attended, report it within 48 hours.',
    jsonb_build_object('lesson_id', l.id));
end $$;

-- ── 2. Tutor cancels: counted in the record, the student is told the refund and the reason ────────────────────
alter table lessons add column if not exists tutor_cancelled boolean not null default false;
alter table tutor_stats add column if not exists tutor_cancels int not null default 0;   -- last 180 days

create or replace function cancel_lesson(p_lesson uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u uuid := me(); l lessons%rowtype; hrs int; refunded numeric := 0; late boolean := false; fresh boolean;
  free_min int := coalesce(setting_num('free_cancel_minutes')::int, 10);
  why text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or u not in (l.student_id, l.tutor_id) then raise exception 'Lesson not found'; end if;
  if l.status not in ('pending_payment', 'confirmed') then raise exception 'This lesson can no longer be cancelled'; end if;

  select cancel_hours into hrs from tutor_profiles where user_id = l.tutor_id;
  fresh := free_min > 0 and now() <= l.created_at + make_interval(mins => free_min)
           and l.starts_at > l.created_at + make_interval(mins => free_min);
  late := (u = l.student_id and l.status = 'confirmed' and not l.awaiting_tutor
           and now() > l.starts_at - make_interval(hours => hrs) and not fresh);

  if late then
    perform credit_tutor_internal(l.id);
  else
    refunded := refund_lesson_internal(l.id, 'Cancelled lesson #' || l.number);
  end if;
  update payments set status = 'failed' where lesson_id = l.id and status in ('pending', 'under_review');
  update lessons set status = 'cancelled', cancelled_by = u, cancel_reason = p_reason, awaiting_tutor = false,
         tutor_cancelled = (u = l.tutor_id and l.status = 'confirmed' and not l.awaiting_tutor)
  where id = l.id;

  if u = l.tutor_id then
    -- Build 83 (4.4): the student hears the full refund and the tutor's reason.
    perform push_notification(l.student_id, 'The tutor cancelled a lesson',
      'The tutor cancelled lesson #' || l.number || '.'
        || case when refunded > 0 then ' ' || round(refunded, 2) || ' is back in your Dars balance.' else '' end
        || case when why is not null then ' Reason: ' || why else '' end,
      jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'wallet', refunded > 0, 'reason', why,
        'title_ar', 'ألغى المعلّم درساً',
        'body_ar', 'ألغى المعلّم الدرس رقم ' || l.number || '.'
          || case when refunded > 0 then ' عاد المبلغ كاملاً (' || round(refunded, 2) || ') إلى رصيدك في درس.' else '' end
          || case when why is not null then ' السبب: ' || why else '' end));
    if l.status = 'confirmed' and not l.awaiting_tutor then perform refresh_tutor_stats(l.tutor_id); end if;
  else
    perform push_notification(l.tutor_id,
      'Lesson cancelled', 'Lesson #' || l.number || ' was cancelled.', jsonb_build_object('lesson_id', l.id));
    perform push_notification(u, 'You cancelled a lesson',
      'Lesson #' || l.number || ' is cancelled.'
        || case when refunded > 0 then ' ' || round(refunded, 2) || ' is back in your Dars balance.'
                when late then ' It was cancelled late, so it is not refunded.' else '' end,
      jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'late', late, 'wallet', refunded > 0,
        'title_ar', 'ألغيت درساً',
        'body_ar', 'أُلغي الدرس رقم ' || l.number || '.'
          || case when refunded > 0 then ' عاد المبلغ إلى رصيدك في درس.'
                  when late then ' أُلغي متأخراً، فلا يُعاد المبلغ.' else '' end));
  end if;
  return jsonb_build_object('refunded', refunded, 'late_cancellation', late, 'free_after_booking', fresh and not late);
end $$;

-- Same as batch 5, plus tutor_cancels: confirmed lessons the tutor cancelled, last 180 days.
create or replace function refresh_tutor_stats(p_tutor uuid) returns void
language plpgsql security definer set search_path = public as $$
declare kept int; counted int; lessons_n int; students_n int; resp numeric; resp_n int; cancels int;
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

  select count(*) into cancels from lessons
  where tutor_id = p_tutor and tutor_cancelled and starts_at > now() - interval '180 days';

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
                                response_minutes, response_n, badges, tutor_cancels, updated_at)
  values (p_tutor,
          case when counted > 0 then round(100.0 * kept / counted)::int end, counted,
          case when students_n > 0 then round(lessons_n::numeric / students_n, 1) end, students_n,
          case when resp_n > 0 then greatest(round(resp)::int, 1) end, resp_n,
          tutor_badge_counts(p_tutor), cancels, now())
  on conflict (tutor_id) do update set
    attendance_pct = excluded.attendance_pct, attendance_n = excluded.attendance_n,
    lessons_per_student = excluded.lessons_per_student, students = excluded.students,
    response_minutes = excluded.response_minutes, response_n = excluded.response_n,
    badges = excluded.badges, tutor_cancels = excluded.tutor_cancels, updated_at = now();
end $$;
revoke execute on function refresh_tutor_stats(uuid) from public, anon, authenticated;

-- ── 3. Packages keep their subject ───────────────────────────────────────────────────────────────────────────
alter table packages add column if not exists subject_id text references subjects(id);

drop function if exists buy_package(uuid, int, text, boolean, payment_method);
create or replace function buy_package(
  p_tutor uuid, p_hours int, p_level text default null,
  p_use_wallet boolean default true, p_method payment_method default 'card', p_subject text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u uuid := me(); lvl text; disc int; price numeric; use_wallet numeric := 0; due numeric; pk uuid; pay uuid;
  mx int := coalesce(setting_num('max_unpaid_bookings')::int, 2);
  subj text := nullif(btrim(coalesce(p_subject, '')), '');
begin
  if u = p_tutor then raise exception 'You cannot book yourself'; end if;
  perform pg_advisory_xact_lock(1, hashtext(u::text));            -- my wallet
  perform assert_bookable_tutor(p_tutor);
  if p_hours < 4 then raise exception 'Packages start at 4 hours'; end if;
  -- Build 83 (3.6): the subject must be one the tutor teaches (older builds send none).
  if subj is not null and not exists (select 1 from tutor_subjects where tutor_id = p_tutor and subject_id = subj) then
    raise exception 'This tutor does not teach this subject';
  end if;
  lvl   := coalesce(p_level, (select level_id from profiles where id = u), 'high');
  disc  := package_discount(p_tutor, p_hours);
  price := round(tutor_price(p_tutor, lvl) * p_hours * (100 - disc) / 100.0, 2);
  if p_use_wallet then use_wallet := least(greatest(wallet_balance(u), 0), price); end if;
  due := price - use_wallet;
  if due > 0 and unpaid_bookings_of(u) >= mx then
    raise exception 'You already have % bookings waiting for payment. Pay for them or cancel one before booking again.', mx;
  end if;

  insert into packages (student_id, tutor_id, level_id, subject_id, total_hours, discount_pct, price, status)
  values (u, p_tutor, lvl, subj, p_hours, disc, price, case when due = 0 then 'active'::package_status else 'pending_payment' end)
  returning id into pk;

  if use_wallet > 0 then
    insert into wallet_transactions (user_id, amount, kind, package_id, note) values (u, -use_wallet, 'booking', pk, 'Package ' || pk);
  end if;
  if due > 0 then
    insert into payments (user_id, package_id, amount, method) values (u, pk, due, p_method) returning id into pay;
  else
    perform push_notification(p_tutor, 'New package purchased', p_hours || ' hours package', jsonb_build_object('package_id', pk));
  end if;
  return jsonb_build_object('package_id', pk, 'discount_pct', disc, 'price', price, 'wallet_used', use_wallet, 'amount_due', due, 'payment_id', pay);
end $$;
revoke execute on function buy_package(uuid, int, text, boolean, payment_method, text) from public, anon;
grant execute on function buy_package(uuid, int, text, boolean, payment_method, text) to authenticated;

create or replace function book_from_package(
  p_package uuid, p_starts_at timestamptz, p_duration int,
  p_subject text default null, p_mode lesson_mode default 'online', p_notes text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare u uuid := me(); pk packages%rowtype; l uuid; share numeric;
begin
  select * into pk from packages where id = p_package for update;
  if pk.id is null or pk.student_id <> u then raise exception 'Package not found'; end if;
  if pk.status <> 'active' then raise exception 'This package is not active'; end if;
  if pk.total_hours * 60 - pk.used_minutes < p_duration then raise exception 'Not enough hours left in this package'; end if;
  perform assert_slot_free(pk.tutor_id, p_starts_at, p_duration);

  share := round(pk.price / (pk.total_hours * 60.0) * p_duration, 2);
  insert into lessons (student_id, tutor_id, package_id, subject_id, level_id, starts_at, duration_min, mode, status, price, commission, notes)
  values (u, pk.tutor_id, pk.id, coalesce(pk.subject_id, nullif(p_subject, '')), pk.level_id, p_starts_at, p_duration, p_mode, 'confirmed', share,
          round(share * commission_for(pk.tutor_id), 2), p_notes)
  returning id into l;

  update packages set used_minutes = used_minutes + p_duration,
         status = case when used_minutes + p_duration >= total_hours * 60 then 'used_up'::package_status else status end
  where id = pk.id;
  perform ensure_conversation(u, pk.tutor_id);
  perform push_notification(pk.tutor_id, 'New lesson booked', 'A package lesson was booked.', jsonb_build_object('lesson_id', l));
  return l;
end $$;

-- ── 4. Search: price filter and sort by the chosen level's price ─────────────────────────────────────────────
-- The filter and the sort use the level chosen in the filter, else the searcher's own level, else secondary
-- ("high"). The price shown (level_price) stays the price the searcher would be charged (their own level first),
-- as Batch 3-fix2 decided.
create or replace function search_tutors(
  p_query      text    default null,
  p_subject    text    default null,
  p_gender     text    default null,
  p_price_min  numeric default null,
  p_price_max  numeric default null,
  p_sort       text    default 'best',
  p_limit      int     default 30,
  p_offset     int     default 0,
  p_available  boolean default false,
  p_instant    boolean default false,
  p_packages   boolean default false,
  p_in_person  boolean default false,
  p_interests  text[]  default null,
  p_level      text    default null,
  p_curriculum text    default null
) returns table (
  id uuid, full_name text, avatar_url text, gender text, country text, headline text,
  years_experience int, languages jsonb, teaches_online boolean, teaches_in_person boolean,
  hourly_price numeric, currency text, max_package_discount int, instant_booking boolean,
  cancel_hours int, available_now boolean, rating_avg numeric, rating_count int, hours_taught numeric,
  video_url text, is_new boolean, subject_ids text[], students bigint,
  total_count bigint,
  level_price numeric
)
language sql stable security definer set search_path = public as $$
  with q as (
    select nullif(replace(replace(replace(dars_norm(trim(p_query)), '\', '\\'), '%', '\%'), '_', '\_'), '') as q,
           coalesce((select id from study_levels where id = p_level),
                    (select level_id from profiles where id = auth.uid()), 'high') as lv,
           coalesce((select level_id from profiles where id = auth.uid()),
                    (select id from study_levels where id = p_level), 'high') as shown
  ), m as (
    select t.user_id, p.full_name, p.avatar_url, p.gender, p.country, t.headline, t.years_experience, t.languages,
           t.teaches_online, t.teaches_in_person, t.hourly_price, t.currency, t.max_package_discount, t.instant_booking,
           t.cancel_hours, t.available_now and (t.dnd_until is null or t.dnd_until < now()) as available_now,
           t.rating_avg, t.rating_count, round(t.minutes_taught::numeric / 60.0) as hours_taught, t.video_url,
           t.verified_at > now() - interval '30 days' as is_new,
           tutor_price(t.user_id, q.lv) as lp
    from tutor_profiles t
    join profiles p on p.id = t.user_id
    cross join q
    where t.verification = 'approved' and p.status = 'active'
      and (p_subject is null or p_subject = ''
           or exists (select 1 from tutor_subjects s where s.tutor_id = t.user_id and s.subject_id = p_subject))
      and (p_gender is null or p_gender in ('', 'all') or p.gender = p_gender)
      and (p_price_min is null or tutor_price(t.user_id, q.lv) >= p_price_min)
      and (p_price_max is null or tutor_price(t.user_id, q.lv) <= p_price_max)
      and (not coalesce(p_available, false) or (t.available_now and (t.dnd_until is null or t.dnd_until < now())))
      and (not coalesce(p_instant, false) or t.instant_booking)
      and (not coalesce(p_packages, false) or coalesce(t.max_package_discount, 0) > 0)
      and (not coalesce(p_in_person, false) or t.teaches_in_person)
      and (p_level is null or p_level in ('', 'all')
           or not exists (select 1 from tutor_level_prices lp where lp.tutor_id = t.user_id)
           or exists (select 1 from tutor_level_prices lp where lp.tutor_id = t.user_id and lp.level_id = p_level))
      and (p_curriculum is null or p_curriculum in ('', 'all')
           or not exists (select 1 from tutor_curricula tc where tc.tutor_id = t.user_id)
           or exists (select 1 from tutor_curricula tc where tc.tutor_id = t.user_id and tc.curriculum_id = p_curriculum))
      and (q.q is null or dars_norm(concat_ws(' ', p.full_name, t.headline,
            (select string_agg(s.name_ar || ' ' || s.name_en, ' ') from tutor_subjects ts join subjects s on s.id = ts.subject_id
              where ts.tutor_id = t.user_id))) like '%' || q.q || '%')
  ), r as (
    select m.*, count(*) over () as total_count,
           row_number() over (order by
             case when p_sort = 'price' then m.lp end asc nulls last,
             case when p_sort = 'rating' then m.rating_avg end desc nulls last,
             case when p_sort = 'rating' then m.rating_count end desc nulls last,
             case when coalesce(p_sort, 'best') not in ('price', 'rating') then
               coalesce(m.rating_avg, 0) * 6 + case when m.available_now then 4 else 0 end
               + 8 * (select count(*) from tutor_subjects s where s.tutor_id = m.user_id and s.subject_id = any (coalesce(p_interests, '{}')))
             end desc nulls last,
             m.rating_count desc nulls last,
             m.user_id) as n
    from m
  )
  select r.user_id, r.full_name, r.avatar_url, r.gender, r.country, r.headline, r.years_experience, r.languages,
         r.teaches_online, r.teaches_in_person, r.hourly_price, r.currency, r.max_package_discount, r.instant_booking,
         r.cancel_hours, r.available_now, r.rating_avg, r.rating_count, r.hours_taught, r.video_url, r.is_new,
         coalesce((select array_agg(s.subject_id order by s.subject_id) from tutor_subjects s where s.tutor_id = r.user_id), '{}'),
         (select count(distinct l.student_id) from lessons l where l.tutor_id = r.user_id and l.status = 'delivered'),
         r.total_count,
         tutor_price(r.user_id, q.shown)
  from r cross join q
  where r.n > greatest(coalesce(p_offset, 0), 0)
    and r.n <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 30), 1), 50)
  order by r.n
$$;
grant execute on function search_tutors(text, text, text, numeric, numeric, text, int, int, boolean, boolean, boolean, boolean, text[], text, text) to anon, authenticated;

-- ── 5. A declined request carries the tutor's reason to the student ──────────────────────────────────────────
create or replace function answer_booking_request(p_lesson uuid, p_accept boolean, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype; refunded numeric := 0; why text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  if l.status <> 'confirmed' or not l.awaiting_tutor then raise exception 'This booking is not waiting for your answer'; end if;
  if p_accept then
    if l.starts_at <= now() then raise exception 'This lesson time has passed'; end if;
    update lessons set awaiting_tutor = false, approval_deadline = null where id = l.id;
    perform ensure_conversation(l.student_id, l.tutor_id);
    perform push_notification(l.student_id, 'Booking accepted',
      'The tutor accepted lesson #' || l.number || '. It is booked.',
      jsonb_build_object('lesson_id', l.id, 'title_ar', 'قبل المعلّم الحجز', 'body_ar', 'قبل المعلّم الدرس رقم ' || l.number || '. الدرس محجوز.'));
    return jsonb_build_object('accepted', true);
  end if;
  refunded := refund_lesson_internal(l.id, 'Booking request #' || l.number || ' declined');
  update payments set status = 'failed' where lesson_id = l.id and status in ('pending', 'under_review');
  update lessons set status = 'cancelled', cancelled_by = u, cancel_reason = coalesce(why, 'Declined by the tutor'),
         awaiting_tutor = false where id = l.id;
  perform push_notification(l.student_id, 'Booking declined',
    'The tutor declined lesson #' || l.number || '.'
      || case when why is not null then ' Reason: ' || why else '' end
      || case when refunded > 0 then ' The full amount is back in your Dars balance.' else '' end,
    jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'reason', why, 'title_ar', 'رفض المعلّم الحجز',
      'body_ar', 'رفض المعلّم الدرس رقم ' || l.number || '.'
        || case when why is not null then ' السبب: ' || why else '' end
        || case when refunded > 0 then ' عاد المبلغ كاملاً إلى رصيدك في درس.' else '' end));
  return jsonb_build_object('accepted', false, 'refunded', refunded);
end $$;
revoke execute on function answer_booking_request(uuid, boolean, text) from public, anon;
grant execute on function answer_booking_request(uuid, boolean, text) to authenticated;

-- ── 6. Chat files keep their name ────────────────────────────────────────────────────────────────────────────
-- Same as Round E, except a file (not a video) keeps the name the app sends as its text when that name is short,
-- ends with the file's own extension and holds no contact details. No name: 📎 as before.
create or replace function filter_message() returns trigger
language plpgsql security definer set search_path = public as $$
declare split jsonb; nm text; ext text;
begin
  new.created_at := now();
  new.read_at := null;
  new.blocked := false;
  if new.sender_id is not null then
    if new.kind = 'call' then
      if coalesce(new.body, '') !~ '^(video|voice|meet):[a-hjkmnp-z]{5}(-[a-hjkmnp-z]{5}){3}$' then
        raise exception 'Invalid call message';
      end if;
      new.file_url := null;
    elsif new.kind in ('voice', 'image', 'file') then
      if coalesce(new.file_url, '') !~ ('^(chat-files|voice-notes)/' || new.sender_id::text || '/'
                                         || new.conversation_id::text || '/[0-9]{10,16}\.[a-z0-9]{2,5}$') then
        raise exception 'Files must be sent from the Dars app';
      end if;
      nm := btrim(regexp_replace(coalesce(new.body, ''), '[[:cntrl:]/\\]', '_', 'g'));
      ext := substring(new.file_url from '\.([a-z0-9]{2,5})$');
      new.body := case
        when new.kind = 'voice' then '🎤'
        when new.kind = 'image' then '📷'
        when new.file_url ~* '\.(mp4|mov|m4v|webm|3gp|mkv)$' then '🎬'
        when length(nm) between 1 and 120 and lower(nm) like '%.' || ext
             and not contact_hidden(nm) and jsonb_array_length(coalesce(contact_hits(nm), '[]'::jsonb)) = 0 then nm
        else '📎' end;
    else
      new.file_url := null;
      if contact_hidden(new.body) then
        new.blocked := true;
      else
        split := contact_split_hits(new.conversation_id, new.sender_id, new.id, new.body);
        if exists (select 1 from jsonb_array_elements(split) e where (e->>'sure')::boolean) then
          new.blocked := true;
          -- the earlier pieces of the number are hidden too
          update messages set blocked = true
          where id in (select id from messages
                       where conversation_id = new.conversation_id and sender_id = new.sender_id and kind = 'text'
                         and created_at > now() - interval '2 minutes'
                       order by created_at desc, id desc limit 5)
            and contact_digits(body) ~ '\d';
        end if;
      end if;
    end if;
  end if;
  update conversations set last_message_at = now() where id = new.conversation_id;
  return new;
end $$;

-- ── 7. Trial lessons: never dearer a minute than a normal lesson at that level ───────────────────────────────
create or replace function tutor_price(p_tutor uuid, p_level text) returns numeric
language sql stable security definer set search_path = public as $$
  with n as (
    select t.trial_price, round(coalesce(
             (select price from tutor_level_prices where tutor_id = p_tutor and level_id = p_level),
             t.hourly_price * coalesce((select price_factor from study_levels where id = p_level), 1)), 2) as normal
    from tutor_profiles t where t.user_id = p_tutor
  )
  select case when current_setting('dars.trial', true) = '1' then least(trial_price * 3, normal) else normal end from n;
$$;

-- ── 8. A missed call during "Do not disturb" is marked, so the phone shows it quietly ────────────────────────
create or replace function call_not_answered(p_room text) returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  m      record;
  v_to   uuid;
  v_name text;
begin
  if v_uid is null or not is_active_user() then return false; end if;
  if coalesce(p_room, '') !~ '^[a-hjkmnp-z]{5}(-[a-hjkmnp-z]{5}){3}$' then return false; end if;
  select x.body, x.conversation_id, c.student_id, c.tutor_id into m
  from messages x join conversations c on c.id = x.conversation_id
  where x.kind = 'call' and split_part(x.body, ':', 2) = p_room and x.sender_id = v_uid
    and split_part(x.body, ':', 1) in ('voice', 'video') and x.created_at > now() - interval '10 minutes'
  order by x.created_at desc
  limit 1;
  if not found then return false; end if;
  v_to := case when m.student_id = v_uid then m.tutor_id else m.student_id end;
  perform pg_advisory_xact_lock(hashtext('missed_call:' || p_room));
  if exists (select 1 from notifications n
             where n.user_id = v_to and n.created_at > now() - interval '1 day'
               and n.data ->> 'type' = 'missed_call' and n.data ->> 'room' = p_room) then
    return false;
  end if;
  select full_name into v_name from profiles where id = v_uid;
  perform push_notification(v_to, 'Missed call', coalesce(nullif(trim(v_name), ''), 'Dars'),
    jsonb_build_object('type', 'missed_call', 'room', p_room, 'conversation_id', m.conversation_id,
                       'video', split_part(m.body, ':', 1) = 'video', 'from', v_uid)
      -- Build 83: the person had "Do not disturb" on, so their phone shows it quietly.
      || case when exists (select 1 from tutor_profiles where user_id = v_to and dnd_until > now())
              then jsonb_build_object('dnd', true) else '{}'::jsonb end);
  return true;
end $$;
revoke execute on function call_not_answered(text) from public, anon;
grant execute on function call_not_answered(text) to authenticated;

-- ── Arabic for the new texts ─────────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2001, 'The student joined this lesson, so it cannot be marked as a no-show', 'دخل الطالب هذا الدرس، فلا يمكن تسجيله غائباً'),
  (2002, 'The tutor cancelled a lesson', 'ألغى المعلّم درساً'),
  (2003, 'This tutor does not teach this subject', 'هذا المعلّم لا يدرّس هذه المادة')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
