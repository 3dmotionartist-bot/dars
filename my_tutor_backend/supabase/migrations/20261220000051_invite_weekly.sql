-- 20 Dec 2026: features 4 (invite code) and 5 (weekly parent report), approved by the owner on 20 Dec.
-- Safe to run more than once. Deletes no data except the unused setting row referral_commission.
-- Older app builds keep working: new tables, new functions and one new lesson column with a default;
-- no function an older build calls changes its name, its inputs or its result columns.
--
-- 4. Invite code
--    * every student has a personal code (my_invite); the friend types it once, at sign-up (redeem_invite_code);
--    * the friend's first lesson costs invite_discount_pct less (20%), at most invite_max_syp pounds; Dars pays it
--      from its commission: lessons.price and lessons.commission stay as they were, so the tutor's earning
--      (price − commission) is the same; only what the student pays is lower (lessons.invite_discount);
--    * the inviter gets the same amount as wallet credit once that lesson is delivered and was paid (receipt
--      approved or paid from the balance), at most invite_monthly_cap rewarded invites a month (Damascus time);
--    * abuse limits: one code per new account (no lessons yet, account at most 7 days old), the phone's id is saved
--      at sign-up and at each sign-in (account_devices): a second account on the same phone gets no discount, and
--      there is no reward when both accounts used the same phone or the same payment receipt;
--    * refunds already return only what the student paid (refund_lesson_internal adds up the balance used and the
--      paid payments), so a discounted lesson gives back the discounted amount; a reward is taken back if the
--      friend's lesson is refunded after it was delivered;
--    * Admin → Settings: on/off (starts OFF), discount %, maximum in pounds, monthly cap; Admin → Invites: the list
--      of codes used, with flags;
--    * the old unused "Invite & earn 10%" idea goes: the referral_commission setting is removed.
-- 5. Weekly parent report
--    * every Friday 18:00 Damascus (15:00 UTC, pg_cron job dars-weekly-parent-report) each linked parent with the
--      "Weekly report" switch on gets one report: lessons of the last 7 and the next 7 days, attendance, homework
--      and the tutor's lesson summary, saved in weekly_reports, with an in-app notice + push (type weekly_report);
--    * e-mail stays off (the batch 4 weekly e-mail job is unchanged and sends nothing while e-mails are off).

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Settings
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values
  ('invite_enabled', 'false'),         -- the owner switches it on in Admin → Settings
  ('invite_discount_pct', '0.20'),     -- 20% off the friend's first lesson
  ('invite_max_syp', '25000'),         -- … at most this many Syrian pounds (needs usd_to_syp set)
  ('invite_monthly_cap', '5')          -- rewarded invites per inviter per month
on conflict (key) do nothing;
delete from app_settings where key = 'referral_commission';

