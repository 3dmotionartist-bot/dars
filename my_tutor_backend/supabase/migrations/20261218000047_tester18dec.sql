-- Tester findings 18 Dec (builds 84/85).
-- Safe to run once (and harmless if run again). Deletes no data.
--
-- 1. Contact details: the chat's filter now runs on the server for every text one person can show another
--    (profile texts, games, materials, library titles, review cards, homework and the task before the lesson,
--    lesson notes, board text, lesson plans, file names, quiz answers, lesson summary, booking notes, cancel and
--    decline reasons, rating comments and replies, names). A phone / e-mail / handle / contact link is replaced
--    by ••• (the same rule as live-help questions and reviews) and the admins get a security alert. Unsure
--    cases ("call me", a 9-digit number) are only flagged, as in the chat. Triggers, so older apps cannot skip it.
--    The admin's tutor list counts the open contact alerts of each tutor.
-- 4. Cancel notices show the refund in the app's currency (12,000 SYP / 12,000 ل.س), not "(12.00)".
--
-- Realtime (finding 2) has its own file, run after the new build is out: realtime_close_public_after_release.sql.

-- ── 1. Contact filter on every shared text ──────────────────────────────────────────────────────────────────

create index if not exists message_flags_source on message_flags (source, source_id) where source is not null;

-- Checks one text: hits not flagged before for the same thing are flagged (admins are told), and the text comes
-- back with its contact details replaced by •••. With no sender (a script), the text is only masked.
create or replace function contact_guard(p_text text, p_sender uuid, p_source text, p_source_id text, p_where text)
returns text language plpgsql volatile security definer set search_path = public as $$
declare h jsonb; fresh jsonb := '[]'; e jsonb;
begin
  if p_text is null or btrim(p_text) = '' then return p_text; end if;
  h := contact_hits(p_text);
  if jsonb_array_length(h) = 0 then return p_text; end if;
  if p_sender is not null and exists (select 1 from profiles where id = p_sender) then
    for e in select * from jsonb_array_elements(h) loop
      if not exists (select 1 from message_flags f
                      where f.source = p_source and f.source_id = p_source_id and f.kind = e->>'kind'
                        and f.matched = left(coalesce(e->>'matched', ''), 200)) then
        fresh := fresh || jsonb_build_array(e);
      end if;
    end loop;
    if jsonb_array_length(fresh) > 0 then
      perform flag_contact_hits(fresh, p_sender, p_text, null, null, null, p_source, p_source_id, p_where);
    end if;
  end if;
  return mask_contacts(p_text);
end $$;
revoke execute on function contact_guard(text, uuid, text, text, text) from public, anon, authenticated;

