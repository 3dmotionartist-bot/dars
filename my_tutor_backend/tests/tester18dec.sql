-- Tester findings 18 Dec (builds 84/85).
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set stu2  '00000000-0000-0000-0000-0000000000b2'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set tut2  '00000000-0000-0000-0000-0000000000c2'

-- tests/build83.sql re-runs the build 83 migration; put this round's functions back first.
\ir ../supabase/migrations/20261218000047_tester18dec.sql

reset role;
update profiles set status = 'active' where id in (:'stu', :'stu2', :'tut', :'tut2');
select value as cur_keep from app_settings where key = 'display_currency' \gset
select value as rate_keep from app_settings where key = 'usd_to_syp' \gset
insert into app_settings (key, value) values ('display_currency', '"SYP"'), ('usd_to_syp', '150')
  on conflict (key) do update set value = excluded.value;
update tutor_profiles set instant_booking = true, trial_price = null where user_id = :'tut';
update lessons set status = 'cancelled', awaiting_tutor = false where tutor_id = :'tut' and starts_at > now() - interval '3 hours' and status in ('confirmed', 'pending_payment');
select t_set_balance(:'stu', 100000);
select (date_trunc('hour', now()) + interval '25 days') as t0 \gset
-- a past lesson of stu with tut, for the summary, notes, board, plan and files
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at, notes)
  values (:'stu', :'tut', now() - interval '2 hours', 60, 'online', 'delivered', 20, 3, now() - interval '3 days', 'please bring the book')
  returning id as lp \gset

\echo '--- 18 Dec (1) the chat''s contact filter on every text one person shows another'
select t_as(:'stu'); set role authenticated;
select t_err($$select contact_guard('0933 123 456', auth.uid(), 'lesson', 'x', 'x')$$, 'permission denied', 'users cannot call the guard (no false alarms)');
select t_err($$select contact_guard_json('{"t":"0933 123 456"}', null, null, auth.uid(), 'lesson', 'x', 'x')$$, 'permission denied',
  '… nor its JSON form');
reset role;

-- Tutor profile texts: first lesson text, about, headline (tutor in review: edits are saved at once)
update tutor_profiles set verification = 'pending' where user_id = :'tut2';
select t_as(:'tut2'); set role authenticated;
select about as about_keep, first_lesson_text as fl_keep from tutor_profiles where user_id = auth.uid() \gset
update tutor_profiles set first_lesson_text = 'في أول درس نتعرف، كلمني واتساب ٠٩٣٣ ١٢٣ ٤٥٦' where user_id = auth.uid();
update tutor_profiles set about = 'Maths teacher. Email me: samer.math@gmail.com' where user_id = auth.uid();
reset role;
select t_ok((select first_lesson_text !~ '[0-9٠-٩]{3}' and first_lesson_text like '%•••%' from tutor_profiles where user_id = :'tut2'),
  'the first-lesson text: a phone in Arabic digits, spaced, after "واتساب", is hidden');
select t_ok((select about = 'Maths teacher. Email me: •••' from tutor_profiles where user_id = :'tut2'), 'the about: an e-mail is hidden');
select t_ok((select count(*) >= 2 from message_flags where source = 'tutor_profile' and source_id = :'tut2' and kind in ('phone', 'email')
                                                   and sender_id = :'tut2' and status = 'new'),
  '… both are flagged to the admin, as the tutor''s');
select t_ok(exists (select 1 from notifications n join profiles p on p.id = n.user_id
                     where p.role = 'admin' and n.title = 'Security alert' and n.data->>'source' = 'tutor_profile' and n.data->>'source_id' = :'tut2'),
  '… and the admins get a security alert');
select t_as(:'admin'); set role authenticated;
select t_ok((select contact_flags >= 2 from admin_tutors where user_id = :'tut2'), 'the admin''s tutor review shows the warning count');
reset role;
select t_as(:'tut2'); set role authenticated;
update tutor_profiles set about = 'Maths teacher. Email me: samer.math@gmail.com' where user_id = auth.uid();
reset role;
select t_ok((select count(*) = 1 from message_flags where source = 'tutor_profile' and source_id = :'tut2' and kind = 'email'),
  'saving the same text again does not flag it twice');
