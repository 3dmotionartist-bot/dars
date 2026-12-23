-- Feature 9 (22 Dec 2026): the premium tutor plan («الاشتراك المميز»), built switched OFF.
--   A tutor pays a monthly fee from their Dars balance (lesson earnings, or a top-up by receipt like students)
--   and gets, while the plan is running:
--     * a «مميز» badge on their card and profile;
--     * a small lift in search (only in the default "best match" order, only among tutors who already match the
--       student's filters, and only if the tutor's rating and number of reviews reach the settings below);
--     * profile views and bookings of the last 30 days on their plan screen;
--     * more room for their own materials and lesson templates (item limit, 500 for everyone else);
--     * the AI assistant (when it is on) and extra drafts a day;
--     * optionally a lower commission (setting; 0 = no change, the default).
--   The tutor switches it on after seeing the price and the renewal date, and can stop renewing at any time; the
--   paid days stay. A daily job renews; a short balance gives a few days' grace before the plan ends.
--
-- Three separate switches in the dashboard (Settings), all OFF after this file:
--   premium_enabled                 the whole plan. Off: no sign-ups, no badge, no lift, no extras, no charges.
--   premium_search_lift_enabled     the search lift only. Off: search is in its usual order at once; badge stays.
--   premium_wallet_charges_enabled  wallet charges only. Off: nothing is deducted, no new sign-ups by the tutor;
--                                   running plans keep their days and keep working until charges are back on.
-- Money guards: at most ONE charge per tutor per day (Damascus) and one per plan period (unique indexes), the
-- subscription row is locked while charging, a charge needs the tutor's available balance (held earnings are never
-- taken), and the tutor must have seen the current price. The dashboard can refund any charge once by hand.
--
-- Safe to run more than once; deletes no data. Old app versions call none of this and keep working: search returns
-- the same columns, and its order only changes when the lift switch is on.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Settings (the dashboard can change them)
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('premium_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_search_lift_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_wallet_charges_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_price_usd', '5'::jsonb) on conflict (key) do nothing;          -- a month, in dollars
insert into app_settings (key, value) values ('premium_period_days', '30'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_grace_days', '3'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_lift_points', '3'::jsonb) on conflict (key) do nothing;        -- = half a star
insert into app_settings (key, value) values ('premium_lift_min_rating', '4.5'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_lift_min_reviews', '3'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_item_limit', '1000'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_ai_access', 'true'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_ai_extra_daily', '10'::jsonb) on conflict (key) do nothing;
insert into app_settings (key, value) values ('premium_commission_rate', '0'::jsonb) on conflict (key) do nothing;    -- 0 = no change

-- The wallet line of a premium charge or refund. (Old apps show it as "balance adjustment".)
-- Note: the new value is only used inside plpgsql bodies below, so this file also runs in one transaction.
alter type wallet_kind add value if not exists 'premium';

