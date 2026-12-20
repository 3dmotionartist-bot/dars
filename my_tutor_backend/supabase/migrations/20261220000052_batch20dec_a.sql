-- 20 Dec 2026, batch "20 Dec" part A (items 1-6), asked for by the owner on 20 Dec.
-- Safe to run more than once. Deletes no data. Run it in the Supabase SQL editor BEFORE merging the PR.
-- Older app builds keep working: no table, column or function an older build uses changes its name, inputs or
-- result columns.
--
-- 3. One weekly report per parent, also once e-mail is on
--    * the old batch 4 job dars-weekly-parent-summary (e-mail only, Fridays 15:00 UTC) is removed from pg_cron and
--      its function queue_weekly_parent_summaries() now does nothing (returns 0), so it can never send a second
--      report, even if it is scheduled again by hand;
--    * the new Friday job dars-weekly-parent-report (build_weekly_parent_reports) is the only one: it saves the
--      report once per parent per Friday, sends the in-app notice + push (switch "Weekly report") and, when e-mail
--      is on, the same report by e-mail (switch "Weekly e-mail"), from the same saved report. A second run on the
--      same Friday sends nothing (neither push nor e-mail).
-- 4. Admin "Today" page: admin_today(p_hours) gives the numbers of the last 24 hours and short lists (read only):
--    payments waiting, refused / expired booking requests, failed and missed calls, crash reports, contact-filter
--    flags, user reports, live help waiting and invite-code flags.
--    Failed calls are the call-connection failures the app reports from this version on (app_errors, context
--    'call'); missed calls are the "missed call" notices the server already writes.
-- (Items 1, 2, 5 and 6 need no database change.)

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Weekly report: one job, push + e-mail
-- ─────────────────────────────────────────────────────────────────────────────
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    -- (plain SQL inside execute, so this file also runs where pg_cron is missing)
    execute 'select cron.unschedule(jobid) from cron.job where jobname = ''dars-weekly-parent-summary''';
  end if;
end $$;

-- Kept (an older job or a person may still call it) but it sends nothing: build_weekly_parent_reports sends the
-- weekly report, by push and e-mail, once.
create or replace function queue_weekly_parent_summaries() returns int
language sql volatile security definer set search_path = public as $$
  select 0
$$;
revoke execute on function queue_weekly_parent_summaries() from public, anon, authenticated;

