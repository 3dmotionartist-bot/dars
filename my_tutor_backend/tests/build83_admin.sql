-- Build 83 admin fixes (17 Dec 2026): last change of every setting, packages refund / close, lesson refund preview,
-- the refund notice in Arabic.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'

reset role;
update profiles set status = 'active' where id in (:'tut', :'admin', :'stu');

\echo '--- Build 83 (10.2) the last change of every setting in one call'
create temp table b83_old as select key, value from app_settings where key in ('top_up_min', 'unpaid_hold_hours', 'turn_credential');
select t_as(:'admin'); set role authenticated;
select admin_set_setting('top_up_min', '7');
select admin_set_setting('top_up_min', '5');
select admin_set_setting('unpaid_hold_hours', '6');
select admin_set_setting('turn_credential', '"b83-secret"');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok((select count(*) = count(distinct key) from admin_settings_last_changes()), 'one row per setting');
select t_ok((select value = '5'::jsonb and changed_by = 'Dars Admin' and changed_at > now() - interval '1 minute'
             from admin_settings_last_changes() where key = 'top_up_min'), 'the newest change of a setting, with who and when');
select t_ok((select value = '6'::jsonb from admin_settings_last_changes() where key = 'unpaid_hold_hours'), 'the payment deadline (unpaid_hold_hours) is listed too');
select t_ok((select value is null and changed_by = 'Dars Admin' from admin_settings_last_changes() where key = 'turn_credential'),
  'a secret is never sent back, only who changed it and when');
reset role;
select t_as(:'stu'); set role authenticated;
select t_err('select * from admin_settings_last_changes()', 'Admins only', 'a student cannot read the settings history');
reset role;
select t_ok(not has_function_privilege('anon', 'admin_settings_last_changes()', 'execute'), 'a signed-out caller cannot run it');

\echo '--- Build 83 (3a) close a package and refund its unused part'
reset role;
select set_config('request.jwt.claims', '', false);
insert into packages (student_id, tutor_id, total_hours, used_minutes, price, status)
values (:'stu', :'tut', 4, 0, 91.2, 'active') returning id as pk \gset
insert into wallet_transactions (user_id, amount, kind, package_id, note) values (:'stu', -91.2, 'booking', :'pk', 'b83 test package');
select wallet_balance(:'stu') as bal0 \gset
select t_as(:'admin'); set role authenticated;
select t_ok((select refund_amount = 91.2 and status = 'active' and booked_lessons = 0 and student_name is not null and tutor_name is not null
             from admin_packages(:'stu') where id = :'pk'), 'the admin sees the package, with the full amount that would go back');
reset role;
-- one hour of it was used: a lesson booked from it, still to come
insert into lessons (student_id, tutor_id, package_id, starts_at, duration_min, status, price, commission)
values (:'stu', :'tut', :'pk', date_trunc('hour', now()) + interval '40 days 3 hours', 60, 'confirmed', 22.8, 0) returning id as les \gset
update packages set used_minutes = 60 where id = :'pk';
select t_as(:'admin'); set role authenticated;
select t_ok((select refund_amount = 68.4 and booked_lessons = 1 from admin_packages(:'stu') where id = :'pk'),
  'with one of four hours booked, three quarters would go back');
select t_ok(admin_refund_package(:'pk', 'test package') = 68.4, 'Refund / remove returns the unused part');
reset role;
select t_ok((select status = 'cancelled' and closed_at is not null and closed_refund from packages where id = :'pk'), 'the package is closed');
select t_ok(wallet_balance(:'stu') = :bal0 + 68.4, 'the student''s balance grew by that amount');
select t_ok((select status = 'confirmed' from lessons where id = :'les'), 'the lesson already booked from it stays booked');
select t_ok((select data->>'title_ar' = 'أُغلقت الباقة' and data->>'body_ar' like '%أُعيد الجزء غير المستخدم%' and title = 'Package closed'
             from notifications where user_id = :'stu' and data->>'package_id' = :'pk' order by id desc limit 1),
  'the student is told, in English and in Arabic');
select t_ok((select (data->>'amount')::numeric = 68.4 and actor_id = :'admin' from audit_log where action = 'refund_package' and target = :'pk' order by id desc limit 1),
  'the audit log keeps who closed it and the amount');