create or replace function invite_settings() returns jsonb
language sql stable security definer set search_path = public as $$
  with s as (
    select coalesce((select (value #>> '{}')::boolean from app_settings where key = 'invite_enabled'), false) as enabled,
           least(greatest(coalesce(setting_num('invite_discount_pct'), 0.20), 0), 0.9) as pct,
           greatest(coalesce(setting_num('invite_max_syp'), 0), 0) as max_syp,
           greatest(coalesce(setting_num('invite_monthly_cap'), 5), 0)::int as cap,
           coalesce(setting_num('usd_to_syp'), 0) as rate
  )
  select jsonb_build_object('enabled', enabled, 'pct', pct, 'max_syp', max_syp, 'cap', cap, 'rate', rate,
                            -- the maximum in dollars (amounts are kept in dollars); no rate set = no discount
                            'cap_usd', case when rate > 0 then round(max_syp / rate, 6) else 0 end)
  from s;
$$;
revoke execute on function invite_settings() from public, anon;
grant execute on function invite_settings() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Tables
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists invite_codes (
  user_id    uuid primary key references profiles(id) on delete cascade,
  code       text not null unique check (code ~ '^[A-HJ-NP-Z2-9]{6}$'),
  created_at timestamptz not null default now()
);
alter table invite_codes enable row level security;
revoke all on invite_codes from public, anon, authenticated;

-- One row per account that typed a code (friend_id is unique: one code per account).
create table if not exists invite_redemptions (
  id                 uuid primary key default gen_random_uuid(),
  inviter_id         uuid not null references profiles(id) on delete cascade,
  friend_id          uuid not null unique references profiles(id) on delete cascade,
  code               text not null,
  device_hash        text,
  discount_ok        boolean not null default true,        -- false: this account gets no discount (see flags)
  flags              text[] not null default '{}',
  status             text not null default 'waiting'
                     check (status in ('waiting', 'discounted', 'rewarded', 'no_reward', 'reversed', 'no_discount')),
  lesson_id          uuid references lessons(id) on delete set null,   -- the discounted lesson
  discount           numeric(14,6),
  reward             numeric(14,6),
  rewarded_at        timestamptz,
  reversed_at        timestamptz,
  created_at         timestamptz not null default now()
);
create index if not exists invite_redemptions_inviter on invite_redemptions (inviter_id, rewarded_at);
create index if not exists invite_redemptions_lesson on invite_redemptions (lesson_id);
alter table invite_redemptions enable row level security;
revoke all on invite_redemptions from public, anon, authenticated;

-- The phones an account used (a hash of the phone's id; the id itself is never stored).
create table if not exists account_devices (
  user_id     uuid not null references profiles(id) on delete cascade,
  device_hash text not null,
  first_seen  timestamptz not null default now(),
  last_seen   timestamptz not null default now(),
  primary key (user_id, device_hash)
);
create index if not exists account_devices_hash on account_devices (device_hash);
alter table account_devices enable row level security;
revoke all on account_devices from public, anon, authenticated;

-- What the student did not pay because of the invite (0 = no discount). Price and commission stay full.
alter table lessons add column if not exists invite_discount numeric(14,6) not null default 0;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Phone id (sign-up and every sign-in)
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function device_hash_of(p_device text) returns text
language sql immutable set search_path = public, extensions as $$
  select case when p_device is null or char_length(btrim(p_device)) < 8 or char_length(p_device) > 200 then null
              else encode(digest('dars-device:' || btrim(p_device), 'sha256'), 'hex') end;
$$;
revoke execute on function device_hash_of(text) from public, anon, authenticated;

create or replace function note_device(p_device text) returns void
language plpgsql volatile security definer set search_path = public as $$
declare h text := device_hash_of(p_device);
begin
  if auth.uid() is null or h is null then return; end if;
  insert into account_devices (user_id, device_hash) values (auth.uid(), h)
  on conflict (user_id, device_hash) do update set last_seen = now();
end $$;
revoke execute on function note_device(text) from public, anon;
grant execute on function note_device(text) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. The code, the discount and the reward
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function invite_code_of(p_user uuid) returns text
language plpgsql volatile security definer set search_path = public, extensions as $$
declare c text; abc text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin
  select code into c from invite_codes where user_id = p_user;
  if c is not null then return c; end if;
  for tries in 1..50 loop
    c := '';
    for i in 1..6 loop c := c || substr(abc, 1 + (get_byte(gen_random_bytes(1), 0) % 32), 1); end loop;
    begin
      insert into invite_codes (user_id, code) values (p_user, c);
      return c;
    exception when unique_violation then
      select code into c from invite_codes where user_id = p_user;   -- made at the same moment by another call
      if c is not null then return c; end if;
    end;
  end loop;
  raise exception 'Could not make an invite code, try again';
end $$;
revoke execute on function invite_code_of(uuid) from public, anon, authenticated;

-- What was paid for a lesson (balance used + paid payments), the same sum as refund_lesson_internal.
create or replace function lesson_paid_amount(p_lesson uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select -sum(amount) from wallet_transactions where lesson_id = p_lesson and kind = 'booking'), 0)
       + coalesce((select sum(amount) from payments where lesson_id = p_lesson and status = 'paid'), 0);
$$;
revoke execute on function lesson_paid_amount(uuid) from public, anon, authenticated;

-- The discount this student gets on a new single lesson of p_price (0 = none). Only the first lesson:
-- none once a lesson was delivered, missed or disputed, and only one discounted booking at a time. A discounted
-- booking that was cancelled with its money returned (or never paid) frees the discount again; one cancelled late
-- (paid, not refunded) uses it up.
create or replace function invite_discount_for(p_student uuid, p_price numeric) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare s jsonb := invite_settings(); r invite_redemptions%rowtype; d numeric;
begin
  if not (s->>'enabled')::boolean or coalesce(p_price, 0) <= 0 then return 0; end if;
  select * into r from invite_redemptions where friend_id = p_student;
  if r.id is null or not r.discount_ok then return 0; end if;
  if exists (select 1 from lessons where student_id = p_student and status in ('delivered', 'no_show', 'disputed')) then return 0; end if;
  if exists (select 1 from lessons l where l.student_id = p_student and l.invite_discount > 0
             and (l.status <> 'cancelled'
                  or (lesson_paid_amount(l.id) > 0
                      and not exists (select 1 from wallet_transactions w where w.lesson_id = l.id and w.kind = 'refund')))) then
    return 0;
  end if;
  d := least(round(p_price * (s->>'pct')::numeric, 6), (s->>'cap_usd')::numeric, p_price);
  return greatest(d, 0);
end $$;
revoke execute on function invite_discount_for(uuid, numeric) from public, anon, authenticated;

-- The app's Invite box (students) and the discount waiting for a friend (anyone who typed a code).
create or replace function my_invite() returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare u uuid := auth.uid(); s jsonb := invite_settings(); rl user_role; code text; mstart timestamptz; out jsonb;
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select role into rl from profiles where id = u;
  mstart := (date_trunc('month', now() at time zone 'Asia/Damascus')) at time zone 'Asia/Damascus';
  out := jsonb_build_object('enabled', (s->>'enabled')::boolean, 'pct', s->'pct', 'max_syp', s->'max_syp',
                            'cap_usd', s->'cap_usd', 'monthly_cap', s->'cap');
  if rl = 'student' and (s->>'enabled')::boolean then
    code := invite_code_of(u);
    out := out || jsonb_build_object(
      'code', code,
      'invited', (select count(*) from invite_redemptions where inviter_id = u),
      'rewarded_this_month', (select count(*) from invite_redemptions where inviter_id = u and status = 'rewarded' and rewarded_at >= mstart),
      'rewards_total', (select coalesce(sum(reward), 0) from invite_redemptions where inviter_id = u and status = 'rewarded'));
  end if;
  -- as a friend: the discount still waiting for the first lesson (amount computed at booking)
  if invite_discount_for(u, 1e9) > 0 then
    out := out || jsonb_build_object('my_discount', jsonb_build_object('pct', s->'pct', 'cap_usd', s->'cap_usd'));
  end if;
  return out;
end $$;
revoke execute on function my_invite() from public, anon;
grant execute on function my_invite() to authenticated;

-- The friend types the code once, at sign-up. A phone that already has another Dars account gets no discount.
create or replace function redeem_invite_code(p_code text, p_device text default null) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  u uuid := auth.uid(); s jsonb := invite_settings(); me profiles%rowtype; inv profiles%rowtype;
  c text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  h text := device_hash_of(p_device); fl text[] := '{}'; ok boolean := true;
begin
  if u is null or not is_active_user() then raise exception 'Sign in first' using errcode = '42501'; end if;
  select * into me from profiles where id = u;
  if me.role not in ('student', 'parent') then raise exception 'Invite codes are for students and parents'; end if;
  if not (s->>'enabled')::boolean then raise exception 'Invite codes are switched off right now'; end if;
  perform pg_advisory_xact_lock(hashtext('invite:' || u::text));
  if exists (select 1 from invite_redemptions where friend_id = u) then raise exception 'You already used an invite code'; end if;
  if me.created_at < now() - interval '7 days'
     or exists (select 1 from lessons where student_id = u and status <> 'cancelled')
     or exists (select 1 from packages where student_id = u and status <> 'cancelled') then
    raise exception 'An invite code can only be added to a new account';
  end if;
  select p.* into inv from invite_codes ic join profiles p on p.id = ic.user_id where ic.code = c;
  if inv.id is null or inv.status <> 'active' or inv.role <> 'student' then raise exception 'This invite code is not valid'; end if;
  if inv.id = u then raise exception 'This is your own invite code'; end if;

  if h is null then
    fl := fl || 'no_phone_id'::text;
  else
    perform note_device(p_device);
    if exists (select 1 from account_devices where device_hash = h and user_id = inv.id) then
      fl := fl || 'inviter_phone'::text; ok := false;       -- the inviter's own phone
    elsif exists (select 1 from account_devices where device_hash = h and user_id <> u) then
      fl := fl || 'second_account'::text; ok := false;      -- this phone already has another account
    end if;
  end if;

  insert into invite_redemptions (inviter_id, friend_id, code, device_hash, discount_ok, flags, status)
  values (inv.id, u, c, h, ok, fl, case when ok then 'waiting' else 'no_discount' end);
  perform audit('invite_redeemed', u::text, jsonb_build_object('inviter', inv.id, 'flags', fl));
  return jsonb_build_object('ok', true, 'discount', ok, 'reason', case when ok then null else 'phone' end,
                            'pct', s->'pct', 'cap_usd', s->'cap_usd');
end $$;
revoke execute on function redeem_invite_code(text, text) from public, anon;
grant execute on function redeem_invite_code(text, text) to authenticated;

-- book_lesson (last changed in week2_retest) + the invite discount. Everything else is as it was; trial lessons
-- and lessons a parent books for a child (book_trial_lesson, book_lesson_for_child) come through here too.
-- Package lessons (book_from_package / buy_package) get no invite discount.
create or replace function book_lesson(
  p_tutor uuid, p_starts_at timestamptz, p_duration int,
  p_subject text default null, p_level text default null,
  p_mode lesson_mode default 'online', p_notes text default null,
  p_use_wallet boolean default true, p_method payment_method default 'card')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u uuid := me();
  lvl text;
  price numeric; comm numeric; use_wallet numeric := 0; due numeric; disc numeric := 0;
  l uuid; pay uuid; st lesson_status; mx int := coalesce(setting_num('max_unpaid_bookings')::int, 2);
begin
  if u = p_tutor then raise exception 'You cannot book yourself'; end if;
  perform pg_advisory_xact_lock(1, hashtext(u::text));            -- my wallet
  perform assert_bookable_tutor(p_tutor);
  perform assert_slot_free(p_tutor, p_starts_at, p_duration);     -- takes the tutor's calendar lock
  if p_mode = 'in_person' and not (select teaches_in_person from tutor_profiles where user_id = p_tutor) then
    raise exception 'This tutor teaches online only';
  end if;
  if p_subject is not null and not exists (select 1 from tutor_subjects where tutor_id = p_tutor and subject_id = p_subject) then
    raise exception 'This tutor does not teach this subject';
  end if;

  lvl   := coalesce(p_level, (select level_id from profiles where id = u), 'high');
  price := round(tutor_price(p_tutor, lvl) * p_duration / 60.0, 2);
  comm  := round(price * commission_for(p_tutor), 2);
  disc  := invite_discount_for(u, price);                         -- 20 Dec: invite code (Dars pays it)
  if p_use_wallet then use_wallet := least(greatest(wallet_balance(u), 0), price - disc); end if;
  due := price - disc - use_wallet;
  if due > 0 and unpaid_bookings_of(u) >= mx then
    raise exception 'You already have % bookings waiting for payment. Pay for them or cancel one before booking again.', mx;
  end if;
  st  := case when due = 0 then 'confirmed' else 'pending_payment' end;

  insert into lessons (student_id, tutor_id, subject_id, level_id, starts_at, duration_min, mode, status, price, commission, notes, invite_discount)
  values (u, p_tutor, p_subject, lvl, p_starts_at, p_duration, p_mode, st, price, comm, p_notes, disc)
  returning id into l;

  if disc > 0 then
    update invite_redemptions set lesson_id = l, discount = disc, status = 'discounted' where friend_id = u;
  end if;
  if use_wallet > 0 then
    insert into wallet_transactions (user_id, amount, kind, lesson_id, note) values (u, -use_wallet, 'booking', l, 'Lesson booking');
  end if;
  if due > 0 then
    insert into payments (user_id, lesson_id, amount, method) values (u, l, due, p_method) returning id into pay;
  else
    perform ensure_conversation(u, p_tutor);
    perform push_notification(p_tutor, 'New lesson booked', 'You have a new lesson. Check Upcoming lessons.', jsonb_build_object('lesson_id', l));
  end if;

  return jsonb_build_object('lesson_id', l, 'status', st, 'price', price, 'wallet_used', use_wallet, 'amount_due', due,
                            'payment_id', pay, 'invite_discount', disc);
end $$;

-- Shared receipts: the same receipt file (same storage eTag) or the same transfer reference on both accounts.
create or replace function invite_shared_receipt(p_a uuid, p_b uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare hit boolean := false;
begin
  select exists (
    select 1 from payments pa join payments pb on pb.user_id = p_b
    where pa.user_id = p_a and pa.provider_ref is not null and char_length(pa.provider_ref) >= 4
      and lower(btrim(pa.provider_ref)) = lower(btrim(pb.provider_ref))) into hit;
  if hit then return true; end if;
  begin
    execute $q$
      select exists (
        select 1
        from payments pa
        join storage.objects oa on oa.bucket_id = split_part(pa.receipt_url, '/', 1)
                               and oa.name = substr(pa.receipt_url, char_length(split_part(pa.receipt_url, '/', 1)) + 2)
        join storage.objects ob on coalesce(ob.metadata->>'eTag', '') = coalesce(oa.metadata->>'eTag', '-')
        join payments pb on pb.user_id = $2 and pb.receipt_url = ob.bucket_id || '/' || ob.name
        where pa.user_id = $1 and pa.receipt_url is not null and coalesce(oa.metadata->>'eTag', '') <> '')$q$
      into hit using p_a, p_b;
  exception when undefined_column or undefined_table then hit := false;   -- no file details: references only
  end;
  return coalesce(hit, false);
end $$;
revoke execute on function invite_shared_receipt(uuid, uuid) from public, anon, authenticated;

-- After the friend's discounted lesson is delivered: the inviter's reward (once), unless a limit stops it.
create or replace function invite_reward_internal(p_lesson uuid) returns numeric
language plpgsql volatile security definer set search_path = public as $$
declare
  r invite_redemptions%rowtype; l lessons%rowtype; fl text[] := '{}'; s jsonb := invite_settings();
  mstart timestamptz := (date_trunc('month', now() at time zone 'Asia/Damascus')) at time zone 'Asia/Damascus';
  amt numeric;
begin
  select * into l from lessons where id = p_lesson;
  select * into r from invite_redemptions where lesson_id = p_lesson and friend_id = l.student_id for update;
  if r.id is null or r.status not in ('discounted') or l.status <> 'delivered' then return 0; end if;
  perform pg_advisory_xact_lock(hashtext('invite-reward:' || r.inviter_id::text));

  if lesson_paid_amount(l.id) <= 0
     or exists (select 1 from payments where lesson_id = l.id and status in ('pending', 'under_review')) then
    fl := fl || 'not_paid'::text;
  end if;
  if exists (select 1 from account_devices a join account_devices b on b.device_hash = a.device_hash
             where a.user_id = r.friend_id and b.user_id = r.inviter_id) then
    fl := fl || 'shared_phone'::text;
  end if;
  if invite_shared_receipt(r.friend_id, r.inviter_id) then fl := fl || 'shared_receipt'::text; end if;
  if (select status from profiles where id = r.inviter_id) <> 'active' then fl := fl || 'inviter_inactive'::text; end if;
  if (select count(*) from invite_redemptions where inviter_id = r.inviter_id and status = 'rewarded' and rewarded_at >= mstart)
     >= (s->>'cap')::int then
    fl := fl || 'monthly_cap'::text;
  end if;

  if cardinality(fl) > 0 then
    update invite_redemptions set status = 'no_reward', flags = (select array_agg(distinct x) from unnest(flags || fl) x)
    where id = r.id;
    return 0;
  end if;

  amt := coalesce(r.discount, l.invite_discount);
  insert into wallet_transactions (user_id, amount, kind, note)
  values (r.inviter_id, amt, 'referral', 'Invite reward: a friend you invited took their first lesson');
  update invite_redemptions set status = 'rewarded', reward = amt, rewarded_at = now() where id = r.id;
  perform push_notification(r.inviter_id, 'Invite reward',
    money_text(amt, false) || ' was added to your Dars balance: a friend you invited took their first lesson.',
    jsonb_build_object('type', 'invite_reward', 'wallet', true, 'title_ar', 'مكافأة دعوة',
      'body_ar', 'أُضيف ' || money_text(amt, true) || ' إلى رصيدك في درس: صديق دعوته أخذ درسه الأول.'));
  return amt;
end $$;
revoke execute on function invite_reward_internal(uuid) from public, anon, authenticated;

-- A rewarded lesson that is refunded later (first-lesson refund, refund by Dars): the reward is taken back.
create or replace function invite_reverse_internal(p_lesson uuid) returns void
language plpgsql volatile security definer set search_path = public as $$
declare r invite_redemptions%rowtype;
begin
  select * into r from invite_redemptions where lesson_id = p_lesson for update;
  if r.id is null then return; end if;
  if r.status = 'rewarded' and coalesce(r.reward, 0) > 0 then
    insert into wallet_transactions (user_id, amount, kind, note)
    values (r.inviter_id, -r.reward, 'referral', 'Invite reward taken back: the friend''s lesson was refunded');
    update invite_redemptions set status = 'reversed', reversed_at = now() where id = r.id;
  elsif r.status in ('discounted', 'no_reward') then
    update invite_redemptions set status = 'reversed', reversed_at = now() where id = r.id;
  end if;
end $$;
revoke execute on function invite_reverse_internal(uuid) from public, anon, authenticated;

create or replace function lessons_invite_status() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.invite_discount <= 0 then return null; end if;
  if new.status = 'delivered' and old.status is distinct from 'delivered' then
    perform invite_reward_internal(new.id);
  elsif new.status = 'cancelled' and old.status = 'delivered' then
    perform invite_reverse_internal(new.id);
  elsif new.status = 'cancelled' and old.status in ('pending_payment', 'confirmed') then
    -- cancelled before the lesson: money returned (or never paid) → the discount waits for the next booking;
    -- cancelled late (paid, not refunded) → the discount is used and there is no reward
    update invite_redemptions
       set status = case when lesson_paid_amount(new.id) > 0
                          and not exists (select 1 from wallet_transactions where lesson_id = new.id and kind = 'refund')
                         then 'no_reward' else 'waiting' end,
           flags = case when lesson_paid_amount(new.id) > 0
                          and not exists (select 1 from wallet_transactions where lesson_id = new.id and kind = 'refund')
                        then (select array_agg(distinct x) from unnest(flags || '{cancelled_late}'::text[]) x) else flags end
     where lesson_id = new.id and status = 'discounted';
  end if;
  return null;
end $$;
revoke execute on function lessons_invite_status() from public, anon, authenticated;
drop trigger if exists lessons_invite_status on lessons;
create trigger lessons_invite_status after update of status on lessons
  for each row execute function lessons_invite_status();

-- Admin → Invites: every code used, with what happened and why.
create or replace function admin_invite_redemptions() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_admin();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id, 'created_at', r.created_at, 'code', r.code, 'status', r.status, 'flags', to_jsonb(r.flags),
      'discount_ok', r.discount_ok, 'discount', r.discount, 'reward', r.reward, 'rewarded_at', r.rewarded_at,
      'inviter_id', r.inviter_id, 'inviter_name', pi.full_name, 'inviter_phone', coalesce(pi.phone, pi.email),
      'friend_id', r.friend_id, 'friend_name', pf.full_name, 'friend_phone', coalesce(pf.phone, pf.email),
      'lesson_number', l.number, 'lesson_status', l.status,
      'same_phone_accounts', (select count(distinct d2.user_id) from account_devices d1
                              join account_devices d2 on d2.device_hash = d1.device_hash and d2.user_id <> d1.user_id
                              where d1.user_id = r.friend_id))
      order by r.created_at desc)
    from (select * from invite_redemptions order by created_at desc limit 1000) r
    join profiles pi on pi.id = r.inviter_id
    join profiles pf on pf.id = r.friend_id
    left join lessons l on l.id = r.lesson_id), '[]'::jsonb);