update tutor_profiles set about = :'about_keep', first_lesson_text = :'fl_keep' where user_id = :'tut2';
update tutor_profiles set verification = 'approved' where user_id = :'tut2';

-- Approved tutor: the change waits for review; it is checked before the reviewer sees it, also when an older
-- app writes the waiting change straight through hold_tutor_change.
select t_as(:'tut2'); set role authenticated;
update tutor_profiles set first_lesson_text = 'رقمي 0944 555 666 للتواصل' where user_id = auth.uid();
select hold_tutor_change(auth.uid(), '{"about": "whatsapp me +963 944 555 777", "headline": "t.me/samer_math"}') is null as x \gset
select t_ok((my_pending_tutor_changes() -> 'changes' ->> 'first_lesson_text') = 'رقمي ••• للتواصل',
  'a waiting first-lesson text is checked before review');
select t_ok((my_pending_tutor_changes() -> 'changes' ->> 'about') = 'whatsapp me •••'
            and (my_pending_tutor_changes() -> 'changes' ->> 'headline') = '•••',
  '… also when written straight into the waiting changes (older apps)');
reset role;
delete from tutor_pending_changes where tutor_id = :'tut2';

-- Names
select t_as(:'stu2'); set role authenticated;
select full_name as name_keep from profiles where id = auth.uid() \gset
update profiles set full_name = 'Ahmad 0955 111 222' where id = auth.uid();
reset role;
insert into child_profiles (parent_id, full_name) values (:'stu2', 'Lina insta @lina_math') returning id as kid \gset
select t_ok((select full_name = 'Ahmad •••' from profiles where id = :'stu2'), 'a phone in a name is hidden');
select t_ok((select full_name = 'Lina insta •••' from child_profiles where id = :'kid'), '… and a handle in a child''s name');
update profiles set full_name = :'name_keep' where id = :'stu2';
delete from child_profiles where id = :'kid';

-- Games, materials, library titles
select t_as(:'tut'); set role authenticated;
select save_teach_item(jsonb_build_object('kind', 'quiz', 'title', 'Fractions call 0933123456',
  'body', jsonb_build_object('questions', jsonb_build_array(
    jsonb_build_object('t', 'mc', 'q', 'What is 1/2 + 1/4? واتساب 0933 123 456', 'choices', jsonb_build_array('3/4', 'my mail a@b.co', '1', '2/6'), 'answer', 0,
                       'why', 'add quarters, then text me on +963 933 123 456'),
    jsonb_build_object('t', 'tf', 'q', 'Is 0.5 = 1/2? (10:30, 2026-12-18, 12,000 SYP)', 'answer', true))))) as quiz \gset
select save_teach_item(jsonb_build_object('kind', 'material', 'title', 'Summary t.me/samer',
  'body', jsonb_build_object('note', 'Read pages 10-12. Contact: samer@gmail.com'))) as mat \gset
reset role;
select t_ok((select title = 'Fractions call •••' from teach_items where id = :'quiz'), 'a game''s title is checked');
select t_ok((select body #>> '{questions,0,q}' = 'What is 1/2 + 1/4? واتساب •••'
                and body #>> '{questions,0,choices,1}' = 'my mail •••'
                and body #>> '{questions,0,why}' = 'add quarters, then text me on •••'
                from teach_items where id = :'quiz'),
  '… and its question, options and "why"');
select t_ok((select body #>> '{questions,1,q}' = 'Is 0.5 = 1/2? (10:30, 2026-12-18, 12,000 SYP)'
                and body #>> '{questions,0,choices,0}' = '3/4' and (body #>> '{questions,0,answer}')::int = 0
                from teach_items where id = :'quiz'),
  '… while maths, times, dates, prices and the right answer are untouched');
select t_ok((select title = 'Summary •••' and body->>'note' = 'Read pages 10-12. Contact: •••' from teach_items where id = :'mat'),
  'a material''s title and notes are checked');