select t_as(:'admin'); set role authenticated;
select t_err(format('select admin_refund_package(%L)', :'pk'), 'already closed', 'a closed package cannot be refunded twice');
select t_ok((select (admin_lesson_refund_preview(:'les')->>'amount')::numeric = 22.8 and (admin_lesson_refund_preview(:'les')->>'package_minutes')::int = 0),
  'the refund box of that lesson shows its share in money (the package is closed)');
select admin_refund_lesson(:'les', 'b83 test') as r_les \gset
reset role;
select t_ok(wallet_balance(:'stu') = :bal0 + 91.2, 'refunding that lesson later returns its share too: the whole package is back');
select t_ok((select data->>'title_ar' = 'تم استرداد المبلغ لرصيدك' and data->>'body_ar' = 'أُعيد مبلغ الدرس إلى رصيدك.'
             from notifications where user_id = :'stu' and data->>'lesson_id' = :'les' order by id desc limit 1),
  'the lesson refund notice carries its Arabic text (3d)');

\echo '--- Build 83 (3a) a package still waiting for payment'
reset role;
insert into packages (student_id, tutor_id, total_hours, used_minutes, price, status)
values (:'stu', :'tut', 4, 0, 50, 'pending_payment') returning id as pk2 \gset
insert into payments (user_id, package_id, amount, method) values (:'stu', :'pk2', 50, 'sham_cash') returning id as pay2 \gset
select wallet_balance(:'stu') as bal1 \gset
select t_as(:'admin'); set role authenticated;
select t_ok(admin_refund_package(:'pk2') = 0, 'nothing to refund for a package that was never paid');
reset role;
select t_ok((select status = 'failed' and fail_reason = 'Package closed by Dars' from payments where id = :'pay2'), 'its payment is marked failed');
select t_ok((select status = 'cancelled' from packages where id = :'pk2') and wallet_balance(:'stu') = :bal1, '… and the package is closed, balance unchanged');

\echo '--- Build 83 (3a) remove without refund, and the checks'
insert into packages (student_id, tutor_id, total_hours, used_minutes, price, status)
values (:'stu', :'tut', 4, 0, 40, 'active') returning id as pk3 \gset
insert into wallet_transactions (user_id, amount, kind, package_id, note) values (:'stu', -40, 'booking', :'pk3', 'b83 test package 3');
insert into packages (student_id, tutor_id, total_hours, used_minutes, price, status)
values (:'stu', :'tut', 4, 0, 40, 'pending_payment') returning id as pk4 \gset
insert into payments (user_id, package_id, amount, method, status) values (:'stu', :'pk4', 40, 'sham_cash', 'under_review');
select wallet_balance(:'stu') as bal2 \gset
select t_as(:'stu'); set role authenticated;
select t_err(format('select admin_refund_package(%L)', :'pk3'), 'Admins only', 'a student cannot close a package');
reset role;
select t_ok(not has_function_privilege('anon', 'admin_refund_package(uuid, text, boolean)', 'execute'), 'a signed-out caller cannot run it');
select t_as(:'admin'); set role authenticated;
select t_ok(admin_refund_package(:'pk3', 'test credit', false) = 0, 'remove without refund returns nothing');
select t_err(format('select admin_refund_package(%L)', :'pk4'), 'waiting for review', 'a package with a receipt waiting for review is not closed');
reset role;
select t_ok(wallet_balance(:'stu') = :bal2 and (select status = 'cancelled' and closed_refund = false from packages where id = :'pk3'),
  'the package is closed and the balance did not change');

\echo '--- Build 83 (3b) the lesson refund preview'
select t_as(:'stu'); set role authenticated;
select t_err(format('select admin_lesson_refund_preview(%L)', :'les'), 'Admins only', 'a student cannot read it');
reset role;

-- clean up
select set_config('request.jwt.claims', '', false);
update app_settings a set value = o.value from b83_old o where a.key = o.key;
delete from app_settings where key = 'turn_credential' and not exists (select 1 from b83_old where key = 'turn_credential');
delete from payments where package_id in (:'pk', :'pk2', :'pk3', :'pk4');
delete from notifications where data->>'package_id' in (:'pk', :'pk2', :'pk3', :'pk4') or data->>'lesson_id' = :'les';
delete from wallet_transactions where package_id in (:'pk', :'pk2', :'pk3', :'pk4') or lesson_id = :'les';
delete from lessons where id = :'les';
delete from packages where id in (:'pk', :'pk2', :'pk3', :'pk4');