end $$;
revoke execute on function admin_invite_redemptions() from public, anon;
grant execute on function admin_invite_redemptions() to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Weekly parent report
-- ─────────────────────────────────────────────────────────────────────────────
alter table notification_prefs add column if not exists weekly_report boolean not null default true;

create table if not exists weekly_reports (
  id         uuid primary key default gen_random_uuid(),
  parent_id  uuid not null references profiles(id) on delete cascade,
  week_end   date not null,                    -- the Friday (Damascus date) the report was made
  data       jsonb not null,
  read_at    timestamptz,
  created_at timestamptz not null default now(),
  unique (parent_id, week_end)
);
create index if not exists weekly_reports_parent on weekly_reports (parent_id, week_end desc);
alter table weekly_reports enable row level security;
revoke all on weekly_reports from public, anon, authenticated;

-- The report's content for one parent: one entry per child (linked student account or a child the parent books for).
create or replace function weekly_report_data(p_parent uuid, p_now timestamptz default now()) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare kids jsonb := '[]'; k record; past jsonb; nxt jsonb; hw jsonb; n_past int; n_att int;
begin
  for k in
    select pl.student_id as student, null::uuid as child, p.full_name as name
    from parent_links pl join profiles p on p.id = pl.student_id
    where pl.parent_id = p_parent and pl.status = 'approved' and p.status <> 'deleted'
    union all
    select p_parent, c.id, c.full_name from child_profiles c where c.parent_id = p_parent
    order by 3
  loop
    select coalesce(jsonb_agg(jsonb_build_object(
             'number', l.number, 'starts_at', l.starts_at, 'minutes', l.duration_min, 'status', l.status,
             'subject_ar', s.name_ar, 'subject_en', s.name_en, 'tutor', t.full_name,
             'attended', case when l.status in ('delivered', 'no_show') or l.starts_at + make_interval(mins => l.duration_min) < p_now
                              then student_attended(l.id) end,
             'summary', nullif(left(coalesce(l.summary, ''), 600), ''))
             order by l.starts_at), '[]'),
           count(*), count(*) filter (where student_attended(l.id))
      into past, n_past, n_att
    from lessons l left join subjects s on s.id = l.subject_id join profiles t on t.id = l.tutor_id
    where l.student_id = k.student and l.child_id is not distinct from k.child
      and l.status in ('confirmed', 'delivered', 'no_show', 'disputed')
      and l.starts_at >= p_now - interval '7 days' and l.starts_at < p_now;

    select coalesce(jsonb_agg(jsonb_build_object(
             'number', l.number, 'starts_at', l.starts_at, 'minutes', l.duration_min,
             'subject_ar', s.name_ar, 'subject_en', s.name_en, 'tutor', t.full_name) order by l.starts_at), '[]')
      into nxt
    from lessons l left join subjects s on s.id = l.subject_id join profiles t on t.id = l.tutor_id
    where l.student_id = k.student and l.child_id is not distinct from k.child
      and l.status = 'confirmed' and l.starts_at >= p_now and l.starts_at < p_now + interval '7 days';

    select coalesce(jsonb_agg(jsonb_build_object(
             'title', h.title, 'due_at', h.due_at, 'tutor', t.full_name,
             'status', case when h.reviewed_at is not null then 'reviewed'
                            when h.answered_at is not null then 'answered'
                            when h.due_at is not null and h.due_at < p_now then 'late'
                            else 'waiting' end) order by coalesce(h.due_at, h.created_at)), '[]')
      into hw
    from homework h join profiles t on t.id = h.tutor_id
    where h.cancelled_at is null
      and (case when k.child is null then h.student_id = k.student
                else h.lesson_id in (select id from lessons where student_id = k.student and child_id = k.child) end)
      and (h.created_at >= p_now - interval '7 days'
           or (h.due_at >= p_now - interval '7 days' and h.due_at < p_now + interval '7 days')
           or (h.answered_at >= p_now - interval '7 days') or (h.reviewed_at >= p_now - interval '7 days'));

    if jsonb_array_length(past) + jsonb_array_length(nxt) + jsonb_array_length(hw) > 0 then
      kids := kids || jsonb_build_array(jsonb_build_object('name', k.name, 'student_id', k.student, 'child_id', k.child,
        'past', past, 'next', nxt, 'homework', hw, 'lessons_done', n_past, 'attended', n_att));
    end if;
  end loop;
  return jsonb_build_object('from', p_now - interval '7 days', 'to', p_now + interval '7 days', 'children', kids);