select t_ok((select count(*) >= 3 from message_flags where source = 'teach_item' and source_id in (:'quiz', :'mat') and sender_id = :'tut'),
  '… and flagged as the tutor''s');
insert into teach_items (owner_id, kind, title, library, body) values (null, 'material', 'Library: call 0933 777 888', 'approved', '{"note": "x"}')
  returning id as lib \gset
select t_ok((select title = 'Library: call •••' from teach_items where id = :'lib'), 'a library title is checked too');
delete from teach_items where id = :'lib';

-- Review cards
select t_as(:'tut'); set role authenticated;
select add_review_card(:'stu', 'my number', '0933 123 456') as card \gset
reset role;
select t_ok((select front = 'my number' and back = '•••' from review_cards where id = :'card'), 'a review card is checked');

-- Homework and the task before the lesson
select t_as(:'tut'); set role authenticated;
select assign_homework(:'stu', 'Page 5, call 0933 123 456', 'or e-mail me at samer@gmail.com', null) as hw \gset
reset role;
select t_ok((select title = 'Page 5, call •••' and details = 'or e-mail me at •••' from homework where id = :'hw'),
  'homework title and details are checked');
select t_ok((select body = 'Page 5, call •••' and data->>'body_ar' = 'Page 5, call •••' from notifications
              where user_id = :'stu' and data->>'homework_id' = :'hw'),
  '… and the "New homework" notice shows the checked title');
select t_as(:'stu'); set role authenticated;
select answer_homework(:'hw', 'done, my whatsapp ٠٩٤٤٥٥٥٦٦٦') is not null as x \gset
reset role;
select t_ok((select answer_text = 'done, my whatsapp •••' from homework where id = :'hw'), 'the student''s answer is checked');
select t_ok(exists (select 1 from message_flags where source = 'homework' and source_id = :'hw' and sender_id = :'stu'),
  '… and flagged as the student''s');
select t_as(:'tut'); set role authenticated;
select review_homework(:'hw', 'Good. Send it to 0933-123-456') is not null as x \gset
reset role;
select t_ok((select feedback = 'Good. Send it to •••' from homework where id = :'hw'), 'the tutor''s feedback is checked');
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '40 days', 60, 'online', 'confirmed', 20, 3, now()) returning id as lf \gset
select t_as(:'tut'); set role authenticated;
select assign_homework(:'stu', 'Before we meet', 'add me on instagram.com/samer', null, :'lf', 'before_lesson') as bl \gset
reset role;
select t_ok((select details = 'add me on •••' from homework where id = :'bl'), 'the task before the lesson is checked');
update lessons set status = 'cancelled' where id = :'lf';

-- Shared notes and board text (saved copies; also the board text written by the other person)
select t_as(:'stu'); set role authenticated;
select save_lesson_notes(:'lp', 'Notes: x = 2. My number ٠٩٣٣ ٤٤٤ ٥٥٥') is not null as x \gset
reset role;
select t_ok((select body = 'Notes: x = 2. My number •••' from lesson_notes where lesson_id = :'lp'), 'shared notes are checked');
select t_as(:'tut'); set role authenticated;
select save_lesson_board(:'lp', jsonb_build_object('ops', jsonb_build_array(
  jsonb_build_object('o', 'add', 'it', jsonb_build_object('id', 'a1', 'by', :'stu', 'k', 'text', 'p', '[[10, 20]]'::jsonb, 't', 'call 0 9 3 3 1 2 3 4 5 6')),
  jsonb_build_object('o', 'add', 'it', jsonb_build_object('id', 'a2', 'by', :'tut', 'k', 'text', 'p', '[[10, 80]]'::jsonb, 't', 'y = 3x + 2, x = 1.5')),
  jsonb_build_object('o', 'add', 'it', jsonb_build_object('id', 'a3', 'by', :'tut', 'k', 'pen', 'p', '[[1, 2], [3, 4], [5, 6]]'::jsonb))))) is not null as x \gset
