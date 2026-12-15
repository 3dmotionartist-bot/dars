-- Batch 9 (15 Dec 2026): lesson room part B — saved notes and board, review cards, homework, the task before the
-- lesson, the student's workspace.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set teen  '00000000-0000-0000-0000-0000000009a1'
\set par   '00000000-0000-0000-0000-0000000009a2'
\set other '00000000-0000-0000-0000-0000000009a3'
\set par2  '00000000-0000-0000-0000-0000000009a4'
select extract(year from now())::int as yr \gset

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'teen',  null, '+963900000091', '{"full_name":"Batch Nine Teen","role":"student"}'),
  (:'par',   null, '+963900000092', '{"full_name":"Batch Nine Parent","role":"parent"}'),
  (:'other', null, '+963900000093', '{"full_name":"Batch Nine Stranger","role":"student"}'),
  (:'par2',  null, '+963900000094', '{"full_name":"Batch Nine Other Parent","role":"parent"}');
update profiles set birth_year = :yr - 15 where id = :'teen';
update profiles set birth_year = :yr - 40 where id in (:'par', :'other', :'par2');
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'teen', :'par', 'BATCH9PA', 'approved', now());

insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'teen', :'tut', now() - interval '30 days 3 hours', 60, 'online', 'delivered', 20, 3, now() - interval '31 days') returning id as ld \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'teen', :'tut', now() + interval '40 days 5 hours', 60, 'online', 'confirmed', 20, 3, now()) returning id as lu \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '41 days 7 hours', 60, 'online', 'confirmed', 20, 3, now()) returning id as ls \gset

\echo '--- Batch 9 (13.4, 13.7) notes and board saved per lesson'
select t_as(:'teen'); set role authenticated;
select save_lesson_notes(:'ld', 'x² + 3x = 0 → x(x + 3) = 0 ✓ ملاحظة');
reset role;
select t_ok((select body like 'x² + 3x%ملاحظة' and updated_by = :'teen' from lesson_notes where lesson_id = :'ld'),
  'the student saves the lesson''s notes (Arabic and maths symbols kept)');
select t_as(:'tut'); set role authenticated;
select save_lesson_notes(:'ld', 'tutor version');
select save_lesson_board(:'ld', '{"v":2,"ops":[{"o":"add","id":"a1","k":"pen","pts":[1,2,3,4]}]}');
select t_err(format($$select save_lesson_board(%L, '{"v":2}')$$, :'ld'), 'could not be read', 'a board without operations is refused');
select t_err(format($$select save_lesson_notes(%L, repeat('a', 20001))$$, :'ld'), 'longer than 20,000', 'notes over 20,000 characters are refused');
select t_err(format($$select save_lesson_board(%L, jsonb_build_object('v', 2, 'ops', jsonb_build_array(repeat('x', 2200000))))$$, :'ld'),
  'too big', 'a board over 2 MB is refused');
select t_err(format($$insert into lesson_notes (lesson_id, body) values (%L, 'x')$$, :'ls'), 'permission denied',
  'nobody writes the notes table directly');
reset role;
select t_ok((select body = 'tutor version' from lesson_notes where lesson_id = :'ld'), 'the newest save wins');
select t_as(:'other'); set role authenticated;
select t_err(format($$select save_lesson_notes(%L, 'x')$$, :'ld'), 'Not your lesson', 'someone outside the lesson cannot save its notes');
select t_err(format($$select save_lesson_board(%L, '{"v":2,"ops":[]}')$$, :'ld'), 'Not your lesson', '… nor its board');
select t_ok((select count(*) = 0 from lesson_notes where lesson_id = :'ld'), '… nor read them');
select t_err(format($$select lesson_saved(%L)$$, :'ld'), 'Not allowed', '… nor open them');
reset role;
select t_as(:'par'); set role authenticated;
select t_ok((lesson_saved(:'ld') ->> 'notes') = 'tutor version' and (lesson_saved(:'ld') -> 'board' -> 'ops') is not null,
  'the approved parent can read the lesson''s notes and board');
select t_err(format($$select save_lesson_notes(%L, 'x')$$, :'ld'), 'Not your lesson', '… but not change them');
reset role;
select t_as(:'par2'); set role authenticated;
select t_err(format($$select lesson_saved(%L)$$, :'ld'), 'Not allowed', 'another parent (not linked) cannot');
reset role;

