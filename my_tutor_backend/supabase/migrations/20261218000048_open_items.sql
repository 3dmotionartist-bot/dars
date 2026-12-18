-- Open items of 18 Dec 2026 (security review of PR #62 + tester notes). Safe to run twice; deletes no data
-- except a teaching item its owner deletes on purpose (6).
--  1. Files: a chat file or voice note must be a known kind of file. The server refuses other extensions
--     (filter_message), storage refuses executable names in every bucket and unknown ones in the chat buckets,
--     and the chat buckets take only known content types.
--  2. No-show: only a stay INSIDE the lesson time (5 minutes before the start to the end) of at least
--     attendance_min_minutes (default 2) counts as "the student joined". The app now sends a heartbeat ('here')
--     every minute while in the room, so a join that is closed at once does not count.
--  3. The server refuses a tutor cancel once a confirmed lesson has started.
--  4. The closed-package refund trigger never returns more than was paid minus what already came back.
--  5. Secret settings (the TURN password, keys) are hidden by a fixed list (secret_settings), not only by name,
--     and their values are no longer written to the audit log.
--  6. A kept file name loses right-to-left marks (U+202E and others), so it always shows its real extension.
--  7. Teaching tools: delete_teach_item deletes a whole game, test, plan or material (kept hidden instead when
--     homework or results still point to it). The owner may remove the item's own library file.

-- ── 1 + 6. Chat files: known extensions only, names without direction marks ─────────────────────────────────
create or replace function chat_file_ext_ok(p_kind text, p_bucket text, p_ext text) returns boolean
language sql immutable set search_path = public as $$
  select case
    when p_kind = 'voice' then p_bucket = 'voice-notes'
         and p_ext = any (array['m4a', 'aac', 'mp3', 'ogg', 'oga', 'opus', 'wav', 'webm', 'mp4'])
    when p_kind = 'image' then p_bucket = 'chat-files'
         and p_ext = any (array['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'bmp', 'avif'])
    when p_kind = 'file' then p_bucket = 'chat-files'
         and p_ext = any (array['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt',
                                'mp4', 'mov', 'm4v', 'webm', '3gp', 'mkv'])
    else false end;
$$;

-- Unicode direction marks and isolates: they can make "photo_fdp.jpg" read like a picture.
create or replace function strip_bidi(p text) returns text
language sql immutable set search_path = public as $$
  select regexp_replace(coalesce(p, ''),
    '[' || chr(8206) || chr(8207) || chr(8234) || '-' || chr(8238) || chr(8294) || '-' || chr(8297) || chr(1564) || ']',
    '', 'g');
$$;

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
      ext := substring(new.file_url from '\.([a-z0-9]{2,5})$');
      -- 18 Dec (review 1): only known kinds of file, in the right bucket
      if not chat_file_ext_ok(new.kind::text, split_part(new.file_url, '/', 1), ext) then
        raise exception 'This file type is not allowed';
      end if;
      -- 18 Dec (review 7): no direction marks, so the real extension is what shows
      nm := btrim(regexp_replace(strip_bidi(coalesce(new.body, '')), '[[:cntrl:]/\\]', '_', 'g'));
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

-- Storage: may a file with this name go into this bucket? Never a program anywhere; the chat buckets take
-- only the extensions above. Used by a restrictive policy, so the old policies still decide WHO may write.
create or replace function storage_name_ok(p_bucket text, p_name text) returns boolean
language sql immutable set search_path = public as $$
  with e as (select lower(coalesce(substring(p_name from '\.([^./\\]+)$'), '')) as ext)
  select case
    when e.ext = any (array['exe', 'com', 'bat', 'cmd', 'ps1', 'psm1', 'psd1', 'msi', 'msp', 'msix', 'appx',
                            'lnk', 'url', 'js', 'jse', 'vbs', 'vbe', 'wsf', 'wsh', 'hta', 'scr', 'pif', 'cpl',
                            'jar', 'reg', 'dll', 'sys', 'inf', 'scf', 'apk', 'xapk', 'aab', 'dmg', 'pkg', 'app',
                            'sh', 'bash', 'command', 'deb', 'rpm', 'run', 'bin', 'svg', 'svgz', 'html', 'htm',
                            'xhtml', 'shtml', 'xml', 'iso', 'img', 'vhd', 'vhdx', 'chm', 'application', 'gadget',
                            'docm', 'xlsm', 'pptm', 'dotm', 'xltm', 'xlam', 'ppam', 'ppsm'])
      then false
    when p_bucket = 'voice-notes' then chat_file_ext_ok('voice', 'voice-notes', e.ext)
    when p_bucket = 'chat-files' then chat_file_ext_ok('image', 'chat-files', e.ext) or chat_file_ext_ok('file', 'chat-files', e.ext)
    else true end
  from e;
$$;
grant execute on function storage_name_ok(text, text) to authenticated;

do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  -- the chat buckets: named content types (no SVG or HTML "images"), same sizes as before
  update storage.buckets set file_size_limit = 50 * 1024 * 1024, allowed_mime_types = array[
      'image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif', 'image/bmp', 'image/x-ms-bmp',
      'image/avif', 'video/*', 'application/pdf', 'text/plain',
      'application/msword', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.ms-excel', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.ms-powerpoint', 'application/vnd.openxmlformats-officedocument.presentationml.presentation']
  where id = 'chat-files';
  update storage.buckets set file_size_limit = 5 * 1024 * 1024, allowed_mime_types = array['audio/*', 'video/webm', 'video/mp4']
  where id = 'voice-notes';

  execute $p$drop policy if exists "safe file names insert" on storage.objects$p$;
  execute $p$create policy "safe file names insert" on storage.objects as restrictive for insert to authenticated
    with check (public.storage_name_ok(bucket_id, name))$p$;
  execute $p$drop policy if exists "safe file names update" on storage.objects$p$;
  execute $p$create policy "safe file names update" on storage.objects as restrictive for update to authenticated
    using (true) with check (public.storage_name_ok(bucket_id, name))$p$;
end $$;

-- ── 2. No-show: a real stay inside the lesson time ───────────────────────────────────────────────────────────
alter table lesson_attendance add column if not exists until timestamptz;   -- last heartbeat of an open join

insert into app_settings (key, value) values ('attendance_min_minutes', '2') on conflict (key) do nothing;

-- Seconds the person was in the room between 5 minutes before the start and the end. A join lasts until the
-- next leave, or (with no leave) until its last heartbeat. A join with neither counts as no time at all.
create or replace function lesson_presence_seconds(p_lesson uuid, p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  with l as (
    select starts_at - interval '5 minutes' as w0, starts_at + make_interval(mins => duration_min) as w1
    from lessons where id = p_lesson
  ), ev as (
    select a.event, a.at, a.until,
           lead(a.event) over (order by a.at, a.id) as next_event,
           lead(a.at) over (order by a.at, a.id) as next_at
    from lesson_attendance a where a.lesson_id = p_lesson and a.user_id = p_user
  ), seg as (
    select ev.at as s,
           case when ev.next_event = 'leave' then ev.next_at
                else least(greatest(coalesce(ev.until, ev.at), ev.at), coalesce(ev.next_at, 'infinity'::timestamptz)) end as e
    from ev where ev.event = 'join'
  )
  select coalesce(sum(greatest(0, extract(epoch from least(seg.e, l.w1) - greatest(seg.s, l.w0)))), 0)::int
  from seg cross join l;
$$;
revoke execute on function lesson_presence_seconds(uuid, uuid) from public, anon, authenticated;

create or replace function student_attended(p_lesson uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select lesson_presence_seconds(p_lesson, (select student_id from lessons where id = p_lesson))
         >= 60 * greatest(coalesce(setting_num('attendance_min_minutes'), 2), 1);
$$;
revoke execute on function student_attended(uuid) from public, anon, authenticated;

-- Same as launch 1c, plus 'here': a heartbeat that moves the open join's "until" (no new row).
create or replace function log_lesson_attendance(p_lesson uuid, p_event text, p_device text)
returns void language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); l lessons%rowtype; open_id bigint;
begin
  if not is_active_user() then raise exception 'Not allowed' using errcode = '42501'; end if;
  if p_event not in ('join', 'leave', 'here') then raise exception 'Unknown event'; end if;
  select * into l from lessons where id = p_lesson;
  if not found or u is null or u not in (l.student_id, l.tutor_id) then raise exception 'Lesson not found'; end if;
  if now() < l.starts_at - interval '1 hour' or now() > l.starts_at + make_interval(mins => l.duration_min) + interval '6 hours' then
    return;      -- outside the lesson's day window: not recorded
  end if;
  if p_event = 'here' then
    select a.id into open_id from lesson_attendance a
    where a.lesson_id = p_lesson and a.user_id = u and a.event = 'join'
      and not exists (select 1 from lesson_attendance b where b.lesson_id = p_lesson and b.user_id = u
                        and b.event = 'leave' and (b.at, b.id) > (a.at, a.id))
    order by a.at desc, a.id desc limit 1;
    if open_id is not null then
      update lesson_attendance set until = greatest(coalesce(until, at), now()) where id = open_id;
      return;
    end if;
    p_event := 'join';          -- a heartbeat with no open join (the join was lost): it starts one
  end if;
  if (select count(*) from lesson_attendance where lesson_id = p_lesson and user_id = u) >= 200 then return; end if;
  insert into lesson_attendance (lesson_id, user_id, event, device, until)
  values (p_lesson, u, p_event, nullif(left(coalesce(p_device, ''), 20), ''), case when p_event = 'join' then now() end);
end $$;
revoke execute on function log_lesson_attendance(uuid, text, text) from public, anon;
grant execute on function log_lesson_attendance(uuid, text, text) to authenticated;

create or replace function report_student_no_show(p_lesson uuid)
returns void language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype;
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  if l.status <> 'confirmed' or now() < l.starts_at + interval '15 minutes' then
    raise exception 'You can report a no-show 15 minutes after the start time';
  end if;
  -- 18 Dec (review 2): only a real stay inside the lesson time counts, not a join closed at once
  if student_attended(l.id) then
    raise exception 'The student joined this lesson, so it cannot be marked as a no-show';
  end if;
  update lessons set status = 'no_show', no_show_at = now() where id = l.id;
  perform credit_tutor_internal(l.id);         -- held like every earning; the student can dispute for 48 hours
  perform push_notification(l.student_id, 'Missed lesson',
    'Lesson #' || l.number || ' was marked as no-show. If you attended, report it within 48 hours.',
    jsonb_build_object('lesson_id', l.id));
end $$;

-- ── 3. No tutor cancel after a confirmed lesson started ──────────────────────────────────────────────────────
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
  -- 18 Dec (review 4): after the start the tutor reports a no-show or contacts Dars instead
  if u = l.tutor_id and l.status = 'confirmed' and not l.awaiting_tutor and now() >= l.starts_at then
    raise exception 'This lesson has started, so the tutor can no longer cancel it';
  end if;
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

-- ── 4. Closed-package refund: never more than paid minus what already came back ──────────────────────────────
create or replace function packages_closed_lesson_refund() returns trigger
language plpgsql security definer set search_path = public as $$
declare amt numeric; paid numeric; back numeric;
begin
  if old.status = 'cancelled' and new.status = 'cancelled' and coalesce(new.closed_refund, false)
     and new.used_minutes < old.used_minutes then
    amt := round(new.price * (old.used_minutes - new.used_minutes) / (new.total_hours * 60.0), 6);
    paid := coalesce((select -sum(amount) from wallet_transactions where package_id = new.id and kind = 'booking'), 0)
          + coalesce((select sum(amount) from payments where package_id = new.id and status in ('paid', 'refunded')), 0);
    back := coalesce((select sum(amount) from wallet_transactions where package_id = new.id and kind = 'refund'), 0);
    amt := greatest(least(amt, paid - back), 0);
    if amt > 0 then
      insert into wallet_transactions (user_id, amount, kind, package_id, note)
      values (new.student_id, amt, 'refund', new.id, 'Lesson from a closed package refunded');
    end if;
  end if;
  return new;
end $$;
revoke execute on function packages_closed_lesson_refund() from public, anon, authenticated;

-- ── 5. Secret settings: a fixed list ────────────────────────────────────────────────────────────────────────
create table if not exists secret_settings (key text primary key);
alter table secret_settings enable row level security;          -- no policies: server functions only
revoke all on secret_settings from public, anon, authenticated;
insert into secret_settings (key) values ('turn_credential'), ('gemini_api_key'), ('relay_token'), ('webhook_secret')
on conflict (key) do nothing;

-- On the list, or (a safety net for a key nobody listed yet) named like a secret.
create or replace function is_secret_setting(p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from secret_settings where key = p_key)
      or coalesce(p_key, '') ~* '(credential|secret|password|passwd|api_?key|token|private)';
$$;
revoke execute on function is_secret_setting(text) from public, anon, authenticated;

create or replace function admin_set_setting(p_key text, p_value jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform require_admin();
  insert into app_settings (key, value, updated_at) values (p_key, p_value, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  -- a secret's value never goes into the audit log, only that it changed
  perform audit('setting', p_key,
    case when is_secret_setting(p_key) then jsonb_build_object('secret', true)
         else jsonb_build_object('value', p_value) end);
end $$;

create or replace function admin_settings_last_changes()
returns table (key text, changed_at timestamptz, changed_by text, value jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return query
    select distinct on (a.target) a.target, a.created_at, coalesce(nullif(p.full_name, ''), 'system'),
           case when is_secret_setting(a.target) then null else a.data -> 'value' end
    from audit_log a left join profiles p on p.id = a.actor_id
    where a.action = 'setting' and a.target is not null
    order by a.target, a.created_at desc, a.id desc;
end $$;
revoke execute on function admin_settings_last_changes() from public, anon;
grant execute on function admin_settings_last_changes() to authenticated;

create or replace function admin_setting_history(p_key text, p_limit int default 5)
returns table (changed_at timestamptz, changed_by text, value jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return query
    select a.created_at, coalesce(p.full_name, 'system'),
           case when is_secret_setting(p_key) then null else a.data -> 'value' end
    from audit_log a left join profiles p on p.id = a.actor_id
    where a.action = 'setting' and a.target = p_key
    order by a.created_at desc limit least(greatest(coalesce(p_limit, 5), 1), 50);
end $$;
revoke execute on function admin_setting_history(text, int) from public, anon;
grant execute on function admin_setting_history(text, int) to authenticated;

-- Old audit rows that still hold a secret's value: keep who and when, drop the value.
update audit_log set data = jsonb_build_object('secret', true)
where action = 'setting' and is_secret_setting(target) and data ? 'value';

-- ── 7. Teaching tools: delete a whole item ──────────────────────────────────────────────────────────────────
-- Its owner (or the Dars team for any item). When homework or results still point to it, it is hidden instead
-- (archived and taken out of the library), so what students already got keeps its title. Returns
-- {"deleted": true|false, "file_path": "..."}: the app removes the item's own library file after a real delete.
create or replace function delete_teach_item(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare it teach_items; used boolean;
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into it from teach_items where id = p_id for update;
  if it.id is null or (it.owner_id is distinct from auth.uid() and not is_admin()) then raise exception 'Item not found'; end if;
  used := exists (select 1 from homework where item_id = it.id) or exists (select 1 from quiz_results where item_id = it.id);
  if used then
    update teach_items set archived_at = coalesce(archived_at, now()), library = 'no', updated_at = now() where id = it.id;
    return jsonb_build_object('deleted', false, 'file_path', null);
  end if;
  delete from teach_items where id = it.id;
  return jsonb_build_object('deleted', true,
    'file_path', case when it.file_path is not null
                        and not exists (select 1 from teach_items t where t.file_path = it.file_path)
                      then it.file_path end);
end $$;
revoke execute on function delete_teach_item(uuid) from public, anon;
grant execute on function delete_teach_item(uuid) to authenticated;

do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  -- the owner removes their own library files (the Dars team the "dars" ones)
  execute $p$drop policy if exists "library delete" on storage.objects$p$;
  execute $p$create policy "library delete" on storage.objects for delete to authenticated
    using (bucket_id = 'library'
           and (((storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_tutor()))
                or ((storage.foldername(name))[1] = 'dars' and (select public.is_admin()))))$p$;
end $$;

-- ── Arabic for the new texts ─────────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2201, 'This file type is not allowed', 'هذا النوع من الملفات غير مسموح'),
  (2202, 'This lesson has started, so the tutor can no longer cancel it',
         'بدأ هذا الدرس، فلا يمكن للمعلّم إلغاؤه الآن. إذا لم يحضر الطالب فسجّله غائباً، أو تواصل مع فريق درس.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
