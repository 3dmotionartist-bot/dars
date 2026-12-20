-- 20 Dec 2026 batch, part B (items 7, 8, 10 and 11).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'

-- other test files re-run older migrations; put this round's functions back first.
\ir ../supabase/migrations/20261220000052_batch20dec_a.sql
\ir ../supabase/migrations/20261220000053_batch20dec_b.sql

reset role;
select set_config('request.jwt.claims', '', false);
alter table storage.objects add column if not exists metadata jsonb;
update profiles set status = 'active' where id in (:'stu', :'tut', :'admin');
update tutor_profiles set verification = 'approved' where user_id = :'tut';

\echo '--- 20 Dec (7) the public tutor card'
update profiles set avatar_url = 'https://x.supabase.co/storage/v1/object/public/avatars/c1/a.jpg', phone = '+963911111111' where id = :'tut';
delete from tutor_level_prices where tutor_id = :'tut';
insert into tutor_level_prices (tutor_id, level_id, price) values (:'tut', 'kids', 12);
update tutor_profiles set hourly_price = 20, about = 'Call me on 0933 123 456 for lessons' where user_id = :'tut';
set role anon;
select public_tutor_card(:'tut') as card \gset
reset role;
select t_ok((:'card'::jsonb->>'name') is not null and (:'card'::jsonb->>'photo') like 'https://%' and jsonb_array_length(:'card'::jsonb->'subjects') >= 1,
  'a visitor (not signed in) gets the name, photo and subjects');
select t_ok((:'card'::jsonb->>'price_usd')::numeric = 12, '… and the lowest hourly price ("from")');
select t_ok(:'card'::jsonb ? 'rating' and :'card'::jsonb ? 'reviews', '… and the rating');
select t_ok(position('0933' in :'card') = 0 and position('963911111111' in :'card') = 0 and not (:'card'::jsonb ? 'about')
            and not (:'card'::jsonb ? 'phone') and not (:'card'::jsonb ? 'email'),
  'no phone number, e-mail or bio text on the public page');
update tutor_profiles set verification = 'pending' where user_id = :'tut';
set role anon;
select t_ok(public_tutor_card(:'tut') is null, 'a tutor not approved (or not active) shows nothing');
reset role;
update tutor_profiles set verification = 'approved' where user_id = :'tut';
delete from tutor_level_prices where tutor_id = :'tut';

\echo '--- 20 Dec (8) the tutor start checklist'
update tutor_profiles set about = 'short', room_tried_at = null where user_id = :'tut';
delete from tutor_documents where tutor_id = :'tut';
delete from availability_slots where tutor_id = :'tut';
select t_as(:'tut'); set role authenticated;
select my_tutor_checklist() as c1 \gset
reset role;
select t_ok((:'c1'::jsonb->>'photo')::boolean and not (:'c1'::jsonb->>'bio')::boolean and (:'c1'::jsonb->>'subjects')::boolean
            and not (:'c1'::jsonb->>'documents')::boolean and not (:'c1'::jsonb->>'hours')::boolean and not (:'c1'::jsonb->>'room')::boolean
            and (:'c1'::jsonb->>'pct')::int = 33,
  'photo + subjects and price done, the rest missing: 33%');
update tutor_profiles set about = 'I teach maths with clear steps and many examples.' where user_id = :'tut';
insert into tutor_documents (tutor_id, kind, file_path) values (:'tut', 'id', 'tutor-docs/' || :'tut' || '/id.jpg');
insert into availability_slots (tutor_id, weekday, start_time, end_time) values (:'tut', 1, '16:00', '18:00');
select t_as(:'tut'); set role authenticated;
select mark_room_tried();
select t_ok((my_tutor_checklist()->>'pct')::int = 100, 'bio, documents, working hours and "try the room" done: 100%');
reset role;
select t_as(:'stu'); set role authenticated;
select t_err('select admin_tutor_checklists()', 'Admins only', 'only admins see every tutor''s %');
select mark_room_tried();
reset role;
select t_ok(not exists (select 1 from tutor_profiles where user_id = :'stu'), 'a student opening the room changes nothing');
select t_as(:'admin'); set role authenticated;
select t_ok(exists (select 1 from jsonb_array_elements(admin_tutor_checklists()) c where c->>'tutor_id' = :'tut' and (c->>'pct')::int = 100),
  'Admin -> Tutors gets each tutor''s %');