\echo '--- Batch 9 (13.6) review cards'
select t_as(:'tut'); set role authenticated;
select add_review_card(null, 'What is 7 × 8?', '56', :'ld') as c1 \gset
select t_ok((select student_id = :'teen' from review_cards where id = :'c1'), 'the tutor adds a card from a lesson; it goes to that lesson''s student');
select t_err(format($$select add_review_card(%L, 'a', 'b')$$, :'other'), 'Not your student', 'a tutor cannot add cards for someone he never taught');
select t_err(format($$select add_review_card(%L, ' ', 'b')$$, :'teen'), 'both sides', 'a card needs both sides');
select t_err(format($$select review_card(%L, 2)$$, :'c1'), 'Not your card', 'only the student answers his cards');
reset role;
select t_as(:'teen'); set role authenticated;
select add_review_card(:'teen', 'سؤال', 'جواب') as c2 \gset
select t_ok(:'c2' <> '', 'the student adds his own card');
select t_err(format($$select add_review_card(%L, 'a', 'b')$$, :'stu'), 'Not your student', 'a student cannot add cards for someone else');
select review_card(:'c1', 2);
select t_ok((select reps = 1 and interval_days = 1 and due_at > now() + interval '23 hours' from review_cards where id = :'c1'),
  'good on a new card: again in 1 day');
select review_card(:'c1', 2);
select t_ok((select reps = 2 and interval_days = 3 from review_cards where id = :'c1'), 'good again: 3 days');
select review_card(:'c1', 2);
select t_ok((select reps = 3 and interval_days = 7.5 from review_cards where id = :'c1'), 'good a third time: 3 × 2.5 = 7.5 days');
select review_card(:'c1', 0);
select t_ok((select reps = 0 and lapses = 1 and ease = 2.3 and due_at < now() + interval '11 minutes' from review_cards where id = :'c1'),
  'again: back to the start, ease 2.3, again in 10 minutes');
select review_card(:'c2', 3);
select t_ok((select interval_days = 3 and ease = 2.65 from review_cards where id = :'c2'), 'easy on a new card: 3 days, ease up');
select review_card(:'c2', 1);
select t_ok((select interval_days = 3.6 and ease = 2.5 from review_cards where id = :'c2'), 'hard: 3 × 1.2 = 3.6 days, ease down');
select t_err(format($$select review_card(%L, 5)$$, :'c2'), 'Wrong answer', 'only grades 0 to 3');
select t_err(format($$update review_cards set due_at = now() where id = %L$$, :'c2'), 'permission denied', 'the card cannot be changed directly');
select archive_review_card(:'c2');
reset role;
select t_ok((select archived_at is not null from review_cards where id = :'c2'), 'the student puts a card away (it stays stored)');
select t_as(:'par'); set role authenticated;
select t_ok((select count(*) = 2 from review_cards where student_id = :'teen'), 'the parent sees the teen''s cards');
reset role;
select t_as(:'other'); set role authenticated;
select t_ok((select count(*) = 0 from review_cards where student_id = :'teen'), 'someone else does not');
reset role;

\echo '--- Batch 9 (13.7) homework'
select t_as(:'tut'); set role authenticated;
select assign_homework(:'teen', 'Page 12, exercises 1-5', 'Show your steps', now() + interval '3 days') as h1 \gset
select t_ok(:'h1' <> '', 'the tutor gives homework with a due date');
select t_err(format($$select assign_homework(%L, 'x', '', now() + interval '1 day')$$, :'other'), 'Not your student', 'only to his own students');
select t_err(format($$select assign_homework(%L, 'x', '', now() - interval '1 day')$$, :'teen'), 'due date has passed', 'not with a due date in the past');
select t_err(format($$select assign_homework(%L, ' ', '', null)$$, :'teen'), 'Write a title', 'it needs a title');
reset role;
select t_ok((select count(*) = 1 from notifications where user_id = :'teen' and data ->> 'homework_id' = :'h1'), 'the student gets a notification');
select t_as(:'stu'); set role authenticated;
select t_err(format($$select assign_homework(%L, 'x', '', null)$$, :'teen'), 'Tutors only', 'a student cannot give homework');
reset role;

-- storage: the student uploads into his folder of this homework; tutor and parent read it
select t_as(:'teen'); set role authenticated;
insert into storage.objects (bucket_id, name) values ('homework', :'teen' || '/' || :'h1' || '/p1.jpg');
select t_err(format($$insert into storage.objects (bucket_id, name) values ('homework', %L)$$, :'teen' || '/' || gen_random_uuid() || '/x.jpg'),
  'row-level security', 'not into a folder of homework that is not his');
reset role;
select t_as(:'other'); set role authenticated;
select t_err(format($$insert into storage.objects (bucket_id, name) values ('homework', %L)$$, :'teen' || '/' || :'h1' || '/x.jpg'),
  'row-level security', 'nobody else writes into the student''s folder');