-- A true/false setting as the dashboard saves it.
create or replace function premium_flag(p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true'::jsonb or value = '"true"'::jsonb from app_settings where key = p_key), false);
$$;
revoke execute on function premium_flag(text) from public, anon, authenticated;

-- A number setting (a number, or a number typed as text). Anything else: p_default.
create or replace function premium_num(p_key text, p_default numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select case when btrim(value #>> '{}') ~ '^[0-9]+(\.[0-9]+)?$' then btrim(value #>> '{}')::numeric end
                   from app_settings where key = p_key), p_default);
$$;
revoke execute on function premium_num(text, numeric) from public, anon, authenticated;

create or replace function premium_on() returns boolean
language sql stable security definer set search_path = public as $$ select premium_flag('premium_enabled'); $$;
revoke execute on function premium_on() from public, anon, authenticated;

create or replace function premium_charges_on() returns boolean
language sql stable security definer set search_path = public as $$
  select premium_flag('premium_enabled') and premium_flag('premium_wallet_charges_enabled');
$$;
revoke execute on function premium_charges_on() from public, anon, authenticated;

create or replace function premium_price() returns numeric
language sql stable security definer set search_path = public as $$
  select round(least(premium_num('premium_price_usd', 5), 1000), 2);
$$;
revoke execute on function premium_price() from public, anon, authenticated;

create or replace function premium_period_days() returns int
language sql stable security definer set search_path = public as $$
  select greatest(1, least(premium_num('premium_period_days', 30), 366))::int;
$$;
revoke execute on function premium_period_days() from public, anon, authenticated;

create or replace function premium_grace_days() returns int
language sql stable security definer set search_path = public as $$
  select greatest(0, least(premium_num('premium_grace_days', 3), 30))::int;
$$;
revoke execute on function premium_grace_days() from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Tables (read and written only through the functions below)
-- ─────────────────────────────────────────────────────────────────────────────
-- One row per tutor. Stopping renewal = auto_renew false: the plan runs to current_period_end, then ends.
create table if not exists premium_subscriptions (
  tutor_id              uuid primary key references tutor_profiles(user_id) on delete cascade,
  status                text not null default 'active' check (status in ('active', 'grace', 'expired')),
  auto_renew            boolean not null default true,
  current_period_start  timestamptz not null default now(),
  current_period_end    timestamptz not null,
  grace_until           timestamptz,
  granted_by            uuid references profiles(id) on delete set null,   -- the last period was given by the Dars team
  ended_reason          text check (ended_reason in ('cancelled', 'short_balance', 'admin', 'grace_cancelled')),
  short_notified_at     timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);
alter table premium_subscriptions enable row level security;   -- no policies
revoke all on premium_subscriptions from anon, authenticated;

-- One row per charge. A refund marks the row (it can happen once).
create table if not exists premium_charges (
  id            bigint generated always as identity primary key,
  tutor_id      uuid not null references tutor_profiles(user_id) on delete cascade,
  amount        numeric(14, 6) not null check (amount > 0),
  period_start  timestamptz not null,
  period_end    timestamptz not null,
  charge_day    date not null,                            -- the day in Damascus
  wallet_tx_id  bigint references wallet_transactions(id),
  created_at    timestamptz not null default now(),
  refunded_at   timestamptz,
  refunded_by   uuid references profiles(id) on delete set null,
  refund_tx_id  bigint references wallet_transactions(id),
  refund_note   text check (char_length(refund_note) <= 300)
);
-- never two charges for one tutor on one day, and never two charges for one period
create unique index if not exists premium_charges_one_a_day on premium_charges (tutor_id, charge_day);
create unique index if not exists premium_charges_one_a_period on premium_charges (tutor_id, period_start);
create index if not exists premium_charges_time on premium_charges (created_at);
alter table premium_charges enable row level security;
revoke all on premium_charges from anon, authenticated;

-- Profile views of a premium tutor (one per viewer per day), kept only while the plan is on.
create table if not exists premium_views (
  tutor_id   uuid not null references tutor_profiles(user_id) on delete cascade,
  viewer_id  uuid not null references profiles(id) on delete cascade,
  day        date not null,
  primary key (tutor_id, day, viewer_id)
);
alter table premium_views enable row level security;
revoke all on premium_views from anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Is this tutor premium now?
-- ─────────────────────────────────────────────────────────────────────────────
-- True while the whole plan is on and: the paid (or given) days are running; or the plan is in its grace days;
-- or wallet charges are paused and the plan is due for renewal (it keeps working until charges are back on).
create or replace function tutor_is_premium(p_tutor uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select premium_on() and exists (
    select 1 from premium_subscriptions s
     where s.tutor_id = p_tutor
       and ((s.status = 'active' and s.current_period_end > now())
            or (s.status = 'grace' and s.grace_until > now())
            or (s.status in ('active', 'grace') and s.auto_renew and not premium_flag('premium_wallet_charges_enabled'))));
$$;
revoke execute on function tutor_is_premium(uuid) from public, anon, authenticated;

-- The badge: ids of every premium tutor now (empty while the plan is off). Public, like the badge itself.
create or replace function premium_tutor_ids() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(s.tutor_id order by s.tutor_id), '[]'::jsonb)
    from premium_subscriptions s
    join tutor_profiles t on t.user_id = s.tutor_id and t.verification = 'approved'
   where premium_on() and s.status in ('active', 'grace') and tutor_is_premium(s.tutor_id);
$$;
revoke execute on function premium_tutor_ids() from public;
grant execute on function premium_tutor_ids() to anon, authenticated;

-- Search lift points for the default order: 0 unless the plan AND the lift switch are on.
create or replace function premium_lift_points() returns numeric
language sql stable security definer set search_path = public as $$
  select case when premium_flag('premium_enabled') and premium_flag('premium_search_lift_enabled')
              then least(premium_num('premium_lift_points', 3), 10) else 0 end;
$$;
revoke execute on function premium_lift_points() from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Charging (one place; everything that takes money goes through here)
-- ─────────────────────────────────────────────────────────────────────────────
-- Charges one period for the tutor and moves the plan on. The caller has locked the subscription row.
-- Returns 'charged', or why not: 'off' (charges paused), 'short' (balance too low), 'already' (charged today or
-- for this period already), 'free' (price 0: the period is moved on without a charge).
create or replace function premium_charge_locked(p_tutor uuid, p_start timestamptz, p_now timestamptz) returns text
language plpgsql volatile security definer set search_path = public as $$
declare price numeric := premium_price(); pend timestamptz; day date := (p_now at time zone 'Asia/Damascus')::date; tx bigint;
begin
  if not premium_charges_on() then return 'off'; end if;
  pend := p_start + make_interval(days => premium_period_days());
  if exists (select 1 from premium_charges where tutor_id = p_tutor and (charge_day = day or period_start = p_start)) then
    return 'already';
  end if;
  if price <= 0 then
    update premium_subscriptions set status = 'active', current_period_start = p_start, current_period_end = pend,
           grace_until = null, granted_by = null, ended_reason = null, short_notified_at = null, updated_at = p_now
     where tutor_id = p_tutor;
    return 'free';
  end if;
  -- the money the tutor can spend or withdraw now (held earnings excluded)
  if wallet_balance(p_tutor) < price then return 'short'; end if;
  insert into wallet_transactions (user_id, amount, kind, note)
  values (p_tutor, -price, 'premium'::wallet_kind, 'Premium plan') returning id into tx;
  insert into premium_charges (tutor_id, amount, period_start, period_end, charge_day, wallet_tx_id)
  values (p_tutor, price, p_start, pend, day, tx);
  update premium_subscriptions set status = 'active', current_period_start = p_start, current_period_end = pend,
         grace_until = null, granted_by = null, ended_reason = null, short_notified_at = null, updated_at = p_now
   where tutor_id = p_tutor;
  return 'charged';
end $$;
revoke execute on function premium_charge_locked(uuid, timestamptz, timestamptz) from public, anon, authenticated;

-- Where a renewal period starts: right after the last one if it ended within the grace days, else now.
create or replace function premium_next_start(p_end timestamptz, p_now timestamptz) returns timestamptz
language sql stable security definer set search_path = public as $$
  select case when p_end > p_now then p_end
              when p_end > p_now - make_interval(days => premium_grace_days()) then p_end
              else p_now end;
$$;
revoke execute on function premium_next_start(timestamptz, timestamptz) from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. The tutor's app
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function premium_info() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid(); s premium_subscriptions%rowtype; approved boolean; prem boolean;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not premium_on() or not exists (select 1 from tutor_profiles where user_id = u) then
    return jsonb_build_object('enabled', false);
  end if;
  select * into s from premium_subscriptions where tutor_id = u;
  select verification = 'approved' into approved from tutor_profiles where user_id = u;
  prem := tutor_is_premium(u);
  return jsonb_build_object(
    'enabled', true,
    'charges_on', premium_charges_on(),
    'can_join', approved,
    'price_usd', premium_price(),
    'period_days', premium_period_days(),
    'grace_days', premium_grace_days(),
    'balance_usd', wallet_balance(u),
    'extras', jsonb_build_object(
      'badge', true,
      'search_lift', premium_lift_points() > 0,
      'lift_min_rating', premium_num('premium_lift_min_rating', 4.5),
      'lift_min_reviews', premium_num('premium_lift_min_reviews', 3)::int,
      'item_limit', greatest(500, least(premium_num('premium_item_limit', 1000), 5000))::int,
      'ai_access', premium_flag('premium_ai_access'),
      'ai_extra_daily', least(premium_num('premium_ai_extra_daily', 10), 200)::int,
      'commission', nullif(premium_num('premium_commission_rate', 0), 0)),
    'premium', prem,
    'status', coalesce(s.status, 'none'),
    'auto_renew', coalesce(s.auto_renew, false),
    'period_end', s.current_period_end,
    'grace_until', s.grace_until,
    'granted', s.granted_by is not null,
    'stats', case when prem then jsonb_build_object(
      'views_30d', (select count(*) from premium_views where tutor_id = u and day > (now() at time zone 'Asia/Damascus')::date - 30),
      'bookings_30d', (select count(*) from lessons where tutor_id = u and created_at > now() - interval '30 days'
                         and status in ('confirmed', 'delivered', 'no_show', 'disputed')),
      'students_30d', (select count(distinct student_id) from lessons where tutor_id = u and created_at > now() - interval '30 days'
                         and status in ('confirmed', 'delivered', 'no_show', 'disputed'))) end,
    'charges', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'amount', c.amount, 'at', c.created_at,
                                  'period_end', c.period_end, 'refunded', c.refunded_at is not null) order by c.created_at desc)
                         from (select * from premium_charges where tutor_id = u order by created_at desc limit 12) c), '[]'::jsonb));
