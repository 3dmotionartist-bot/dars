-- Feature 8 (22 Dec 2026): the AI assistant for tutors.
--   A tutor opens Teaching tools → «مساعد الذكاء الاصطناعي» and asks for a draft of one of four things: a timed
--   lesson plan, a game or test (the existing question types), homework, or a short explanation. The edge function
--   ai-assistant takes out names, phone numbers, e-mails and links, asks the AI provider for a draft and gives it
--   back to the tutor only. Plans and games open in the usual editors, not saved; homework and explanations are
--   text the tutor edits and copies. Nothing reaches a student until the tutor saves it and sends it themself.
--   Students and parents never use it, and no student's name or details are sent.
--   It works only when all of these are true:
--     * the app setting 'ai_assistant_enabled' is true (dashboard > Settings; it stays false until the owner
--       turns it on);
--     * the tutor is on the dashboard's list of chosen tutors (setting 'ai_assistant_tutors'), or the scope
--       setting 'ai_assistant_scope' is 'all' and the tutor is approved;
--     * the provider's key is a Supabase secret (DEEPSEEK_API_KEY or GEMINI_API_KEY, the owner adds it, never in
--       chat or the repo) and the edge function ai-assistant is deployed.
--   Limits: 'ai_assistant_daily_per_tutor' drafts per tutor in any 24 hours (default 20), and a monthly budget
--   in US dollars for the whole of Dars ('ai_assistant_monthly_budget_usd', default 10). The cost of each draft is
--   worked out from the tokens the provider reports and the two price settings (dollars per million tokens).
--   Drafts still running count at their highest possible cost, so the budget can't be passed.
-- Safe to run more than once; deletes no data and changes no existing function. Old app versions don't call any
-- of this.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Settings (the dashboard can change them). Off by default.
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('ai_assistant_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_scope', '"chosen"'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_tutors', '[]'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_provider', '"deepseek"'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_model', '""'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_daily_per_tutor', '20'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_monthly_budget_usd', '10'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_price_in', '0.30'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('ai_assistant_price_out', '1.20'::jsonb) on conflict (key) do nothing;

-- A number setting as the dashboard saves it (a number, or a number typed as text). Anything else: p_default.
create or replace function ai_assist_num(p_key text, p_default numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select case when btrim(value #>> '{}') ~ '^[0-9]+(\.[0-9]+)?$' then btrim(value #>> '{}')::numeric end
                   from app_settings where key = p_key), p_default);
$$;
revoke execute on function ai_assist_num(text, numeric) from public, anon, authenticated;

-- The longest answer the function asks for, and the most it sends (tokens): the cost a running draft is held at.
create or replace function ai_assist_reserve_usd() returns numeric
language sql stable security definer set search_path = public as $$
  select (4000 * ai_assist_num('ai_assistant_price_in', 0.30) + 6000 * ai_assist_num('ai_assistant_price_out', 1.20)) / 1000000;
$$;
revoke execute on function ai_assist_reserve_usd() from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. One row per draft: no text the tutor typed and no draft, only who, when, what kind, how it went and the cost
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists ai_assist_log (
  id          uuid primary key default gen_random_uuid(),
  tutor_id    uuid not null references profiles(id) on delete cascade,
  kind        text not null check (kind in ('plan', 'quiz', 'homework', 'explain')),
  provider    text not null check (char_length(provider) <= 20),
  model       text not null check (char_length(model) <= 80),
  created_at  timestamptz not null default now(),
  ok          boolean,                                  -- null = still running, true = draft given, false = failed
  error       text check (char_length(error) <= 40),
  tokens_in   int not null default 0 check (tokens_in >= 0),
  tokens_out  int not null default 0 check (tokens_out >= 0),
  cost_usd    numeric(12, 6) not null default 0 check (cost_usd >= 0)
);
create index if not exists ai_assist_log_time on ai_assist_log (created_at);
create index if not exists ai_assist_log_tutor on ai_assist_log (tutor_id, created_at);
alter table ai_assist_log enable row level security;   -- no policies: the functions below only
revoke all on ai_assist_log from anon, authenticated;

-- The start of this month in Damascus.
create or replace function ai_assist_month_start() returns timestamptz
language sql stable set search_path = public as $$
  select date_trunc('month', now() at time zone 'Asia/Damascus') at time zone 'Asia/Damascus';
$$;
revoke execute on function ai_assist_month_start() from public, anon, authenticated;

-- Spent this month: the cost of finished drafts, plus running ones (under 5 minutes old) at their highest cost.
create or replace function ai_assist_month_spent() returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when ok is null and created_at > now() - interval '5 minutes' then ai_assist_reserve_usd()
                           else cost_usd end), 0)
    from ai_assist_log where created_at >= ai_assist_month_start();