end $$;
revoke execute on function weekly_report_data(uuid, timestamptz) from public, anon, authenticated;

-- Fridays 18:00 Damascus (pg_cron). One report per parent per Friday (a second run that day adds nothing).
-- A parent with nothing to report that week (no lessons, no homework) gets no report.
create or replace function build_weekly_parent_reports(p_now timestamptz default now()) returns int
language plpgsql volatile security definer set search_path = public as $$
declare par record; d jsonb; rid uuid; n int := 0; wk date := (p_now at time zone 'Asia/Damascus')::date;
        lessons_n int; next_n int; who_ar text; who_en text;
begin
  for par in
    select distinct x.parent_id from (
      select parent_id from parent_links where status = 'approved' and parent_id is not null
      union select parent_id from child_profiles
    ) x
    join profiles p on p.id = x.parent_id and p.status = 'active'
    left join notification_prefs np on np.user_id = x.parent_id
    where coalesce(np.weekly_report, true)
  loop
    d := weekly_report_data(par.parent_id, p_now);
    if jsonb_array_length(d->'children') = 0 then continue; end if;
    insert into weekly_reports (parent_id, week_end, data) values (par.parent_id, wk, d)
    on conflict (parent_id, week_end) do nothing returning id into rid;
    if rid is null then continue; end if;
    select coalesce(sum(jsonb_array_length(c->'past')), 0), coalesce(sum(jsonb_array_length(c->'next')), 0),
           string_agg(c->>'name', '، '), string_agg(c->>'name', ', ')
      into lessons_n, next_n, who_ar, who_en
    from jsonb_array_elements(d->'children') c;
    perform push_notification(par.parent_id, 'Weekly report',
      'Your week on Dars (' || who_en || '): ' || lessons_n || ' lesson(s) in the last 7 days, ' || next_n || ' coming. Tap to read the report.',
      jsonb_build_object('type', 'weekly_report', 'report_id', rid, 'title_ar', 'التقرير الأسبوعي',
        'body_ar', 'أسبوعكم في درس (' || who_ar || '): ' || lessons_n || ' درس في آخر 7 أيام، و' || next_n || ' قادم. اضغط لقراءة التقرير.'));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function build_weekly_parent_reports(timestamptz) from public, anon, authenticated;