reset role;

\echo '--- 20 Dec (10) report a problem'
select t_as(:'stu'); set role authenticated;
select report_problem('The board froze. password=hunter2 my token: eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc', 'lesson_room',
  :'stu' || '/shot1.png', 91, 'android', 'Xiaomi Redmi Note 12', 'wifi',
  'AuthException apikey=sb_publishable_abcdefghijklmnop Bearer abc.def.ghi') as pr \gset
select report_problem('Second', 'account', '00000000-0000-0000-0000-0000000000c1/other.png') as pr2 \gset
select t_ok((select count(*) = 0 from problem_reports), 'people cannot read problem reports (their own neither)');
select t_err('select report_problem('''')', 'Write a line', 'an empty report is refused');
reset role;
select t_ok((select body like 'The board froze.%' and position('hunter2' in body) = 0 and position('eyJ' in body) = 0
             and position('sb_publishable' in last_error) = 0 and position('abc.def.ghi' in last_error) = 0
             and place = 'lesson_room' and build = 91 and network = 'wifi' and device = 'Xiaomi Redmi Note 12'
             from problem_reports where id = :'pr'),
  'saved with build, device and network; passwords, tokens and keys are blanked out');
select t_ok((select shot_path = :'stu' || '/shot1.png' from problem_reports where id = :'pr'), 'the screenshot of the person''s own folder is kept');
select t_ok((select shot_path is null from problem_reports where id = :'pr2'), '… a path in someone else''s folder is not');
select t_as(:'admin'); set role authenticated;
select t_ok(exists (select 1 from jsonb_array_elements(admin_problem_reports()) r where (r->>'id')::bigint = :'pr'::bigint and r->>'user_name' is not null),
  'Admin -> Problems lists it with the person''s name');
select admin_set_problem_status(:'pr'::bigint, 'done');
select t_ok((admin_today()->'problems'->>'count')::int >= 2, 'the Today page counts the problem reports');
reset role;
select t_ok((select status = 'done' and handled_by = :'admin' from problem_reports where id = :'pr'), 'an admin marks it done');
select t_ok((select count(*) = 2 from pg_policies where tablename = 'objects' and policyname like 'problem shots%'),
  'screenshots: people write only into their own folder, only admins read');

\echo '--- 20 Dec (11) monthly export'
select t_as(:'stu'); set role authenticated;
select t_err(format('select admin_export_month(%L, %L)', 'payments', current_date), 'Admins only', 'only admins export');
reset role;
insert into lessons (student_id, tutor_id, starts_at, duration_min, status, price, commission, subject_id)
values (:'stu', :'tut', now() + interval '1 hour', 60, 'confirmed', 20, 4, 'math') returning id as el \gset
select t_as(:'admin'); set role authenticated;
select admin_export_month('bookings', current_date) as ex \gset
select t_ok(exists (select 1 from jsonb_array_elements(:'ex'::jsonb->'rows') r where (r->>'lesson')::bigint = (select number from lessons where id = :'el')
                    and r ? 'price_usd' and r ? 'commission_usd' and r ? 'tutor_share_usd'),
  'bookings of this month, with price, commission and the tutor''s share');
select t_ok(jsonb_typeof(admin_export_month('payments', current_date)->'rows') = 'array'
            and jsonb_typeof(admin_export_month('earnings', current_date)->'rows') = 'array'
            and jsonb_typeof(admin_export_month('refunds', current_date)->'rows') = 'array', 'payments, earnings and refunds export too');
select t_ok(not exists (select 1 from jsonb_array_elements(admin_export_month('bookings', (current_date - interval '3 months')::date)->'rows') r
                        where (r->>'lesson')::bigint = (select number from lessons where id = :'el')),
  'another month does not list this month''s lesson');
select t_err(format('select admin_export_month(%L, %L)', 'passwords', current_date), 'Unknown export', 'an unknown list is refused');
reset role;
update lessons set status = 'cancelled' where id = :'el';
update tutor_profiles set about = '' where user_id = :'tut';
\echo 'batch 20 Dec part B checks passed'