$$;
revoke execute on function ai_assist_month_spent() from public, anon, authenticated;

-- How many drafts this tutor has left in the last 24 hours (failed ones count: they reached the provider).
create or replace function ai_assist_tries_left(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select greatest(0, least(ai_assist_num('ai_assistant_daily_per_tutor', 20), 500)::int
                     - (select count(*)::int from ai_assist_log
                        where tutor_id = p_user and created_at > now() - interval '24 hours'));
$$;
revoke execute on function ai_assist_tries_left(uuid) from public, anon, authenticated;

-- Null when this person may use the assistant, else why not: off, not_tutor, not_chosen.
create or replace function ai_assist_access(p_user uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare chosen boolean; approved boolean;
begin
  if not coalesce((select value = 'true'::jsonb or value = '"true"'::jsonb from app_settings where key = 'ai_assistant_enabled'), false) then
    return 'off';
  end if;
  if p_user is null or not exists (select 1 from profiles where id = p_user and status = 'active' and role = 'tutor')
     or not exists (select 1 from tutor_profiles where user_id = p_user) then
    return 'not_tutor';
  end if;
  select exists (select 1 from app_settings s, jsonb_array_elements_text(case when jsonb_typeof(s.value) = 'array' then s.value else '[]'::jsonb end) x
                 where s.key = 'ai_assistant_tutors' and x = p_user::text) into chosen;
  if chosen then return null; end if;
  select exists (select 1 from tutor_profiles where user_id = p_user and verification = 'approved') into approved;
  if approved and coalesce((select value #>> '{}' from app_settings where key = 'ai_assistant_scope'), 'chosen') = 'all' then
    return null;
  end if;
  return 'not_chosen';
end $$;
revoke execute on function ai_assist_access(uuid) from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The edge function's two calls (service role only: the app cannot call them)
-- ─────────────────────────────────────────────────────────────────────────────
-- Checks every rule, counts the draft and returns the provider, the model and the names to take OUT of the
-- tutor's text (the tutor's own name and the names of the tutor's students; they are never sent to the provider).
-- A refusal returns {"error": "<code>"}: bad_request, off, not_tutor, not_chosen, daily_limit, budget_limit.
create or replace function ai_assist_start(p_user uuid, p_kind text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare code text; budget numeric; log_id uuid; prov text; model text; names jsonb; me text;
begin
  if p_kind is null or p_kind not in ('plan', 'quiz', 'homework', 'explain') then
    return jsonb_build_object('error', 'bad_request');
  end if;
  code := ai_assist_access(p_user);
  if code is not null then return jsonb_build_object('error', code); end if;

  -- one start at a time across Dars, so two tutors at the same moment cannot pass the budget together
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
    model := case prov when 'gemini' then 'gemini-3.5-flash-lite' else 'deepseek-flash' end;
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
    'max_tokens', 6000,
    'names', jsonb_build_object('tutor', me, 'students', names),
    'tries_left', ai_assist_tries_left(p_user));
end $$;
revoke execute on function ai_assist_start(uuid, text) from public, anon, authenticated;
grant execute on function ai_assist_start(uuid, text) to service_role;

-- Records how one draft went: the error (null when a draft was given) and the tokens the provider reported.
-- The cost is worked out here from the price settings. 'not_configured' (no key for the provider) removes the row.
create or replace function ai_assist_finish(p_log uuid, p_error text, p_tokens_in int, p_tokens_out int) returns void
language plpgsql volatile security definer set search_path = public as $$
declare g ai_assist_log%rowtype; tin int := least(greatest(coalesce(p_tokens_in, 0), 0), 10000000);
  tout int := least(greatest(coalesce(p_tokens_out, 0), 0), 10000000);
begin
  select * into g from ai_assist_log where id = p_log for update;
  if g.id is null or g.ok is not null then return; end if;   -- unknown or already finished: nothing to do
  -- the provider's key is not set yet: nothing was sent, so the draft is not counted at all
  if p_error = 'not_configured' then delete from ai_assist_log where id = g.id; return; end if;
  update ai_assist_log
     set ok = nullif(btrim(coalesce(p_error, '')), '') is null,
         error = left(nullif(btrim(coalesce(p_error, '')), ''), 40),
         tokens_in = tin, tokens_out = tout,
         cost_usd = round((tin * ai_assist_num('ai_assistant_price_in', 0.30)
                          + tout * ai_assist_num('ai_assistant_price_out', 1.20)) / 1000000, 6)
   where id = g.id;
end $$;
revoke execute on function ai_assist_finish(uuid, text, int, int) from public, anon, authenticated;
grant execute on function ai_assist_finish(uuid, text, int, int) to service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. The tutor's app: may I use it, and how many drafts are left today. Nobody else sees the assistant.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function ai_assistant_info() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); code text;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  code := ai_assist_access(u);
  if code is not null then return jsonb_build_object('enabled', false, 'reason', code); end if;
  return jsonb_build_object(
    'enabled', true,
    'tries_left', ai_assist_tries_left(u),
    'daily', least(ai_assist_num('ai_assistant_daily_per_tutor', 20), 500)::int,
    -- the monthly budget is used up: the panel says it is paused until next month
    'paused', ai_assist_num('ai_assistant_monthly_budget_usd', 10) <= 0
              or ai_assist_month_spent() + ai_assist_reserve_usd() > ai_assist_num('ai_assistant_monthly_budget_usd', 10));
end $$;
revoke execute on function ai_assistant_info() from public, anon;
grant execute on function ai_assistant_info() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. The dashboard: this month's use and cost, per tutor. The chosen tutors are the setting ai_assistant_tutors.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_ai_assistant_usage() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m timestamptz := ai_assist_month_start(); chosen jsonb;
begin
  perform require_admin();
  select case when jsonb_typeof(value) = 'array' then value else '[]'::jsonb end into chosen
    from app_settings where key = 'ai_assistant_tutors';
  chosen := coalesce(chosen, '[]'::jsonb);
  return jsonb_build_object(
    'month_start', m,
    'month_cost', (select coalesce(sum(cost_usd), 0) from ai_assist_log where created_at >= m),
    'month_requests', (select count(*) from ai_assist_log where created_at >= m),
    'month_failed', (select count(*) from ai_assist_log where created_at >= m and ok = false),
    'today_requests', (select count(*) from ai_assist_log where created_at > now() - interval '24 hours'),
    'budget', ai_assist_num('ai_assistant_monthly_budget_usd', 10),
    'tutors', coalesce((
      select jsonb_agg(jsonb_build_object(
               'tutor_id', t.id, 'full_name', p.full_name,
               'chosen', chosen ? t.id::text,
               'requests', coalesce(u.requests, 0), 'failed', coalesce(u.failed, 0),
               'cost', coalesce(u.cost, 0), 'last_at', u.last_at,
               'kinds', coalesce(u.kinds, '{}'::jsonb))
             order by coalesce(u.requests, 0) desc, p.full_name)
        from (select x::uuid as id from jsonb_array_elements_text(chosen) x
               where x ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              union
              select distinct tutor_id from ai_assist_log where created_at >= m) t
        join profiles p on p.id = t.id
        left join lateral (
          select count(*) as requests, count(*) filter (where ok = false) as failed, sum(cost_usd) as cost,
                 max(created_at) as last_at,
                 (select jsonb_object_agg(kind, n) from (select kind, count(*) as n from ai_assist_log
                    where tutor_id = t.id and created_at >= m group by kind) k) as kinds
            from ai_assist_log where tutor_id = t.id and created_at >= m) u on true), '[]'::jsonb));
end $$;
revoke execute on function admin_ai_assistant_usage() from public, anon;
grant execute on function admin_ai_assistant_usage() to authenticated;
