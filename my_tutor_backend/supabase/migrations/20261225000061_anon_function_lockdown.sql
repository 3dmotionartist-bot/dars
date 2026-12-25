-- 25 Dec 2026 (before launch): signed-out visitors (role anon) can no longer run server functions they never need.
--
-- The Supabase security advisor listed 71 SECURITY DEFINER functions in public that anon could EXECUTE. Most were
-- made before the project revoked by default, so they kept Postgres's default "EXECUTE to PUBLIC" plus Supabase's
-- default grant to anon. Admin functions already refuse non-admins (is_admin() check) and the others check
-- auth.uid(), so nothing was open in practice, but a signed-out visitor should not reach them at all.
--
-- Kept for anon (5), because a signed-out visitor really uses them:
--   search_tutors      website tutor list (my_tutor_website/lib/backend.ts) and the app's tutor list at start-up
--   tutor_extras       the app's stats and badges for those cards, loaded right after search_tutors at start-up
--   public_tutor_card  the public tutor page (my_tutor_tutor/index.html)
--   note_signup_refusal  sign-up refused by age (before an account exists; 20 a minute limit, SQL 059)
--   report_app_error   crash reports from the app before sign-in
-- The guest call page (my_tutor_call) calls no database function: only the turn-credentials edge function,
-- which uses the service key.
--
-- Revoked from anon AND from PUBLIC (66 on live; reschedule_lesson exists only on dars-test):
--   signed-in users (authenticated) and edge functions (service_role) keep their own grants, unchanged.
--   19 of them are trigger functions: a trigger runs without an EXECUTE check, so nothing changes for them.
--   Sign-up is not affected: the two auth.users triggers are SECURITY DEFINER and run as the owner.
--
-- Safe to run twice. Old app builds keep working (no function or signature changes).

do $$
declare
  revoke_list text[] := array[
    -- admin (all check is_admin())
    'admin_dashboard_stats(integer)',
    'admin_process_payout(uuid,payout_status,text)',
    'admin_refund_lesson(uuid,text)',
    'admin_release_lesson(uuid,text)',
    'admin_resolve_report(uuid,report_status,text)',
    'admin_set_review_status(uuid,review_status)',
    'admin_set_role(uuid,user_role)',
    'admin_set_setting(text,jsonb)',
    'admin_set_tutor_verification(uuid,verification,text)',
    'admin_set_user_status(uuid,account_status)',
    'admin_update_lead(uuid,lead_status,uuid)',
    'admin_wallet_adjust(uuid,numeric,text)',
    -- payments (admin dashboard and payment-webhook with the service key)
    'confirm_payment(uuid,text,text,numeric)',
    'fail_payment(uuid,text,text)',
    -- signed-in app actions
    'book_from_package(uuid,timestamp with time zone,integer,text,lesson_mode,text)',
    'book_lesson(uuid,timestamp with time zone,integer,text,text,lesson_mode,text,boolean,payment_method)',
    'cancel_lesson(uuid,text)',
    'cancel_live_request(uuid)',
    'create_live_request(text,text,text,text,integer,text)',
    'dispute_lesson(uuid,text)',
    'leave_review(uuid,integer,text)',
    'mark_lesson_delivered(uuid)',
    'report_conversation(uuid,text)',
    'report_student_no_show(uuid)',
    'request_payout(numeric,payout_method,jsonb)',
    'respond_live_request(uuid,boolean,text)',
    'set_lesson_link(uuid,text,text)',
    'start_conversation(uuid)',
    'reschedule_lesson(uuid,timestamp with time zone)',   -- old leftover, only on dars-test
    -- signed-in reads (prices, schedule, premium badges: the app asks only after sign-in)
    'premium_tutor_ids()',
    'price_quote(uuid,text)',
    'tutor_prices(uuid)',
    'tutor_schedule(uuid,timestamp with time zone,timestamp with time zone)',
    -- helpers used inside other functions and in signed-in rules
    'emails_on()',
    'is_active_user()',
    'is_admin()',
    'is_approved_tutor()',
    'me()',
    'my_role()',
    'notification_lesson(jsonb)',
    'owns_live_request(uuid)',
    'package_discount(uuid,integer)',
    'require_admin()',
    'responded_to_live(uuid)',
    'setting_num(text)',
    'tutor_price(uuid,text)',
    'tutor_public_badges(uuid,integer)',
    'tutor_public_stats(uuid)',
    -- trigger functions (never called directly; listed so the advisor is clean)
    'check_lesson_link()',
    'check_review_text()',
    'check_tutor_text()',
    'filter_message()',
    'flag_message()',
    'guard_admin_booking()',
    'guard_chat_call()',
    'guard_contact_text()',
    'guard_message_people()',
    'guard_minor_lesson()',
    'handle_new_user()',
    'lessons_booking_notices()',
    'lessons_need_approval()',
    'notifications_skip_waiting()',
    'notifications_to_email()',
    'refresh_tutor_rating()',
    'reviews_count_lessons()',
    'reviews_refresh_badges()',
    'sync_auth_phone()'
  ];
  keep_list text[] := array[
    'search_tutors(text,text,text,numeric,numeric,text,integer,integer,boolean,boolean,boolean,boolean,text[],text,text)',
    'tutor_extras(uuid[])',
    'public_tutor_card(uuid)',
    'note_signup_refusal(text,text)',
    'report_app_error(text,text,integer,text,text)'
  ];
  s text;
  f regprocedure;
  keep_oids oid[] := '{}';
  left_open text;
begin
  foreach s in array revoke_list loop
    f := to_regprocedure('public.' || s);
    continue when f is null;
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;

  foreach s in array keep_list loop
    f := to_regprocedure('public.' || s);
    continue when f is null;
    keep_oids := keep_oids || f::oid;
    execute format('revoke execute on function %s from public', f);
    execute format('grant execute on function %s to anon, authenticated, service_role', f);
  end loop;

  -- Check: no other SECURITY DEFINER function in public is left open to signed-out visitors.
  select string_agg(p.oid::regprocedure::text, ', ' order by 1) into left_open
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prosecdef
     and has_function_privilege('anon', p.oid, 'EXECUTE')
     and p.oid <> all (keep_oids)
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');  -- extensions' own
  if left_open is not null then
    raise exception 'Still open to signed-out visitors, nothing changed: %', left_open;
  end if;
end $$;