-- The strings of a JSON value that are checked, read together (one per line, so two numbers in two places
-- never make a phone). p_keys null = every string; otherwise the strings under those keys.
create or replace function contact_json_text(p_doc jsonb, p_keys text[]) returns text
language plpgsql immutable set search_path = public as $$
declare k text; out text := ''; part text;
begin
  if p_doc is null then return ''; end if;
  if p_keys is null then
    select string_agg(x #>> '{}', E' ¦\n') into out from jsonb_path_query(p_doc, 'strict $.** ? (@.type() == "string")') x;
    return coalesce(out, '');
  end if;
  foreach k in array p_keys loop
    select string_agg(x #>> '{}', E' ¦\n') into part
      from jsonb_path_query(p_doc, ('lax $.**."' || replace(k, '"', '') || '".** ? (@.type() == "string")')::jsonpath) x;
    out := out || coalesce(part, '') || E' ¦\n';
  end loop;
  return out;
end $$;

-- Walks a JSON value and guards each string that is checked. An object's "by" (who wrote it, on the lesson
-- board) is the sender when it is one of p_people.
create or replace function contact_guard_walk(p jsonb, p_keys text[], p_sender uuid, p_source text, p_source_id text,
                                              p_where text, p_people uuid[])
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare r record; o jsonb := p; who uuid := p_sender; s text; v jsonb; under boolean;
begin
  if jsonb_typeof(p) = 'object' then
    if p_people is not null and jsonb_typeof(p -> 'by') = 'string'
       and (p ->> 'by') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and (p ->> 'by')::uuid = any (p_people) then
      who := (p ->> 'by')::uuid;
    end if;
    for r in select key, value from jsonb_each(p) loop
      under := p_keys is null or r.key = any (p_keys);
      if jsonb_typeof(r.value) = 'string' then
        if under then
          s := contact_guard(r.value #>> '{}', who, p_source, p_source_id, p_where);
          if s is distinct from r.value #>> '{}' then o := jsonb_set(o, array[r.key], to_jsonb(s)); end if;
        end if;
      elsif jsonb_typeof(r.value) in ('object', 'array') and strpos(r.value::text, '"') > 0 then
        v := contact_guard_walk(r.value, case when under then null else p_keys end, who, p_source, p_source_id, p_where, p_people);
        if v is distinct from r.value then o := jsonb_set(o, array[r.key], v); end if;
      end if;
    end loop;
  elsif jsonb_typeof(p) = 'array' then
    for r in select value, (n - 1)::int as i from jsonb_array_elements(p) with ordinality as x(value, n) loop
      if jsonb_typeof(r.value) = 'string' then
        if p_keys is null then
          s := contact_guard(r.value #>> '{}', who, p_source, p_source_id, p_where);
          if s is distinct from r.value #>> '{}' then o := jsonb_set(o, array[r.i::text], to_jsonb(s)); end if;
        end if;
      elsif jsonb_typeof(r.value) in ('object', 'array') and strpos(r.value::text, '"') > 0 then
        v := contact_guard_walk(r.value, p_keys, who, p_source, p_source_id, p_where, p_people);
        if v is distinct from r.value then o := jsonb_set(o, array[r.i::text], v); end if;
      end if;
    end loop;
  end if;
  return o;
end $$;
revoke execute on function contact_guard_walk(jsonb, text[], uuid, text, text, text, uuid[]) from public, anon, authenticated;

-- A JSON value: quick look at all its checked strings first (most saves have nothing to find); a hit the
-- old value already had (an unsure number already flagged) does not walk the whole value again.
create or replace function contact_guard_json(p_doc jsonb, p_old jsonb, p_keys text[], p_sender uuid, p_source text,
                                              p_source_id text, p_where text, p_people uuid[] default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare h jsonb; old_h jsonb;
begin
  if p_doc is null or jsonb_typeof(p_doc) not in ('object', 'array') then return p_doc; end if;
  h := contact_hits(contact_json_text(p_doc, p_keys));
  if jsonb_array_length(h) = 0 then return p_doc; end if;
  if p_old is not null then
    old_h := contact_hits(contact_json_text(p_old, p_keys));
    if not exists (select 1 from jsonb_array_elements(h) e
                    where not exists (select 1 from jsonb_array_elements(old_h) o
                                       where o->>'kind' = e->>'kind' and o->>'matched' = e->>'matched')) then
      return p_doc;
    end if;
  end if;
  return contact_guard_walk(p_doc, p_keys, p_sender, p_source, p_source_id, p_where, p_people);
end $$;
revoke execute on function contact_guard_json(jsonb, jsonb, text[], uuid, text, text, text, uuid[]) from public, anon, authenticated;

-- One trigger for every table. Arguments: source, where (for the admin alert), the column that names the
-- thing, then one entry per column: 'column@sender_column' for text, 'column:json@sender' for every string of
-- a JSON column, 'column:json=key1+key2@sender' for the strings under those keys only.
-- A column that did not change is not checked again.
create or replace function guard_contact_text() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  n jsonb := to_jsonb(new);
  o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end;
  spec text; col text; kind text; sender_col text; who uuid; keys text[]; v jsonb; people uuid[];
  sid text := n ->> tg_argv[2];
  changed boolean := false;
begin
  for i in 3 .. tg_nargs - 1 loop
    spec := tg_argv[i];
    sender_col := split_part(spec, '@', 2);
    col := split_part(split_part(spec, '@', 1), ':', 1);
    kind := split_part(split_part(spec, '@', 1), ':', 2);
    if not (n ? col) or jsonb_typeof(n -> col) = 'null' then continue; end if;
    if o is not null and (n -> col) is not distinct from (o -> col) then continue; end if;
    who := coalesce(case when sender_col <> '' and (n ->> sender_col) ~* '^[0-9a-f-]{36}$' then (n ->> sender_col)::uuid end,
                    auth.uid());
    if kind = '' then
      if jsonb_typeof(n -> col) <> 'string' then continue; end if;
      v := to_jsonb(contact_guard(n ->> col, who, tg_argv[0], sid, tg_argv[1]));
    else
      keys := case when kind like 'json=%' then string_to_array(substring(kind from 6), '+') end;
      people := null;
      if n ? 'lesson_id' and (n ->> 'lesson_id') ~* '^[0-9a-f-]{36}$' then
        select array[l.student_id, l.tutor_id] into people from lessons l where l.id = (n ->> 'lesson_id')::uuid;
      end if;
      v := contact_guard_json(n -> col, o -> col, keys, who, tg_argv[0], sid, tg_argv[1], people);
    end if;
    if v is distinct from n -> col then
      n := jsonb_set(n, array[col], v);
      changed := true;
    end if;
  end loop;
  if changed then new := jsonb_populate_record(new, n); end if;
  return new;
end $$;

-- Tutor profile: contact details are masked and flagged (the admin sees a warning in the review), no longer
-- refused, so the text reaches the review. Same trigger name, so it still runs before the "held for review" one.
drop trigger if exists tutor_profiles_contact on tutor_profiles;
create trigger tutor_profiles_contact before insert or update of headline, about, first_lesson_text, video_url on tutor_profiles
  for each row execute function guard_contact_text('tutor_profile', 'in a tutor profile', 'user_id',
    'headline@user_id', 'about@user_id', 'first_lesson_text@user_id', 'video_url@user_id');

-- Changes waiting for review (also written straight through hold_tutor_change by older apps).
drop trigger if exists tutor_pending_contact on tutor_pending_changes;
create trigger tutor_pending_contact before insert or update of changes on tutor_pending_changes
  for each row execute function guard_contact_text('tutor_profile', 'in a tutor profile', 'tutor_id',
    'changes:json=headline+about+first_lesson_text+full_name+video_url@tutor_id');

drop trigger if exists profiles_contact on profiles;
create trigger profiles_contact before insert or update of full_name on profiles
  for each row execute function guard_contact_text('profile', 'in a name', 'id', 'full_name@id');

drop trigger if exists child_profiles_contact on child_profiles;
create trigger child_profiles_contact before insert or update of full_name on child_profiles
  for each row execute function guard_contact_text('profile', 'in a child''s name', 'parent_id', 'full_name@parent_id');

-- Games, materials, plans and library items (title, file name, questions, choices, "why", notes, steps).
drop trigger if exists teach_items_contact on teach_items;
create trigger teach_items_contact before insert or update of title, file_name, body on teach_items
  for each row execute function guard_contact_text('teach_item', 'in teaching material', 'id',
    'title@owner_id', 'file_name@owner_id', 'body:json@owner_id');

drop trigger if exists review_cards_contact on review_cards;
create trigger review_cards_contact before insert or update of front, back on review_cards
  for each row execute function guard_contact_text('review_card', 'in a review card', 'id', 'front@created_by', 'back@created_by');

-- Homework and the task before the lesson: the tutor's title / details / feedback, the student's answer.
drop trigger if exists homework_contact on homework;
create trigger homework_contact before insert or update of title, details, feedback, answer_text on homework
  for each row execute function guard_contact_text('homework', 'in homework', 'id',
    'title@tutor_id', 'details@tutor_id', 'feedback@tutor_id', 'answer_text@student_id');

drop trigger if exists lesson_notes_contact on lesson_notes;
create trigger lesson_notes_contact before insert or update of body on lesson_notes
  for each row execute function guard_contact_text('lesson_notes', 'in the lesson notes', 'lesson_id', 'body@updated_by');

drop trigger if exists lesson_boards_contact on lesson_boards;
create trigger lesson_boards_contact before insert or update of doc on lesson_boards
  for each row execute function guard_contact_text('lesson_board', 'on the lesson board', 'lesson_id', 'doc:json=t@updated_by');

drop trigger if exists lesson_plans_contact on lesson_plans;
create trigger lesson_plans_contact before insert or update of steps on lesson_plans
  for each row execute function guard_contact_text('lesson_plan', 'in a lesson plan', 'lesson_id', 'steps:json@tutor_id');

drop trigger if exists lesson_files_contact on lesson_files;
create trigger lesson_files_contact before insert or update of name on lesson_files
  for each row execute function guard_contact_text('lesson_file', 'in a file name', 'lesson_id', 'name@uploaded_by');

drop trigger if exists quiz_results_contact on quiz_results;
create trigger quiz_results_contact before insert or update of answers on quiz_results
  for each row execute function guard_contact_text('quiz_result', 'in quiz answers', 'id', 'answers:json@student_id');

-- Lesson summary (the report the student gets), the booking note and the cancel / decline reason.
drop trigger if exists lessons_contact_text on lessons;
create trigger lessons_contact_text before insert or update of summary, notes, cancel_reason on lessons
  for each row execute function guard_contact_text('lesson', 'in a lesson', 'id',
    'summary@tutor_id', 'notes@student_id', 'cancel_reason@cancelled_by');

-- Rating comments and the tutor's reply (the comment was already masked; the reply now goes through the trigger too).
drop trigger if exists reviews_contact on reviews;
create trigger reviews_contact before insert or update of comment, reply on reviews
  for each row execute function guard_contact_text('review', 'in a review', 'lesson_id', 'comment@student_id', 'reply@tutor_id');

-- The admin's tutor list: open contact alerts of each tutor's profile (shown as a warning in the review).
drop view if exists admin_tutors;
create view admin_tutors with (security_invoker = true) as
select tp.*, p.full_name, p.phone, p.email, p.city, p.country, p.status as account_status, p.created_at as joined_at,
       coalesce((select array_agg(subject_id) from tutor_subjects s where s.tutor_id = tp.user_id), '{}') as subject_ids,
       p.avatar_url,
       coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'file_path', d.file_path, 'created_at', d.created_at)
                                  order by d.created_at)
                 from tutor_documents d where d.tutor_id = tp.user_id), '[]') as documents,
       pc.changes as pending_changes, pc.submitted_at as pending_since,
       (select count(*)::int from message_flags f
         where f.status = 'new' and f.source in ('tutor_profile', 'profile') and f.source_id = tp.user_id::text) as contact_flags
