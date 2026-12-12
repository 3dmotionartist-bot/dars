-- Batch 3-fix2 (test round 1b, 11 Dec 2026). Safe to run more than once; deletes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Exact pounds: an amount typed in Syrian pounds is kept to a millionth of a dollar (Round I1c), so a top-up
--    asked or confirmed in pounds may have up to 6 decimals in dollars (it had to be whole cents: 10,000 SYP
--    at 150 became $66.67 = 10,001 SYP). The texts of the "Credit added" notice show dollars to the cent.
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function request_top_up(p_amount numeric, p_method payment_method)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  u uuid := me();
  mn numeric := coalesce(setting_num('top_up_min'), 5);
  mx numeric := coalesce(setting_num('top_up_max'), 1000);
  acct text; pay uuid; ref text;
begin
  if p_method::text not in ('sham_cash', 'syriatel_cash', 'mtn_cash', 'bank_transfer') then
    raise exception 'This payment method is not available';
  end if;
  acct := pay_to_account(p_method);
  if acct = '' then raise exception 'This payment method is not available'; end if;
  if p_amount is null or p_amount < mn or p_amount > mx or p_amount <> round(p_amount, 6) then
    raise exception 'The amount must be between % and %', mn, mx;
  end if;
  perform pg_advisory_xact_lock(1, hashtext(u::text));            -- my wallet
  if (select count(*) from payments where user_id = u and purpose = 'top_up' and status in ('pending', 'under_review')) >= 3 then
    raise exception 'You already have 3 top-ups waiting. Finish or wait for those first.';
  end if;
  insert into payments (user_id, amount, method, purpose) values (u, p_amount, p_method, 'top_up') returning id into pay;
  ref := ensure_payment_reference(pay);
  return jsonb_build_object('payment_id', pay, 'reference', ref, 'amount', p_amount, 'method', p_method, 'pay_to', acct);
end $$;

create or replace function confirm_payment(p_payment uuid, p_provider text default null, p_ref text default null, p_amount numeric default null)
returns void language plpgsql security definer set search_path = public as $$
declare pay payments%rowtype; tutor uuid; asked numeric;
  mn numeric := coalesce(setting_num('top_up_min'), 5);
  mx numeric := coalesce(setting_num('top_up_max'), 1000);
begin
  if not (is_service() or is_admin()) then raise exception 'Not allowed' using errcode = '42501'; end if;
  select * into pay from payments where id = p_payment for update;
  if pay.id is null then raise exception 'Payment not found'; end if;
  if pay.status in ('paid', 'refunded') then return; end if;          -- idempotent for retries / double clicks
  perform pg_advisory_xact_lock(1, hashtext(pay.user_id::text));

  if pay.purpose = 'top_up' then
    asked := pay.amount;
    if p_amount is not null and p_amount <> pay.amount then
      if not is_admin() then raise exception 'Not allowed' using errcode = '42501'; end if;
      if p_amount < mn or p_amount > mx or p_amount <> round(p_amount, 6) then
        raise exception 'The amount must be between % and %', mn, mx;
      end if;
      pay.amount := p_amount;
    end if;
    update payments set status = 'paid', paid_at = now(), fail_reason = null, amount = pay.amount,
           requested_amount = case when pay.amount <> asked then asked end,
           provider = coalesce(p_provider, provider), provider_ref = coalesce(p_ref, provider_ref)
     where id = pay.id;
    insert into wallet_transactions (user_id, amount, kind, payment_id, note)
    values (pay.user_id, pay.amount, 'top_up', pay.id, 'Credit top-up ' || coalesce(pay.reference, ''));
    perform push_notification(pay.user_id, 'Credit added',
      round(pay.amount, 2) || ' was added to your Dars credit'
        || case when pay.amount <> asked then ' (the amount we received; you asked for ' || round(asked, 2) || ')' else '' end
        || '. You can book lessons with it now.',
      jsonb_build_object('payment_id', pay.id, 'wallet', true));
    if is_admin() then
      perform audit('confirm_payment', pay.id::text, jsonb_build_object('requested', asked, 'confirmed', pay.amount));
    end if;
    return;
  end if;

  -- Bookings: the amount is fixed by the booking (p_amount is ignored).
  update payments set status = 'paid', paid_at = now(), fail_reason = null, provider = coalesce(p_provider, provider),
         provider_ref = coalesce(p_ref, provider_ref) where id = pay.id;
  if pay.lesson_id is not null then
    update lessons set status = 'confirmed' where id = pay.lesson_id and status = 'pending_payment' returning tutor_id into tutor;
  else
    update packages set status = 'active' where id = pay.package_id and status = 'pending_payment' returning tutor_id into tutor;
  end if;

  if tutor is null then
    -- The booking expired or was cancelled before the money arrived: keep the money in the student's wallet.
    insert into wallet_transactions (user_id, amount, kind, payment_id, lesson_id, package_id, note)
    values (pay.user_id, pay.amount, 'refund', pay.id, pay.lesson_id, pay.package_id, 'Payment received after the booking was cancelled');
    update payments set status = 'refunded' where id = pay.id;
    perform push_notification(pay.user_id, 'Payment added to your wallet',
      'Your booking had already expired, so the amount was added to your Dars wallet. You can use it for a new booking.',
      jsonb_build_object('payment_id', pay.id));
  else
    perform ensure_conversation(pay.user_id, tutor);
    perform push_notification(tutor, 'New booking', 'A student completed payment.', jsonb_build_object('payment_id', pay.id));
    perform push_notification(pay.user_id, 'Payment & booking confirmed', 'Your payment was received.', jsonb_build_object('payment_id', pay.id));
  end if;
  if is_admin() then perform audit('confirm_payment', pay.id::text); end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. One price rule: every screen shows what booking charges — tutor_price() at the person's own study level