end $$;
revoke execute on function premium_info() from public, anon;
grant execute on function premium_info() to authenticated;

-- The tutor switches the plan on. p_price is the price the tutor saw; a changed price is refused.
-- No plan or an ended plan: charged now, from now. In grace: charged now (renewal). Days already running
-- (given by Dars, or renewal was stopped): nothing is charged now, renewal is switched back on.
create or replace function premium_subscribe(p_price numeric) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); s premium_subscriptions%rowtype; r text; now_ timestamptz := now();
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  if not premium_on() then raise exception 'The premium plan is not available'; end if;
  if not exists (select 1 from tutor_profiles where user_id = u and verification = 'approved') then
    raise exception 'The premium plan is for approved tutors';
  end if;
  if p_price is null or round(p_price, 2) <> premium_price() then
    raise exception 'The price has changed. Check the new price.';
  end if;
  insert into premium_subscriptions (tutor_id, status, auto_renew, current_period_start, current_period_end)
  values (u, 'expired', false, now_, now_) on conflict (tutor_id) do nothing;
  select * into s from premium_subscriptions where tutor_id = u for update;

  if s.status = 'active' and s.current_period_end > now_ then
    if s.auto_renew then raise exception 'Your premium plan is already on'; end if;
    if not premium_charges_on() then raise exception 'Premium sign-up is paused for now. Try again later.'; end if;
    update premium_subscriptions set auto_renew = true, ended_reason = null, updated_at = now_ where tutor_id = u;
    return premium_info();
  end if;
  if not premium_charges_on() then raise exception 'Premium sign-up is paused for now. Try again later.'; end if;
  update premium_subscriptions set auto_renew = true where tutor_id = u;
  r := premium_charge_locked(u, case when s.status = 'grace' then premium_next_start(s.current_period_end, now_) else now_ end, now_);
  if r = 'short' then raise exception 'Your balance is not enough. Top up your wallet first.'; end if;
  if r = 'already' then raise exception 'You were already charged today. Try again tomorrow.'; end if;
  if r not in ('charged', 'free') then raise exception 'Premium sign-up is paused for now. Try again later.'; end if;
  return premium_info();