-- The e-mail text of a saved weekly report (Arabic, then English; Damascus time).
create or replace function weekly_report_email_text(p_data jsonb) returns text
language plpgsql immutable set search_path = public as $$
declare c jsonb; x jsonb; ar text := ''; en text := ''; t text;
begin
  for c in select * from jsonb_array_elements(coalesce(p_data->'children', '[]')) loop
    ar := ar || E'\n' || (c->>'name') || ':' || E'\n';
    en := en || E'\n' || (c->>'name') || ':' || E'\n';
    for x in select * from jsonb_array_elements(coalesce(c->'past', '[]')) loop
      t := to_char((x->>'starts_at')::timestamptz at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI');
      ar := ar || '• ' || coalesce(x->>'subject_ar', '') || ' — ' || t || ' — ' || coalesce(x->>'tutor', '')
        || case x->>'attended' when 'true' then ' (حضر)' when 'false' then ' (لم يحضر)' else '' end
        || case when x->>'summary' is not null then E'\n  ملخص المعلّم: ' || left(x->>'summary', 300) else '' end || E'\n';
      en := en || '• ' || coalesce(x->>'subject_en', '') || ' — ' || t || ' — ' || coalesce(x->>'tutor', '')
        || case x->>'attended' when 'true' then ' (attended)' when 'false' then ' (absent)' else '' end
        || case when x->>'summary' is not null then E'\n  Tutor''s summary: ' || left(x->>'summary', 300) else '' end || E'\n';
    end loop;
    for x in select * from jsonb_array_elements(coalesce(c->'next', '[]')) loop
      t := to_char((x->>'starts_at')::timestamptz at time zone 'Asia/Damascus', 'YYYY-MM-DD HH24:MI');
      ar := ar || '• ' || coalesce(x->>'subject_ar', '') || ' — ' || t || ' (قادم)' || E'\n';
      en := en || '• ' || coalesce(x->>'subject_en', '') || ' — ' || t || ' (coming)' || E'\n';
    end loop;
    if jsonb_array_length(coalesce(c->'homework', '[]')) > 0 then
      ar := ar || 'الواجبات: ' || jsonb_array_length(c->'homework') || E'\n';
      en := en || 'Homework: ' || jsonb_array_length(c->'homework') || E'\n';
    end if;
  end loop;
  return 'تقرير الأسبوع في درس (بتوقيت دمشق):' || E'\n' || ar || E'\n'
      || 'Your week on Dars (Damascus time):' || E'\n' || en;
end $$;
revoke execute on function weekly_report_email_text(jsonb) from public, anon, authenticated;

-- Fridays 18:00 Damascus (pg_cron). One report per parent per Friday: saved once, then sent by push (switch
-- "Weekly report") and by e-mail (switch "Weekly e-mail", only while e-mail is on). A second run that day adds
-- nothing. A parent with nothing to report that week (no lessons, no homework) gets no report.
create or replace function build_weekly_parent_reports(p_now timestamptz default now()) returns int
language plpgsql volatile security definer set search_path = public as $$
declare par record; d jsonb; rid uuid; n int := 0; wk date := (p_now at time zone 'Asia/Damascus')::date;
        lessons_n int; next_n int; who_ar text; who_en text; mail_on boolean := emails_on(); sent boolean;
begin
  for par in
    select distinct x.parent_id, coalesce(np.weekly_report, true) as push_on,
           mail_on and coalesce(np.email_weekly, true) as mail_want
    from (
      select parent_id from parent_links where status = 'approved' and parent_id is not null
      union select parent_id from child_profiles
    ) x
    join profiles p on p.id = x.parent_id and p.status = 'active'
    left join notification_prefs np on np.user_id = x.parent_id
    where coalesce(np.weekly_report, true) or (mail_on and coalesce(np.email_weekly, true))
  loop
    d := weekly_report_data(par.parent_id, p_now);
    if jsonb_array_length(d->'children') = 0 then continue; end if;
    rid := null;
    insert into weekly_reports (parent_id, week_end, data) values (par.parent_id, wk, d)
    on conflict (parent_id, week_end) do nothing returning id into rid;
    if rid is null then continue; end if; -- already sent this Friday
    sent := false;
    if par.push_on then
      select coalesce(sum(jsonb_array_length(c->'past')), 0), coalesce(sum(jsonb_array_length(c->'next')), 0),
             string_agg(c->>'name', '، '), string_agg(c->>'name', ', ')
        into lessons_n, next_n, who_ar, who_en
      from jsonb_array_elements(d->'children') c;
      perform push_notification(par.parent_id, 'Weekly report',
        'Your week on Dars (' || who_en || '): ' || lessons_n || ' lesson(s) in the last 7 days, ' || next_n || ' coming. Tap to read the report.',
        jsonb_build_object('type', 'weekly_report', 'report_id', rid, 'title_ar', 'التقرير الأسبوعي',
          'body_ar', 'أسبوعكم في درس (' || who_ar || '): ' || lessons_n || ' درس في آخر 7 أيام، و' || next_n || ' قادم. اضغط لقراءة التقرير.'));
      sent := true;
    end if;
    if par.mail_want and queue_email(par.parent_id, 'weekly', 'تقرير الأسبوع في درس | Your week on Dars', weekly_report_email_text(d)) then
      sent := true;
    end if;
    if sent then n := n + 1; end if;
  end loop;
  return n;
end $$;
revoke execute on function build_weekly_parent_reports(timestamptz) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    -- the same name again only updates the job
    perform cron.schedule('dars-weekly-parent-report', '0 15 * * 5', 'select public.build_weekly_parent_reports()');
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. Admin "Today"
-- ─────────────────────────────────────────────────────────────────────────────
create index if not exists app_errors_created_at on app_errors (created_at desc);
create index if not exists notifications_title_created on notifications (title, created_at desc);

create or replace function admin_today(p_hours int default 24) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare since timestamptz := now() - make_interval(hours => least(greatest(coalesce(p_hours, 24), 1), 168)); res jsonb;
begin
  perform require_admin();
  with
  pay as (
    select py.id, py.created_at, py.amount, py.method::text as method, py.status::text as status, p.full_name as who
    from payments py join profiles p on p.id = py.user_id
    where py.status in ('pending', 'under_review')
  ),
  bk as (
    select l.id, l.number, n.created_at as at, case n.title when 'Booking declined' then 'refused' else 'expired' end as kind,
           s.full_name as student, t.full_name as tutor, l.cancel_reason as reason
    from notifications n
    join lessons l on l.id = (n.data->>'lesson_id')::uuid and n.user_id = l.student_id
    join profiles s on s.id = l.student_id join profiles t on t.id = l.tutor_id
    where n.title in ('Booking declined', 'Booking request expired') and n.created_at >= since
  ),
  calls as (
    select e.created_at as at, 'failed' as kind, coalesce(p.full_name, '') as who, left(e.message, 200) as detail,
           e.platform, e.build
    from app_errors e left join profiles p on p.id = e.user_id
    where e.context = 'call' and e.created_at >= since
    union all
    select n.created_at, 'missed', p.full_name, 'from ' || n.body, null, null
    from notifications n join profiles p on p.id = n.user_id
    where n.title = 'Missed call' and n.data->>'type' = 'missed_call' and n.created_at >= since
  ),
  crash as (
    select e.id, e.created_at as at, e.build, e.platform, left(e.message, 200) as message, coalesce(p.full_name, '') as who
    from app_errors e left join profiles p on p.id = e.user_id
    where coalesce(e.context, '') <> 'call' and e.created_at >= since
  ),
  fl as (
    select f.id, f.created_at as at, f.kind, coalesce(p.full_name, '') as sender, left(f.excerpt, 160) as excerpt, f.status
    from message_flags f left join profiles p on p.id = f.sender_id
    where f.created_at >= since
  ),
  rep as (
    select r.id, r.created_at as at, r.target_type, left(r.reason, 160) as reason, r.status::text as status, p.full_name as reporter
    from reports r join profiles p on p.id = r.reporter_id
    where r.created_at >= since
  ),
  lv as (
    select r.id, r.created_at as at, p.full_name as student, r.subject_id, left(coalesce(r.body, ''), 120) as body
    from live_requests r join profiles p on p.id = r.student_id
    where r.status = 'open' and r.expires_at > now()
  ),
  inv as (
    select i.id, i.created_at as at, a.full_name as inviter, f.full_name as friend, i.flags, i.status
    from invite_redemptions i join profiles a on a.id = i.inviter_id join profiles f on f.id = i.friend_id
    where (cardinality(i.flags) > 0 or not i.discount_ok) and i.created_at >= since
  )
  select jsonb_build_object(
    'since', since, 'hours', extract(epoch from now() - since) / 3600,
    'counts', jsonb_build_object(
      'payments_waiting', (select count(*) from pay),
      'bookings_refused', (select count(*) from bk where kind = 'refused'),
      'bookings_expired', (select count(*) from bk where kind = 'expired'),
      'calls_failed', (select count(*) from calls where kind = 'failed'),
      'calls_missed', (select count(*) from calls where kind = 'missed'),
      'crashes', (select count(*) from crash),
      'contact_flags', (select count(*) from fl),
      'contact_flags_new', (select count(*) from fl where status = 'new'),
      'user_reports', (select count(*) from rep),
      'user_reports_open', (select count(*) from rep where status = 'open'),
      'live_waiting', (select count(*) from lv),
      'invite_flags', (select count(*) from inv)),
    'payments', (select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at), '[]') from (select * from pay order by created_at limit 5) x),
    'bookings', (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from bk order by at desc limit 5) x),
    'calls',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from calls order by at desc limit 5) x),
    'crashes',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from crash order by at desc limit 5) x),
    'flags',    (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from fl order by at desc limit 5) x),
    'reports',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from rep order by at desc limit 5) x),
    'live',     (select coalesce(jsonb_agg(to_jsonb(x) order by x.at), '[]') from (select * from lv order by at limit 5) x),
    'invites',  (select coalesce(jsonb_agg(to_jsonb(x) order by x.at desc), '[]') from (select * from inv order by at desc limit 5) x)
  ) into res;
  return res;
end $$;
revoke execute on function admin_today(int) from public, anon;
grant execute on function admin_today(int) to authenticated;