--    (their profile level; a visitor's chosen level; else high school). Tutor search returns it as level_price,
--    and tutor_prices() lists a tutor's price for each level, to explain when levels cost differently.
--    Older apps ignore the new column.
-- ─────────────────────────────────────────────────────────────────────────────
drop function if exists search_tutors(text, text, text, numeric, numeric, text, int, int, boolean, boolean, boolean, boolean, text[], text, text);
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
  p_level      text    default null,   -- Batch 3: teaches this study level
  p_curriculum text    default null    -- Batch 3: knows this curriculum
) returns table (
  id uuid, full_name text, avatar_url text, gender text, country text, headline text,
  years_experience int, languages jsonb, teaches_online boolean, teaches_in_person boolean,
  hourly_price numeric, currency text, max_package_discount int, instant_booking boolean,
  cancel_hours int, available_now boolean, rating_avg numeric, rating_count int, hours_taught numeric,
  video_url text, is_new boolean, subject_ids text[], students bigint,
  total_count bigint,
  level_price numeric   -- Batch 3-fix2: the price an hour for the person searching (their level), as booking charges
)
language sql stable security definer set search_path = public as $$
  with q as (
    select nullif(replace(replace(replace(dars_norm(trim(p_query)), '\', '\\'), '%', '\%'), '_', '\_'), '') as q
  ), m as (
    select t.user_id, p.full_name, p.avatar_url, p.gender, p.country, t.headline, t.years_experience, t.languages,
           t.teaches_online, t.teaches_in_person, t.hourly_price, t.currency, t.max_package_discount, t.instant_booking,
           t.cancel_hours, t.available_now and (t.dnd_until is null or t.dnd_until < now()) as available_now,
           t.rating_avg, t.rating_count, round(t.minutes_taught::numeric / 60.0) as hours_taught, t.video_url,
           t.verified_at > now() - interval '30 days' as is_new
    from tutor_profiles t
    join profiles p on p.id = t.user_id
    cross join q
    where t.verification = 'approved' and p.status = 'active'
      and (p_subject is null or p_subject = ''
           or exists (select 1 from tutor_subjects s where s.tutor_id = t.user_id and s.subject_id = p_subject))
      and (p_gender is null or p_gender in ('', 'all') or p.gender = p_gender)
      and (p_price_min is null or t.hourly_price >= p_price_min)
      and (p_price_max is null or t.hourly_price <= p_price_max)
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
             case when p_sort = 'price' then m.hourly_price end asc nulls last,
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
         tutor_price(r.user_id, coalesce((select level_id from profiles where id = auth.uid()),
                                         (select id from study_levels where id = p_level), 'high'))
  from r
  where r.n > greatest(coalesce(p_offset, 0), 0)
    and r.n <= greatest(coalesce(p_offset, 0), 0) + least(greatest(coalesce(p_limit, 30), 1), 50)
  order by r.n
$$;
grant execute on function search_tutors(text, text, text, numeric, numeric, text, int, int, boolean, boolean, boolean, boolean, text[], text, text) to anon, authenticated;

create or replace function tutor_prices(p_tutor uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('level', l.id, 'hourly', tutor_price(p_tutor, l.id)) order by l.sort), '[]'::jsonb)
  from study_levels l
  where exists (select 1 from tutor_profiles where user_id = p_tutor and verification = 'approved')
    and (not exists (select 1 from tutor_level_prices where tutor_id = p_tutor)
         or exists (select 1 from tutor_level_prices where tutor_id = p_tutor and level_id = l.id));
$$;
revoke execute on function tutor_prices(uuid) from public;
grant execute on function tutor_prices(uuid) to anon, authenticated;