create or replace function my_weekly_reports(p_limit int default 12) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'week_end', week_end, 'created_at', created_at, 'read', read_at is not null,
           'children', (select coalesce(jsonb_agg(c->>'name'), '[]') from jsonb_array_elements(data->'children') c))
         order by week_end desc), '[]')
  from (select * from weekly_reports where parent_id = auth.uid() order by week_end desc limit least(greatest(coalesce(p_limit, 12), 1), 52)) r;
$$;
revoke execute on function my_weekly_reports(int) from public, anon;
grant execute on function my_weekly_reports(int) to authenticated;

create or replace function weekly_report(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare r weekly_reports%rowtype;
begin
  select * into r from weekly_reports where id = p_id and parent_id = auth.uid();
  if r.id is null then raise exception 'Report not found'; end if;
  if r.read_at is null then update weekly_reports set read_at = now() where id = r.id; end if;
  return jsonb_build_object('id', r.id, 'week_end', r.week_end, 'created_at', r.created_at) || r.data;
end $$;
revoke execute on function weekly_report(uuid) from public, anon;
grant execute on function weekly_report(uuid) to authenticated;

-- The parent's "Weekly report" switch (separate from my_notification_prefs, whose result older builds read).
create or replace function my_weekly_report_pref() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select weekly_report from notification_prefs where user_id = auth.uid()), true);
$$;
revoke execute on function my_weekly_report_pref() from public, anon;
grant execute on function my_weekly_report_pref() to authenticated;