reset role;
select t_ok((select doc #>> '{ops,0,it,t}' = 'call •••' and doc #>> '{ops,1,it,t}' = 'y = 3x + 2, x = 1.5'
                and doc #> '{ops,2,it,p}' = '[[1, 2], [3, 4], [5, 6]]'::jsonb from lesson_boards where lesson_id = :'lp'),
  'board text is checked; maths and drawings are untouched');
select t_ok(exists (select 1 from message_flags where source = 'lesson_board' and source_id = :'lp' and sender_id = :'stu'),
  '… and the flag names who wrote the text (the student), not who saved the board');
select count(*) as nflags from message_flags where source = 'lesson_board' and source_id = :'lp' \gset
select t_as(:'tut'); set role authenticated;
select save_lesson_board(:'lp', (select doc from lesson_boards where lesson_id = :'lp')) is not null as x \gset
reset role;
select t_ok((select count(*) = :nflags from message_flags where source = 'lesson_board' and source_id = :'lp'),
  'saving the board again adds no new alert');

-- Lesson plan, file names, quiz answers
select t_as(:'tut'); set role authenticated;
select save_lesson_plan(:'lp', '[{"title": "Warm up", "min": 5}, {"title": "WhatsApp group: chat.whatsapp.com/abc", "min": 5}]'::jsonb) is not null as x \gset
reset role;
select t_ok((select steps #>> '{1,title}' = 'WhatsApp group: •••' and steps #>> '{0,title}' = 'Warm up' from lesson_plans where lesson_id = :'lp'),
  'a lesson plan is checked');
insert into lesson_files (lesson_id, uploaded_by, path, name, kind, size_bytes, expires_at) values (:'lp', :'tut', 'lessons/x/a.pdf', 'call 0933123456.pdf', 'pdf', 1000, now() + interval '30 days')
  returning id as lfile \gset
select t_ok((select name = 'call •••.pdf' from lesson_files where id = :'lfile'), 'a shared file''s name is checked');
insert into quiz_results (student_id, item_id, owner_id, kind, title, score, total, percent, answers)
  values (:'stu', :'quiz', :'tut', 'practice', 'Fractions', 1, 2, 50, '[{"q": 0, "given": "3/4"}, {"q": 1, "given": "text me 0944 555 666"}]')
  returning id as qr \gset
select t_ok((select answers #>> '{1,given}' = 'text me •••' and answers #>> '{0,given}' = '3/4' from quiz_results where id = :'qr'),
  'a student''s typed quiz answer is checked');

-- Lesson summary (the report the student gets) and the booking note
select t_as(:'tut'); set role authenticated;
select save_lesson_summary(:'lp', 'Great lesson. Questions? 0933 123 456 or samer@gmail.com') is null as x \gset
reset role;
select t_ok((select summary !~ '0933|gmail' from lessons where id = :'lp'), 'the lesson summary sent to the student is checked');
update lessons set summary = 'Also see wa.me/963933123456' where id = :'lp';    -- an older path writing the column directly
select t_ok((select summary = 'Also see •••' from lessons where id = :'lp'), '… also when the column is written directly');
update lessons set notes = 'call me on 0933 999 888' where id = :'lp';
select t_ok((select notes = 'call me on •••' from lessons where id = :'lp'), 'the booking note is checked');

-- Rating comment and reply
insert into reviews (lesson_id, student_id, tutor_id, stars, comment) values (:'lp', :'stu', :'tut', 5, 'Great! my insta @layan_99')
  returning id as rv \gset
update reviews set reply = 'Thanks, call 0933 123 456' where id = :'rv';
select t_ok((select comment = 'Great! my insta •••' and reply = 'Thanks, call •••' from reviews where id = :'rv'),
  'a rating comment and the tutor''s reply are checked');
delete from reviews where id = :'rv';

-- Chat corrections («تصحيح») are chat messages: the chat filter already blocks them
select id as cv from conversations where student_id = :'stu' and tutor_id = :'tut' \gset
select t_as(:'tut'); set role authenticated;
insert into messages (conversation_id, sender_id, kind, body) values (:'cv', :'tut', 'text', '✏️0933 123 456') returning id as corr \gset
reset role;
select t_ok((select blocked from messages where id = :'corr'), 'a chat correction with a phone is blocked like any chat message');

\echo '--- 18 Dec (1) cancel and decline reasons; (4) the refund in SYP'
select t_set_balance(:'stu', 1000);
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz, 60, 'math') ->> 'lesson_id') as c1 \gset
reset role;
update lessons set awaiting_tutor = false, price = 12 where id = :'c1';
select t_as(:'tut'); set role authenticated;
select (cancel_lesson(:'c1', 'I am ill, call 0933 123 456') ->> 'refunded')::numeric as ref1 \gset
reset role;
select t_ok((select cancel_reason = 'I am ill, call •••' from lessons where id = :'c1'), 'a tutor''s cancel reason is checked');
select t_ok((select body like '%Reason: I am ill, call •••%' and body !~ '0933' and data->>'reason' = 'I am ill, call •••'
                    and data->>'body_ar' like '%السبب: I am ill, call •••%'
               from notifications where user_id = :'stu' and title = 'The tutor cancelled a lesson' and data->>'lesson_id' = :'c1'),
  '… and the student''s notice shows it checked');
select t_ok(exists (select 1 from message_flags where source = 'lesson' and source_id = :'c1' and sender_id = :'tut'), '… and it is flagged');
select money_text(:ref1, false) as ref_en \gset
select money_text(:ref1, true) as ref_ar \gset
select t_ok(:'ref_en' ~ '^[0-9,]+ SYP$' and :'ref_ar' ~ '^[0-9,]+ ل.س$', 'money_text gives Syrian pounds: ' || :'ref_en');
select t_ok((select body like '%' || :'ref_en' || ' is back in your Dars balance.%' and body !~ '\d\.\d\d'
                    and data->>'body_ar' like '%(' || :'ref_ar' || ')%' and data->>'body_ar' !~ '\(\d+\.\d\d\)'
               from notifications where user_id = :'stu' and title = 'The tutor cancelled a lesson' and data->>'lesson_id' = :'c1'),
  'the tutor''s cancel notice shows the refund in SYP, not "(12.00)"');
select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '2 hours', 60, 'math') ->> 'lesson_id') as c2 \gset
select cancel_lesson(:'c2') is not null as x \gset
reset role;
select t_ok((select body ~ ' [0-9,]+ SYP is back in your Dars balance\.' and data->>'body_ar' ~ 'عاد [0-9,]+ ل\.س إلى رصيدك'
               from notifications where user_id = :'stu' and title = 'You cancelled a lesson' and data->>'lesson_id' = :'c2'),
  'the student''s own cancel notice shows SYP too');