end $$;
revoke execute on function premium_subscribe(numeric) from public, anon;
grant execute on function premium_subscribe(numeric) to authenticated;

-- The tutor stops renewal. The paid days stay. In grace (unpaid days) the plan ends now.
create or replace function premium_cancel() returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); s premium_subscriptions%rowtype;
begin
  if u is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into s from premium_subscriptions where tutor_id = u for update;
  if s.tutor_id is null or s.status = 'expired' then return premium_info(); end if;
  if s.status = 'grace' then
    update premium_subscriptions set status = 'expired', auto_renew = false, grace_until = null,
           ended_reason = 'grace_cancelled', updated_at = now() where tutor_id = u;
  else
    update premium_subscriptions set auto_renew = false, ended_reason = 'cancelled', updated_at = now() where tutor_id = u;
  end if;
  return premium_info();
end $$;
revoke execute on function premium_cancel() from public, anon;
grant execute on function premium_cancel() to authenticated;

-- A student or parent opened a premium tutor's profile: counted once a day per viewer. Nothing while off.
create or replace function premium_log_view(p_tutor uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid();
begin
  if u is null or p_tutor is null or u = p_tutor or not tutor_is_premium(p_tutor) then return; end if;
  insert into premium_views (tutor_id, viewer_id, day) values (p_tutor, u, (now() at time zone 'Asia/Damascus')::date)
  on conflict do nothing;
end $$;
revoke execute on function premium_log_view(uuid) from public, anon;
grant execute on function premium_log_view(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. The daily job: renew, give grace, end
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function premium_renew_all(p_now timestamptz default now()) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare s record; r text; charged int := 0; graced int := 0; ended int := 0; failed int := 0;
begin
  if not premium_on() then return jsonb_build_object('skipped', 'off'); end if;

  -- renewal stopped and the days are over: the plan ends
  for s in select tutor_id from premium_subscriptions
            where status = 'active' and not auto_renew and current_period_end <= p_now loop
    update premium_subscriptions set status = 'expired', updated_at = p_now where tutor_id = s.tutor_id;
    perform push_notification(s.tutor_id, 'Premium plan ended', 'Your premium plan has ended. You can switch it on again from Premium plan.',
      jsonb_build_object('type', 'premium', 'title_ar', 'انتهى اشتراكك المميز',
                         'body_ar', 'انتهى اشتراكك المميز. فيك تشغّله من جديد من «الاشتراك المميز».'));
    ended := ended + 1;
  end loop;

  -- wallet charges paused: nothing is deducted and running plans keep going until charges are back on
  if not premium_flag('premium_wallet_charges_enabled') then
    return jsonb_build_object('charged', 0, 'grace', 0, 'ended', ended, 'failed', 0, 'charges', 'paused');
  end if;

  for s in select tutor_id from premium_subscriptions
            where auto_renew and ((status = 'active' and current_period_end <= p_now) or status = 'grace')
            order by current_period_end loop
    begin
      perform 1 from premium_subscriptions where tutor_id = s.tutor_id for update;
      -- read again under the lock (the tutor may have stopped renewal a moment ago)
      if not exists (select 1 from premium_subscriptions where tutor_id = s.tutor_id and auto_renew
                     and ((status = 'active' and current_period_end <= p_now) or status = 'grace')) then
        continue;
      end if;
      if (select status from premium_subscriptions where tutor_id = s.tutor_id) = 'grace'
         and (select grace_until from premium_subscriptions where tutor_id = s.tutor_id) <= p_now then
        -- try a last time before ending
        r := premium_charge_locked(s.tutor_id, p_now, p_now);
        if r in ('charged', 'free') then
          charged := charged + 1;
        elsif r = 'short' then
          update premium_subscriptions set status = 'expired', auto_renew = false, grace_until = null,
                 ended_reason = 'short_balance', updated_at = p_now where tutor_id = s.tutor_id;
          perform push_notification(s.tutor_id, 'Premium plan ended', 'Your premium plan ended because your balance was not enough to renew it.',
            jsonb_build_object('type', 'premium', 'title_ar', 'انتهى اشتراكك المميز',
                               'body_ar', 'انتهى اشتراكك المميز لأن رصيدك ما كفّى للتجديد. فيك تشغّله من جديد بعد ما تشحن رصيدك.'));
          ended := ended + 1;
        end if;
        continue;
      end if;
      r := premium_charge_locked(s.tutor_id,
             premium_next_start((select current_period_end from premium_subscriptions where tutor_id = s.tutor_id), p_now), p_now);
      if r in ('charged', 'free') then
        charged := charged + 1;
        if r = 'charged' then
          perform push_notification(s.tutor_id, 'Premium plan renewed', 'Your premium plan was renewed from your Dars balance.',
            jsonb_build_object('type', 'premium', 'title_ar', 'تجدّد اشتراكك المميز',
                               'body_ar', 'تجدّد اشتراكك المميز وانخصم رسمه من رصيدك في درس.'));
        end if;
      elsif r = 'short' and (select status from premium_subscriptions where tutor_id = s.tutor_id) = 'active' then
        update premium_subscriptions
           set status = 'grace', grace_until = current_period_end + make_interval(days => premium_grace_days()),
               short_notified_at = p_now, updated_at = p_now
         where tutor_id = s.tutor_id;
        perform push_notification(s.tutor_id, 'Top up to keep your premium plan',
          'Your balance is not enough to renew your premium plan. Top up within ' || premium_grace_days() || ' days to keep it.',
          jsonb_build_object('type', 'premium', 'title_ar', 'اشحن رصيدك لتحافظ على اشتراكك المميز',
                             'body_ar', 'رصيدك ما بيكفي لتجديد اشتراكك المميز. اشحن رصيدك خلال ' || premium_grace_days() || ' أيام لتحافظ عليه.'));
        graced := graced + 1;
      end if;
    exception when others then
      failed := failed + 1;   -- one tutor's problem never stops the others; nothing was charged for this one
    end;
  end loop;
  return jsonb_build_object('charged', charged, 'grace', graced, 'ended', ended, 'failed', failed);
end $$;
revoke execute on function premium_renew_all(timestamptz) from public, anon, authenticated;

-- Every day at 06:00 UTC (09:00 Damascus). It does nothing while the plan is off.
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'dars-premium-renew';
    perform cron.schedule('dars-premium-renew', '0 6 * * *', 'select public.premium_renew_all()');
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. The dashboard
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function admin_premium_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m timestamptz := date_trunc('month', now() at time zone 'Asia/Damascus') at time zone 'Asia/Damascus';
begin
  perform require_admin();
  return jsonb_build_object(
    'enabled', premium_on(),
    'search_lift', premium_flag('premium_search_lift_enabled'),
    'charges', premium_flag('premium_wallet_charges_enabled'),
    'price_usd', premium_price(),
    'premium_now', (select count(*) from premium_subscriptions s where tutor_is_premium(s.tutor_id)),
    'month_income', (select coalesce(sum(amount), 0) from premium_charges where created_at >= m and refunded_at is null),
    'month_refunds', (select coalesce(sum(amount), 0) from premium_charges where refunded_at >= m),
    'tutors', coalesce((
      select jsonb_agg(jsonb_build_object(
               'tutor_id', s.tutor_id, 'full_name', p.full_name, 'status', s.status, 'auto_renew', s.auto_renew,
               'premium', tutor_is_premium(s.tutor_id), 'period_end', s.current_period_end, 'grace_until', s.grace_until,
               'granted', s.granted_by is not null, 'ended_reason', s.ended_reason, 'since', s.created_at,
               'balance', wallet_balance(s.tutor_id),
               'paid_total', (select coalesce(sum(amount), 0) from premium_charges c where c.tutor_id = s.tutor_id and c.refunded_at is null),
               'charges', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'amount', c.amount, 'at', c.created_at,
                                            'period_end', c.period_end, 'refunded_at', c.refunded_at) order by c.created_at desc)
                                    from (select * from premium_charges c where c.tutor_id = s.tutor_id order by created_at desc limit 10) c), '[]'::jsonb))
             order by tutor_is_premium(s.tutor_id) desc, s.current_period_end desc)
        from premium_subscriptions s join profiles p on p.id = s.tutor_id), '[]'::jsonb));
