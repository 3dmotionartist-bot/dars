-- Build 107 fixes (one PR). Safe to run more than once.
--   1. Mark delivered: only once most of the lesson time has passed, and (online) only when the student joined.
--      Same rule for group lessons: only the seats whose student joined are delivered.
--   2. Admin two-step sign-in: an admin's database rights need a session that passed the second step (TOTP, aal2).
--      Switch: app_settings admin_mfa_required (true). Emergency only, from the SQL editor:
--        update app_settings set value = 'false' where key = 'admin_mfa_required';
--   3. AI assistant: the stronger default Gemini model, a longer answer for the model's own checking, and the
--      provider name for the tutor notice.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Mark delivered
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('deliver_after_pct', '75'), ('deliver_needs_join', 'true')
on conflict (key) do nothing;

-- When the tutor may mark a lesson (or a group lesson) delivered: after this share of its time.
create or replace function deliver_open_at(p_start timestamptz, p_minutes int) returns timestamptz
language sql stable security definer set search_path = public as $$
  select p_start + make_interval(secs => round(p_minutes * 60
           * least(greatest(coalesce(setting_num('deliver_after_pct'), 75), 0), 100) / 100)::int);
$$;
revoke execute on function deliver_open_at(timestamptz, int) from public, anon, authenticated;

-- Did anyone but the tutor (the student) come into the lesson room?
create or replace function lesson_student_joined(p_lesson uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lesson_attendance a join lessons l on l.id = a.lesson_id
                  where a.lesson_id = p_lesson and a.event = 'join' and a.user_id <> l.tutor_id);
$$;
revoke execute on function lesson_student_joined(uuid) from public, anon, authenticated;