select t_ok((select count(*) = 0 from storage.objects where bucket_id = 'homework'), '… nor sees the photos');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok((select count(*) = 1 from storage.objects where bucket_id = 'homework'), 'the tutor sees the answer photo');
reset role;
select t_as(:'par'); set role authenticated;
select t_ok((select count(*) = 1 from storage.objects where bucket_id = 'homework'), 'the parent sees it too');
reset role;

select t_as(:'teen'); set role authenticated;
select t_err(format($$select answer_homework(%L, '', '{}')$$, :'h1'), 'Write an answer', 'an empty answer is refused');
select t_err(format($$select answer_homework(%L, 'x', array[%L])$$, :'h1', 'homework/' || :'stu' || '/' || :'h1' || '/p.jpg'),
  'Wrong file place', 'a file from someone else''s folder is refused');
select answer_homework(:'h1', 'Done, see the photo', array['homework/' || :'teen' || '/' || :'h1' || '/p1.jpg']);
reset role;
select t_ok((select answered_at is not null and cardinality(answer_files) = 1 from homework where id = :'h1'), 'the student answers by photo');
select t_ok((select count(*) = 1 from notifications where user_id = :'tut' and data ->> 'homework_id' = :'h1'), 'the tutor gets a notification');
select t_as(:'tut'); set role authenticated;
select t_err(format($$select cancel_homework(%L)$$, :'h1'), 'already answered', 'answered homework cannot be taken back');
select review_homework(:'h1', 'Well done, check step 3');
reset role;
select t_ok((select reviewed_at is not null and feedback like 'Well done%' from homework where id = :'h1'), 'the tutor writes feedback');
select t_as(:'teen'); set role authenticated;
select t_err(format($$select answer_homework(%L, 'again', '{}')$$, :'h1'), 'already reviewed', 'no new answer after the review');
reset role;
select t_as(:'tut'); set role authenticated;
select assign_homework(:'teen', 'To cancel', '', null) as h2 \gset
select cancel_homework(:'h2');
reset role;
select t_ok((select cancelled_at is not null from homework where id = :'h2'), 'unanswered homework can be taken back (it stays stored)');

\echo '--- Batch 9 (14.4) a task before the lesson'
select t_as(:'tut'); set role authenticated;
select assign_homework(null, 'Watch the video on fractions', 'Ten minutes', null, :'lu', 'before_lesson') as b1 \gset
select assign_homework(null, 'Watch the video on fractions (new link)', 'Ten minutes', null, :'lu', 'before_lesson') as b2 \gset
select t_ok(:'b1' = :'b2', 'one task per lesson: giving it again changes it');
select t_err(format($$select assign_homework(null, 'x', '', null, %L, 'before_lesson')$$, :'ld'), 'already started', 'not for a lesson that has passed');
select t_err(format($$select assign_homework(null, 'x', '', null, null, 'before_lesson')$$), 'Choose the lesson', 'it needs a lesson');
reset role;
select t_ok((select due_at = (select starts_at from lessons where id = :'lu') and student_id = :'teen' and title like '%(new link)'
             from homework where id = :'b1'), 'the task is due when the lesson starts and goes to the lesson''s student');

\echo '--- Batch 9 (13.7) the student''s workspace'
select t_as(:'teen'); set role authenticated;
select student_workspace(:'teen') as ws \gset
select t_ok((:'ws'::jsonb -> 'cards' ->> 'total')::int = 1 and jsonb_array_length(:'ws'::jsonb -> 'homework') = 2,
  'the student sees his cards and homework (not the cancelled one)');
select t_ok(exists (select 1 from jsonb_array_elements(:'ws'::jsonb -> 'lessons') x where x ->> 'id' = :'ld' and (x ->> 'has_notes')::boolean
                    and (x ->> 'has_board')::boolean), '… and his lessons with notes and board');
select t_err(format($$select student_workspace(%L)$$, :'stu'), 'Not allowed', 'not someone else''s workspace');
reset role;
select t_as(:'par'); set role authenticated;
select t_ok(jsonb_array_length(student_workspace(:'teen') -> 'homework') = 2, 'the parent opens the teen''s workspace');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok(jsonb_array_length(student_workspace(:'teen') -> 'lessons') >= 2, 'the tutor opens his student''s workspace');
select t_err(format($$select student_workspace(%L)$$, :'other'), 'Not allowed', '… but not a stranger''s');
reset role;
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t_err(format($$select student_workspace(%L)$$, :'teen'), 'permission denied', 'a visitor cannot ask');
reset role;

\echo '--- Batch 9 Arabic for the new refusals'
select t_ok((select count(*) = 27 from server_texts where id between 1401 and 1427), 'every new refusal has Arabic');