end $$;
revoke execute on function admin_premium_list() from public, anon;
grant execute on function admin_premium_list() to authenticated;

-- Give a tutor premium days by hand (no charge). Adds to days already running. Renewal stays as it was.
create or replace function admin_premium_grant(p_tutor uuid, p_days int) returns void
language plpgsql volatile security definer set search_path = public as $$
declare a uuid := require_admin(); s premium_subscriptions%rowtype; base timestamptz;
begin
  if p_days is null or p_days not between 1 and 366 then raise exception 'Choose 1 to 366 days'; end if;
  if not exists (select 1 from tutor_profiles where user_id = p_tutor) then raise exception 'Tutor not found'; end if;
  insert into premium_subscriptions (tutor_id, status, auto_renew, current_period_start, current_period_end)
  values (p_tutor, 'expired', false, now(), now()) on conflict (tutor_id) do nothing;
  select * into s from premium_subscriptions where tutor_id = p_tutor for update;
  base := case when s.status = 'active' and s.current_period_end > now() then s.current_period_end else now() end;
  update premium_subscriptions
     set status = 'active', current_period_start = case when base = now() then now() else current_period_start end,
         current_period_end = base + make_interval(days => p_days), grace_until = null, granted_by = a,
         ended_reason = null, short_notified_at = null, updated_at = now()
   where tutor_id = p_tutor;
  perform audit('premium_grant', p_tutor::text, jsonb_build_object('days', p_days));
  perform push_notification(p_tutor, 'Premium days from Dars', 'The Dars team gave you ' || p_days || ' days of the premium plan.',
    jsonb_build_object('type', 'premium', 'title_ar', 'أيام مميزة من درس',
                       'body_ar', 'فريق درس أعطاك ' || p_days || ' يوم من الاشتراك المميز.'));