create or replace function set_weekly_report_pref(p_on boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if auth.uid() is null or not is_active_user() then raise exception 'Not allowed' using errcode = '42501'; end if;
  insert into notification_prefs (user_id, weekly_report, updated_at) values (auth.uid(), coalesce(p_on, true), now())
  on conflict (user_id) do update set weekly_report = coalesce(p_on, true), updated_at = now();
end $$;
revoke execute on function set_weekly_report_pref(boolean) from public, anon;
grant execute on function set_weekly_report_pref(boolean) to authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    -- Fridays 18:00 Damascus (15:00 UTC); the same name again just updates the job
    perform cron.schedule('dars-weekly-parent-report', '0 15 * * 5', 'select public.build_weekly_parent_reports()');
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. Arabic for the new messages (Round H1)
-- ─────────────────────────────────────────────────────────────────────────────
insert into server_texts (id, pattern, ar) values
  (2401, 'Invite codes are for students and parents', 'رموز الدعوة للطلاب وأولياء الأمور'),
  (2402, 'Invite codes are switched off right now', 'رموز الدعوة متوقفة حالياً'),
  (2403, 'You already used an invite code', 'استخدمت رمز دعوة من قبل'),
  (2404, 'An invite code can only be added to a new account', 'يمكن إضافة رمز الدعوة لحساب جديد فقط'),
  (2405, 'This invite code is not valid', 'رمز الدعوة غير صحيح'),
  (2406, 'This is your own invite code', 'هذا رمز الدعوة الخاص بك'),
  (2407, 'Could not make an invite code, try again', 'تعذّر إنشاء رمز الدعوة، حاول مرة أخرى'),
  (2408, 'Report not found', 'التقرير غير موجود'),
  (2409, 'Invite reward', 'مكافأة دعوة'),
  (2410, 'Weekly report', 'التقرير الأسبوعي')
on conflict (id) do update set pattern = excluded.pattern, ar = excluded.ar;