from tutor_profiles tp
join profiles p on p.id = tp.user_id
left join tutor_pending_changes pc on pc.tutor_id = tp.user_id;
grant select on admin_tutors to authenticated;

-- Same as batch 9, except the notice shows the title as saved (contact details hidden), not as typed.
create or replace function assign_homework(p_student uuid, p_title text, p_details text, p_due timestamptz,
                                           p_lesson uuid default null, p_kind text default 'homework') returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); l lessons; s uuid := p_student; due timestamptz := p_due; hid uuid; k text := coalesce(p_kind, 'homework');
  shown text;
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
  shown := (select title from homework where id = hid);   -- as saved: contact details already hidden
  perform push_notification(s,
    case when k = 'before_lesson' then 'A task before your lesson' else 'New homework' end,
    shown,
    jsonb_build_object('type', 'homework', 'homework_id', hid,
                       'title_ar', case when k = 'before_lesson' then 'مهمة قبل الدرس' else 'واجب جديد' end,
                       'body_ar', shown));
  return hid;
end $$;
revoke execute on function assign_homework(uuid, text, text, timestamptz, uuid, text) from public, anon;
grant execute on function assign_homework(uuid, text, text, timestamptz, uuid, text) to authenticated;

-- ── 4. Money in notices: the app's currency ────────────────────────────────────────────────────────────────