end $$;
revoke execute on function admin_premium_grant(uuid, int) from public, anon;
grant execute on function admin_premium_grant(uuid, int) to authenticated;

-- Give back one charge to the tutor's balance. Only once per charge. p_end_plan ends the plan now too.
create or replace function admin_premium_refund(p_charge bigint, p_note text default null, p_end_plan boolean default false) returns void
language plpgsql volatile security definer set search_path = public as $$
declare a uuid := require_admin(); c premium_charges%rowtype; tx bigint;
begin
  if char_length(coalesce(p_note, '')) > 300 then raise exception 'The note is too long'; end if;
  select * into c from premium_charges where id = p_charge for update;
  if c.id is null then raise exception 'Charge not found'; end if;
  if c.refunded_at is not null then raise exception 'This charge was already refunded'; end if;
  insert into wallet_transactions (user_id, amount, kind, note)
  values (c.tutor_id, c.amount, 'premium'::wallet_kind, 'Premium plan refund') returning id into tx;
  update premium_charges set refunded_at = now(), refunded_by = a, refund_tx_id = tx, refund_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = c.id;
  if coalesce(p_end_plan, false) then
    update premium_subscriptions set status = 'expired', auto_renew = false, grace_until = null, ended_reason = 'admin', updated_at = now()
     where tutor_id = c.tutor_id;
  end if;
  perform audit('premium_refund', c.tutor_id::text, jsonb_build_object('charge', c.id, 'amount', c.amount, 'end_plan', coalesce(p_end_plan, false)));
  perform push_notification(c.tutor_id, 'Premium fee refunded', 'A premium plan fee was returned to your Dars balance.',
    jsonb_build_object('type', 'premium', 'title_ar', 'رجع رسم الاشتراك المميز',
                       'body_ar', 'رجعنالك رسم الاشتراك المميز على رصيدك في درس.'));