create or replace function mark_lesson_delivered(p_lesson uuid)
returns void language plpgsql security definer set search_path = public as $$
declare u uuid := me(); l lessons%rowtype; opens timestamptz;
begin
  select * into l from lessons where id = p_lesson for update;
  if l.id is null or l.tutor_id <> u then raise exception 'Lesson not found'; end if;
  if l.status <> 'confirmed' then raise exception 'Only confirmed lessons can be marked delivered'; end if;
  if l.starts_at > now() then raise exception 'The lesson has not started yet'; end if;
  -- Build 107 (17): a 60-minute lesson was marked delivered 7 minutes in, with nobody in the room
  opens := deliver_open_at(l.starts_at, l.duration_min);
  if now() < opens then
    raise exception 'You can mark this lesson delivered % minutes after it starts',
      ceil(extract(epoch from opens - l.starts_at) / 60)::int;
  end if;
  if coalesce(l.mode::text, 'online') <> 'in_person' and not lesson_student_joined(l.id)
     and coalesce((select value #>> '{}' from app_settings where key = 'deliver_needs_join'), 'true') = 'true' then
    raise exception 'The student did not join this lesson, so it cannot be marked delivered. If they did not come, report a no-show';
  end if;
  update lessons set status = 'delivered', delivered_at = now() where id = l.id;
  update tutor_profiles set minutes_taught = minutes_taught + l.duration_min where user_id = l.tutor_id;
  perform credit_tutor_internal(l.id);
  perform push_notification(l.student_id, 'We value your opinion!', 'Rate your lesson #' || l.number, jsonb_build_object('lesson_id', l.id));
end $$;
revoke execute on function mark_lesson_delivered(uuid) from public, anon;
grant execute on function mark_lesson_delivered(uuid) to authenticated;

create or replace function mark_group_delivered(p_group uuid) returns int
language plpgsql volatile security definer set search_path = public as $$
declare g group_lessons%rowtype; s record; n int := 0; opens timestamptz;
begin
  select * into g from group_lessons where id = p_group;
  if g.id is null or g.tutor_id <> me() then raise exception 'Group lesson not found'; end if;
  if now() < g.starts_at then raise exception 'The lesson has not started yet'; end if;
  opens := deliver_open_at(g.starts_at, g.duration_min);
  if now() < opens then
    raise exception 'You can mark this lesson delivered % minutes after it starts',
      ceil(extract(epoch from opens - g.starts_at) / 60)::int;
  end if;
  -- Build 107 (17): only the students who came in are delivered; the others stay for a no-show report
  for s in select id from lessons
            where group_id = g.id and status = 'confirmed'
              and (coalesce(mode::text, 'online') = 'in_person' or lesson_student_joined(id)
                   or coalesce((select value #>> '{}' from app_settings where key = 'deliver_needs_join'), 'true') <> 'true') loop
    perform mark_lesson_delivered(s.id);
    n := n + 1;
  end loop;
  if n = 0 and exists (select 1 from lessons where group_id = g.id and status = 'confirmed') then
    raise exception 'No student joined this group lesson, so it cannot be marked delivered';
  end if;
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

insert into server_texts (id, pattern, ar) values
  (2832, 'You can mark this lesson delivered (\d+) minutes after it starts',
         'يمكنك تأكيد إتمام الدرس بعد \1 دقيقة من بدايته'),
  (2833, 'The student did not join this lesson, so it cannot be marked delivered\. If they did not come, report a no-show',
         'لم يدخل الطالب إلى هذا الدرس، لذلك لا يمكن تأكيد إتمامه. إن لم يحضر، أبلغ عن غيابه'),
  (2834, 'No student joined this group lesson, so it cannot be marked delivered',
         'لم يدخل أي طالب إلى هذا الدرس الجماعي، لذلك لا يمكن تأكيد إتمامه')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Admin two-step sign-in (Supabase Auth MFA, TOTP)
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('admin_mfa_required', 'true') on conflict (key) do nothing;

-- An admin acts as admin only from a session that passed the second step ("aal": "aal2" in the sign-in token).
-- With admin_mfa_required = false it is as before. Non-admin accounts are not affected.
create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'admin' and status = 'active')
     and (coalesce((select value #>> '{}' from app_settings where key = 'admin_mfa_required'), 'true') <> 'true'
          or coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', '') = 'aal2');
$$;

-- The dashboard asks this after sign-in: is this account an admin, and does it still need the second step?
create or replace function admin_mfa_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'admin', exists (select 1 from profiles where id = auth.uid() and role = 'admin' and status = 'active'),
    'required', coalesce((select value #>> '{}' from app_settings where key = 'admin_mfa_required'), 'true') = 'true',
    'aal', coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'aal', ''));
$$;
revoke execute on function admin_mfa_state() from public, anon;
grant execute on function admin_mfa_state() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. AI assistant
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function ai_assist_reserve_usd() returns numeric
language sql stable security definer set search_path = public as $$
  select (4000 * ai_assist_num('ai_assistant_price_in', 0.30) + 8000 * ai_assist_num('ai_assistant_price_out', 1.20)) / 1000000;
$$;
revoke execute on function ai_assist_reserve_usd() from public, anon, authenticated;

create or replace function ai_assist_start(p_user uuid, p_kind text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare code text; budget numeric; log_id uuid; prov text; model text; names jsonb; me text;
begin
  if p_kind is null or p_kind not in ('plan', 'quiz', 'homework', 'explain') then
    return jsonb_build_object('error', 'bad_request');
  end if;
  code := ai_assist_access(p_user);
  if code is not null then return jsonb_build_object('error', code); end if;

  perform pg_advisory_xact_lock(hashtext('dars_ai_assist_budget'));
  if ai_assist_tries_left(p_user) <= 0 then return jsonb_build_object('error', 'daily_limit'); end if;
  budget := ai_assist_num('ai_assistant_monthly_budget_usd', 10);
  if budget <= 0 or ai_assist_month_spent() + ai_assist_reserve_usd() > budget then
    return jsonb_build_object('error', 'budget_limit');
  end if;

  prov := coalesce((select value #>> '{}' from app_settings where key = 'ai_assistant_provider'), 'deepseek');
  if prov not in ('deepseek', 'gemini') then prov := 'deepseek'; end if;
  model := btrim(coalesce((select value #>> '{}' from app_settings where key = 'ai_assistant_model'), ''));
  if model !~ '^[a-z0-9][a-z0-9.\-]{2,60}$' then
    -- Build 107 (1): 3.5 Flash-Lite got fractions wrong; 3.8 Flash is Google's strongest Flash with a free tier
    model := case prov when 'gemini' then 'gemini-3.8-flash' else 'deepseek-flash' end;
  end if;

  insert into ai_assist_log (tutor_id, kind, provider, model) values (p_user, p_kind, prov, model) returning id into log_id;

  select full_name into me from profiles where id = p_user;
  select coalesce(jsonb_agg(n), '[]'::jsonb) into names from (
    select distinct p.full_name as n from lessons l join profiles p on p.id = l.student_id
     where l.tutor_id = p_user and coalesce(btrim(p.full_name), '') <> ''
     limit 300) x;
  return jsonb_build_object(
    'log_id', log_id,
    'provider', prov,
    'model', model,
    'max_tokens', 8000,
    'names', jsonb_build_object('tutor', me, 'students', names),
    'tries_left', ai_assist_tries_left(p_user));
end $$;
revoke execute on function ai_assist_start(uuid, text) from public, anon, authenticated;
grant execute on function ai_assist_start(uuid, text) to service_role;

create or replace function ai_assistant_info() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); code text; prov text;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  code := ai_assist_access(u);
  if code is not null then return jsonb_build_object('enabled', false, 'reason', code); end if;
  prov := coalesce((select value #>> '{}' from app_settings where key = 'ai_assistant_provider'), 'deepseek');
  return jsonb_build_object(
    'enabled', true,
    'tries_left', ai_assist_tries_left(u),
    'daily', least(ai_assist_num('ai_assistant_daily_per_tutor', 20), 500)::int,
    'provider', case when prov in ('deepseek', 'gemini') then prov else 'deepseek' end,   -- Build 107 (3): the notice names it
    'paused', ai_assist_num('ai_assistant_monthly_budget_usd', 10) <= 0
              or ai_assist_month_spent() + ai_assist_reserve_usd() > ai_assist_num('ai_assistant_monthly_budget_usd', 10));
end $$;
revoke execute on function ai_assistant_info() from public, anon;
grant execute on function ai_assistant_info() to authenticated;