-- "12,000 SYP" / "12,000 ل.س" when the app shows Syrian pounds (as the booking details line does), else "$12.00".
create or replace function money_text(p_usd numeric, p_ar boolean default false) returns text
language plpgsql stable set search_path = public as $$
declare rate numeric; cur text;
begin
  if p_usd is null then return null; end if;
  select (value #>> '{}')::numeric into rate from app_settings where key = 'usd_to_syp';
  select value #>> '{}' into cur from app_settings where key = 'display_currency';
  if coalesce(cur, 'USD') = 'SYP' and coalesce(rate, 0) > 0 then
    return to_char(round(p_usd * rate), 'FM999G999G999') || case when p_ar then ' ل.س' else ' SYP' end;
  end if;
  return '$' || to_char(p_usd, 'FM9999990.00');
end $$;
grant execute on function money_text(numeric, boolean) to authenticated;

-- Same as build 83, except: the refund is shown in the app's currency, and the reason is checked for contact
-- details before it is saved or sent.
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
  why := contact_guard(why, u, 'lesson', l.id::text, 'in a cancel reason');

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
  update lessons set status = 'cancelled', cancelled_by = u, cancel_reason = why, awaiting_tutor = false,
         tutor_cancelled = (u = l.tutor_id and l.status = 'confirmed' and not l.awaiting_tutor)
  where id = l.id;

  if u = l.tutor_id then
    perform push_notification(l.student_id, 'The tutor cancelled a lesson',
      'The tutor cancelled lesson #' || l.number || '.'
        || case when refunded > 0 then ' ' || money_text(refunded, false) || ' is back in your Dars balance.' else '' end
        || case when why is not null then ' Reason: ' || why else '' end,
      jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'wallet', refunded > 0, 'reason', why,
        'title_ar', 'ألغى المعلّم درساً',
        'body_ar', 'ألغى المعلّم الدرس رقم ' || l.number || '.'
          || case when refunded > 0 then ' عاد المبلغ كاملاً (' || money_text(refunded, true) || ') إلى رصيدك في درس.' else '' end
          || case when why is not null then ' السبب: ' || why else '' end));
    if l.status = 'confirmed' and not l.awaiting_tutor then perform refresh_tutor_stats(l.tutor_id); end if;
  else
    perform push_notification(l.tutor_id,
      'Lesson cancelled', 'Lesson #' || l.number || ' was cancelled.', jsonb_build_object('lesson_id', l.id));
    perform push_notification(u, 'You cancelled a lesson',
      'Lesson #' || l.number || ' is cancelled.'
        || case when refunded > 0 then ' ' || money_text(refunded, false) || ' is back in your Dars balance.'
                when late then ' It was cancelled late, so it is not refunded.' else '' end,
      jsonb_build_object('lesson_id', l.id, 'refunded', refunded, 'late', late, 'wallet', refunded > 0,
        'title_ar', 'ألغيت درساً',
        'body_ar', 'أُلغي الدرس رقم ' || l.number || '.'
          || case when refunded > 0 then ' عاد ' || money_text(refunded, true) || ' إلى رصيدك في درس.'
                  when late then ' أُلغي متأخراً، فلا يُعاد المبلغ.' else '' end));
  end if;
  return jsonb_build_object('refunded', refunded, 'late_cancellation', late, 'free_after_booking', fresh and not late);