end $$;
revoke execute on function admin_premium_refund(bigint, text, boolean) from public, anon;
grant execute on function admin_premium_refund(bigint, text, boolean) to authenticated;

-- End a tutor's plan now (no refund by itself).
create or replace function admin_premium_end(p_tutor uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  perform require_admin();
  update premium_subscriptions set status = 'expired', auto_renew = false, grace_until = null, ended_reason = 'admin', updated_at = now()
   where tutor_id = p_tutor;
  if not found then raise exception 'This tutor has no premium plan'; end if;
  perform audit('premium_end', p_tutor::text, '{}'::jsonb);
end $$;
revoke execute on function admin_premium_end(uuid) from public, anon;
grant execute on function admin_premium_end(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. The extras, in the existing functions (each unchanged while the plan is off)
-- ─────────────────────────────────────────────────────────────────────────────
-- 8a. Commission: a premium tutor pays the lower of the usual rate and premium_commission_rate (0 = no change).
create or replace function commission_for(p_tutor uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select least(
    coalesce((select commission_rate from tutor_profiles where user_id = p_tutor), setting_num('commission_rate'), 0.15),
    case when premium_num('premium_commission_rate', 0) > 0 and premium_num('premium_commission_rate', 0) < 1
              and tutor_is_premium(p_tutor)
         then premium_num('premium_commission_rate', 0) end);
$$;
revoke execute on function commission_for(uuid) from public, anon, authenticated;

-- 8b. Own items (materials, games, lesson templates): 500, or premium_item_limit for a premium tutor.
create or replace function teach_item_limit(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select case when tutor_is_premium(p_user) then greatest(500, least(premium_num('premium_item_limit', 1000), 5000))::int else 500 end;
$$;
revoke execute on function teach_item_limit(uuid) from public, anon, authenticated;

-- Same as batch 11 except the item limit line.
create or replace function save_teach_item_internal(p_item jsonb, p_admin boolean) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me uuid := auth.uid(); old teach_items; iid uuid; k text := p_item->>'kind'; fp text := nullif(trim(coalesce(p_item->>'file_path', '')), '');
  g int := nullif(p_item->>'grade', '')::int; lt boolean := coalesce((p_item->>'level_test')::boolean, false);
  tl int := nullif(p_item->>'time_limit_min', '')::int; mt text := nullif(p_item->>'material_type', ''); lim int;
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
  if not p_admin and old.id is null then
    lim := teach_item_limit(me);
    if (select count(*) from teach_items where owner_id = me and archived_at is null) >= lim then
      raise exception 'You have reached % items. Archive some first.', lim;
    end if;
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

-- 8c. AI assistant: a premium tutor may use it (when it is on and premium_ai_access is true) and gets extra
-- drafts a day. Same as migration 056 otherwise.
create or replace function ai_assist_tries_left(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select greatest(0, least(ai_assist_num('ai_assistant_daily_per_tutor', 20), 500)::int
                     + case when tutor_is_premium(p_user) then least(premium_num('premium_ai_extra_daily', 10), 200)::int else 0 end
                     - (select count(*)::int from ai_assist_log
                        where tutor_id = p_user and created_at > now() - interval '24 hours'));
$$;
revoke execute on function ai_assist_tries_left(uuid) from public, anon, authenticated;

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
  if approved and premium_flag('premium_ai_access') and tutor_is_premium(p_user) then return null; end if;
  return 'not_chosen';
end $$;
revoke execute on function ai_assist_access(uuid) from public, anon, authenticated;

-- 8d. Search: the lift. Same as Build 83 except the "best" order adds premium_lift_points() for a premium tutor
-- whose rating and reviews reach the settings. With the lift off the points are 0 and the order is unchanged.
-- The other orders (price, rating) never change. Same columns as before.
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
                    (select id from study_levels where id = p_level), 'high') as shown,
           premium_lift_points() as lift,
           premium_num('premium_lift_min_rating', 4.5) as lift_rating,
           premium_num('premium_lift_min_reviews', 3) as lift_reviews
  ), m as (
    select t.user_id, p.full_name, p.avatar_url, p.gender, p.country, t.headline, t.years_experience, t.languages,
           t.teaches_online, t.teaches_in_person, t.hourly_price, t.currency, t.max_package_discount, t.instant_booking,
           t.cancel_hours, t.available_now and (t.dnd_until is null or t.dnd_until < now()) as available_now,
           t.rating_avg, t.rating_count, round(t.minutes_taught::numeric / 60.0) as hours_taught, t.video_url,
           t.verified_at > now() - interval '30 days' as is_new,
           tutor_price(t.user_id, q.lv) as lp,
           case when q.lift > 0 and coalesce(t.rating_avg, 0) >= q.lift_rating and coalesce(t.rating_count, 0) >= q.lift_reviews
                     and tutor_is_premium(t.user_id) then q.lift else 0 end as lift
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
               + m.lift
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

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. Arabic for the new refusals and notifications
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2801, 'The premium plan is not available', 'الاشتراك المميز غير متاح'),
  (2802, 'The premium plan is for approved tutors', 'الاشتراك المميز للمعلمين المقبولين فقط'),
  (2803, 'The price has changed\. Check the new price\.', 'تغيّر السعر. راجع السعر الجديد.'),
  (2804, 'Your premium plan is already on', 'اشتراكك المميز شغّال'),
  (2805, 'Premium sign-up is paused for now\. Try again later\.', 'الاشتراك المميز متوقف مؤقتاً. جرّب لاحقاً.'),
  (2806, 'Your balance is not enough\. Top up your wallet first\.', 'رصيدك لا يكفي. اشحن محفظتك أولاً.'),
  (2807, 'You were already charged today\. Try again tomorrow\.', 'تم الخصم منك اليوم. جرّب غداً.'),
  (2808, 'Choose 1 to 366 days', 'اختر من 1 إلى 366 يوماً'),
  (2810, 'The note is too long', 'الملاحظة طويلة جداً'),
  (2811, 'Charge not found', 'الخصم غير موجود'),
  (2812, 'This charge was already refunded', 'هذا الخصم أُعيد من قبل'),
  (2813, 'This tutor has no premium plan', 'هذا المعلم ليس لديه اشتراك مميز'),
  (2814, 'You have reached (.+) items\. Archive some first\.', 'وصلت إلى \1 عنصر. أرشف بعضها أولاً.'),
  (2815, 'Premium plan ended', 'انتهى اشتراكك المميز'),
  (2816, 'Premium plan renewed', 'تجدّد اشتراكك المميز'),
  (2817, 'Top up to keep your premium plan', 'اشحن رصيدك لتحافظ على اشتراكك المميز'),
  (2818, 'Premium days from Dars', 'أيام مميزة من درس'),
  (2819, 'Premium fee refunded', 'رجع رسم الاشتراك المميز'),
  (2820, 'Your premium plan has ended\. You can switch it on again from Premium plan\.', 'انتهى اشتراكك المميز. يمكنك تشغيله من جديد من «الاشتراك المميز».'),
  (2821, 'Your premium plan ended because your balance was not enough to renew it\.', 'انتهى اشتراكك المميز لأن رصيدك لم يكفِ للتجديد.'),
  (2822, 'Your premium plan was renewed from your Dars balance\.', 'تجدّد اشتراكك المميز وخُصم رسمه من رصيدك في درس.'),
  (2823, 'Your balance is not enough to renew your premium plan\. Top up within (.+) days to keep it\.', 'رصيدك لا يكفي لتجديد اشتراكك المميز. اشحن رصيدك خلال \1 أيام لتحافظ عليه.'),
  (2824, 'The Dars team gave you (.+) days of the premium plan\.', 'فريق درس أعطاك \1 يوماً من الاشتراك المميز.'),
  (2825, 'A premium plan fee was returned to your Dars balance\.', 'أُعيد رسم الاشتراك المميز إلى رصيدك في درس.')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