update app_settings set value = '"USD"' where key = 'display_currency';
select t_ok(money_text(12, false) = '$12.00', 'with dollars chosen in the settings, it shows $12.00');
update app_settings set value = '"SYP"' where key = 'display_currency';

select t_as(:'stu'); set role authenticated;
select (book_lesson(:'tut', :'t0'::timestamptz + interval '4 hours', 60, 'math') ->> 'lesson_id') as c3 \gset
reset role;
update lessons set awaiting_tutor = true where id = :'c3';
select t_as(:'tut'); set role authenticated;
select answer_booking_request(:'c3', false, 'busy, واتساب 0933 123 456') is not null as x \gset
reset role;
select t_ok((select cancel_reason = 'busy, واتساب •••' from lessons where id = :'c3')
            and (select body like '%Reason: busy, واتساب •••%' and body !~ '0933'
                   from notifications where user_id = :'stu' and title = 'Booking declined' and data->>'lesson_id' = :'c3'),
  'a decline reason is checked before it is saved or sent');

\echo '--- 18 Dec (2) a non-member cannot join any lesson room, call or typing channel'
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '50 days', 60, 'online', 'confirmed', 20, 3, now()) returning id as lr \gset
set session_replication_role = replica;   -- a call started in the chat (its own time rules are not tested here)
insert into messages (conversation_id, sender_id, kind, body) values (:'cv', :'tut', 'call', 'video:room18dec-abcdef12') returning id as callmsg \gset
set session_replication_role = origin;
insert into realtime.messages (topic, extension) values ('dars-room-lesson-' || :'lr', 'broadcast');   -- something to read
select t_as(:'stu2'); set role authenticated;
select t_ok(not exists (
  select 1 from unnest(array['dars-room-lesson-' || :'lr', 'dars-call-lesson-' || :'lr', 'dars-typing-' || :'cv',
                             'dars-call-room18dec-abcdef12', 'dars-room-room18dec-abcdef12', 'dars-' || :'stu', 'dars-wallet-' || :'stu',
                             'dars-room-lesson-' || upper(:'lr'), 'dars-room-lesson-' || :'lr' || ' ', 'dars-typing-' || upper(:'cv')]) t,
                 unnest(array['', 'priv:']) p
   where realtime_can_join(p || t)),
  'a signed-in non-member is refused every room, call, typing and personal channel, under both names');