end $$;

-- Same as build 83, except the tutor's decline reason is checked for contact details before it is saved or sent.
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
  why := contact_guard(why, u, 'lesson', l.id::text, 'in a decline reason');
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


-- ============================================================================================================
-- Item 2: with Realtime's public access switched off, the admin dashboard's live alerts ("admin-monitor") join a
-- private channel, so admins are let in. Everything else is as in session 1.
create or replace function realtime_can_join(p_topic text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  t text := coalesce(p_topic, '');
  room text;
begin
  if t like 'priv:%' then t := substring(t from 6); end if;   -- session 1: the private channel's own name
  if me is null or t = '' or length(t) > 120 then return false; end if;
  if t = 'dars-' || me::text or t = 'dars-wallet-' || me::text then return true; end if;
  -- Tester 18 Dec: the admin dashboard's live alerts channel is private now (public access switched off).
  if t = 'admin-monitor' then return is_admin(); end if;
  if t like 'dars-typing-%' then
    room := substring(t from 13);
    if room !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
    return exists (select 1 from conversations c where c.id = room::uuid and me in (c.student_id, c.tutor_id));
  end if;
  if t like 'dars-call-%' then
    room := substring(t from 11);
  elsif t like 'dars-room-%' then
    room := substring(t from 11);
  else
    return false;
  end if;
  if room like 'lesson-%' then
    return is_lesson_member(substring(room from 8));
  end if;
  if room !~ '^[a-zA-Z0-9-]{8,64}$' then return false; end if;
  return exists (
    select 1 from messages m join conversations c on c.id = m.conversation_id
     where m.kind = 'call' and m.body in ('video:' || room, 'voice:' || room, 'meet:' || room)
       and me in (c.student_id, c.tutor_id));
end $$;
revoke execute on function realtime_can_join(text) from public, anon;
grant execute on function realtime_can_join(text) to authenticated;