-- what Realtime itself asks: read and send on realtime.messages with the channel's name
select set_config('realtime.topic', 'dars-room-lesson-' || :'lr', false) is not null as x \gset
select t_ok((select count(*) = 0 from realtime.messages), 'reading the lesson room through Realtime''s rule gives nothing');
select t_err($$insert into realtime.messages (topic, extension) values (realtime.topic(), 'broadcast')$$, 'row-level security',
  '… and sending into it is refused');
select set_config('realtime.topic', 'dars-typing-' || :'cv', false) is not null as x \gset
select t_err($$insert into realtime.messages (topic, extension) values (realtime.topic(), 'broadcast')$$, 'row-level security',
  '… the same for the typing channel');
reset role;
select t_as(:'stu'); set role authenticated;
select set_config('realtime.topic', 'dars-room-lesson-' || :'lr', false) is not null as x \gset
insert into realtime.messages (topic, extension) values (realtime.topic(), 'broadcast');
select t_ok((select count(*) >= 1 from realtime.messages), 'the lesson''s student may read and send in the room');
reset role;
select set_config('realtime.topic', '', false) is not null as x \gset
set role anon; select set_config('request.jwt.claims', '', false);
select t_err(format('select realtime_can_join(%L)', 'dars-room-lesson-' || :'lr'), 'permission denied', 'a visitor cannot even ask');
reset role;
select t_ok((select count(*) = 2 from pg_policies where schemaname = 'realtime' and tablename = 'messages')
            and not exists (select 1 from pg_policies where schemaname = 'realtime' and tablename = 'messages'
                             and coalesce(qual, '') || coalesce(with_check, '') not like '%realtime_can_join%'),
  'Realtime has only the two rules, both through realtime_can_join');
-- the admin dashboard's live alerts are a private channel now: admins only
select t_as(:'admin'); set role authenticated;
select t_ok(realtime_can_join('admin-monitor') and realtime_can_join('priv:admin-monitor'), 'an admin joins the private admin-monitor channel');
reset role;
select t_as(:'stu2'); set role authenticated;
select t_ok(not realtime_can_join('admin-monitor'), '… a student cannot');
reset role;
-- the file run after the new build is out closes the public channels for every app
select value as pub_keep from app_settings where key = 'realtime_public_fallback' \gset
select value as min_keep from app_settings where key = 'min_app_build' \gset
\ir ../supabase/realtime_close_public_after_release.sql
select t_ok((select value = 'false'::jsonb from app_settings where key = 'realtime_public_fallback')
            and (select (value #>> '{}')::int = 86 from app_settings where key = 'min_app_build'),
  'the after-release file turns the public channels off and raises the oldest allowed build');
update app_settings set value = :'pub_keep' where key = 'realtime_public_fallback';
update app_settings set value = :'min_keep' where key = 'min_app_build';
update lessons set status = 'cancelled' where id = :'lr';

reset role;
update app_settings set value = :'cur_keep' where key = 'display_currency';
update app_settings set value = :'rate_keep' where key = 'usd_to_syp';
