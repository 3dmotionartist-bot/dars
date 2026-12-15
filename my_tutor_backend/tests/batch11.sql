-- Batch 11 (16 Dec 2026): teaching tools — one content store for games, plans and materials; the library;
-- level tests; each lesson's plan with steps carried over.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set kid   '00000000-0000-0000-0000-000000000b11'
\set par   '00000000-0000-0000-0000-000000000b12'
\set other '00000000-0000-0000-0000-000000000b13'
\set tut3  '00000000-0000-0000-0000-000000000c13'
select extract(year from now())::int as yr \gset

reset role;
insert into auth.users (id, email, phone, raw_user_meta_data) values
  (:'kid', null, '+963900000111', '{"full_name":"Batch Eleven Student","role":"student"}'),
  (:'par', null, '+963900000112', '{"full_name":"Batch Eleven Parent","role":"parent"}'),
  (:'other', null, '+963900000113', '{"full_name":"Batch Eleven Other","role":"student"}'),
  (:'tut3', null, '+963900000114', '{"full_name":"Batch Eleven Tutor","role":"tutor"}');
update profiles set birth_year = :yr - 15 where id in (:'kid', :'other');
update profiles set birth_year = :yr - 40 where id = :'par';
insert into parent_links (student_id, parent_id, code, status, approved_at) values (:'kid', :'par', 'BATCH11P', 'approved', now());
update profiles set role = 'admin' where id = :'admin';
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', now() - interval '7 days', 60, 'online', 'delivered', 20, 3, now() - interval '9 days') returning id as l_old \gset
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'kid', :'tut', now() + interval '2 days', 60, 'online', 'confirmed', 20, 3, now() - interval '1 day') returning id as l_new \gset

\echo '--- Batch 11 (14.8) games: the tutor makes one'
select t_as(:'tut'); set role authenticated;
select save_teach_item('{"kind":"quiz","title":"الكسور — لعبة","subject_id":"math","grade":7,"unit":"الكسور","body":{"questions":[
  {"t":"mc","q":"1/2 + 1/4 = ?","choices":["2/6","3/4","1/8"],"answer":1,"why":"4/4 = 1 → 2/4 + 1/4"},
  {"t":"tf","q":"0.5 = 1/2","answer":true},
  {"t":"match","q":"صل","pairs":[["1/2","0.5"],["1/4","0.25"],["3/4","0.75"]]},
  {"t":"fix","q":"أين الخطأ؟","lines":["2x + 4 = 10","2x = 14","x = 7"],"answer":1,"why":"2x = 6"}]}}'::jsonb) as q1 \gset
select t_ok((select count(*) = 1 from jsonb_array_elements(my_teach_items('quiz')) e where e->>'id' = :'q1'), 'a tutor saves a game with the four kinds of question');
select t_ok((select jsonb_array_length(e->'body'->'questions') = 4 from jsonb_array_elements(my_teach_items('quiz')) e where e->>'id' = :'q1'),
  '… and reads it back with its answers');
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[{"t":"mc","q":"?","choices":["a"],"answer":0}]}}')$$,
  '2 to 6 choices', 'a multiple-choice question with one choice is refused');
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[{"t":"mc","q":"?","choices":["a","b"],"answer":5}]}}')$$,
  'Mark the right answer', 'an answer outside the choices is refused');
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[{"t":"match","pairs":[["a","1"],["b","1"]]}]}}')$$,
  'must all be different', 'a matching question with two equal right sides is refused');
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[{"t":"fix","q":"?","lines":["a","b"]}]}}')$$,
  'Mark the line', 'spot the mistake needs the wrong line');
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[]}}')$$, 'Add 1 to 50 questions', 'a game with no question is refused');
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[{"t":"essay","q":"?"}]}}')$$, 'Unknown kind of question', 'an unknown kind is refused');
select t_err($$select save_teach_item('{"kind":"quiz","title":"","body":{"questions":[{"t":"tf","q":"?","answer":true}]}}')$$, 'Write a title', 'a game needs a title');
-- changing it keeps the id and the kind
select save_teach_item(jsonb_build_object('id', :'q1', 'kind', 'plan', 'title', 'الكسور', 'subject_id', 'math', 'grade', 7,
  'body', (select e->'body' from jsonb_array_elements(my_teach_items('quiz')) e where e->>'id' = :'q1')));
select t_ok((select e->>'kind' = 'quiz' and e->>'title' = 'الكسور' from jsonb_array_elements(my_teach_items()) e where e->>'id' = :'q1'),
  'changing an item keeps its kind');
reset role;
select t_as(:'other'); set role authenticated;
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","body":{"questions":[{"t":"tf","q":"?","answer":true}]}}')$$, 'Tutors only', 'a student cannot make games');
select t_ok(jsonb_array_length(my_teach_items()) = 0, 'a student has no items');
select t_err($$select * from teach_items$$, 'permission denied', 'nobody reads the store directly');
select t_err(format($$select quiz_for_play(%L)$$, :'q1'), 'Item not found', 'a private game cannot be played by someone else');
reset role;
select t_as(:'kid'); set role authenticated;
select t_ok(jsonb_array_length(quiz_for_play(:'q1')->'questions') = 4, '… but the tutor''s own student can play it (in the lesson room)');
reset role;
select t_as(:'tut3'); set role authenticated;
select t_err(format($$select save_teach_item(jsonb_build_object('id', %L, 'kind', 'quiz', 'title', 'mine now', 'body', '{"questions":[{"t":"tf","q":"?","answer":true}]}'::jsonb))$$, :'q1'),
  'Item not found', 'another tutor cannot change it');
reset role;

\echo '--- Batch 11 (14.8) a game as homework: the server marks it'
select t_as(:'tut'); set role authenticated;
select assign_quiz_homework(:'kid', :'q1', now() + interval '3 days') as hw \gset
select t_err(format($$select assign_quiz_homework(%L, %L)$$, :'other', :'q1'), 'Not your student', 'only to the tutor''s own students');
reset role;
select t_ok((select item_id = :'q1' and title = 'الكسور' from homework where id = :'hw'), 'the homework points at the game');
select t_ok(exists (select 1 from notifications where user_id = :'kid' and data->>'homework_id' = :'hw'), 'the student gets a notification');
select t_as(:'kid'); set role authenticated;
select t_ok((select e->>'item_id' = :'q1' from jsonb_array_elements(student_workspace(:'kid')->'homework') e where e->>'id' = :'hw'),
  'the workspace says which homework is a game');
select quiz_for_play(:'q1', :'hw') as play \gset
select t_ok(position('"answer"' in :'play') = 0 and position('"pairs"' in :'play') = 0 and position('why' in :'play') = 0,
  'the questions come without answers');
select t_ok((select jsonb_array_length(((:'play')::jsonb)->'questions'->2->'right') = 3), 'the matching question comes as two lists');
select t_err(format($$select submit_quiz(%L, '[1,true]', %L::uuid)$$, :'q1', '00000000-0000-0000-0000-000000000000'), 'Not your homework', 'a homework that is not mine is refused');
select submit_quiz(:'q1', '[1, false, ["0.5","0.75","0.25"], 1]'::jsonb, :'hw') as res \gset
select t_ok((((:'res')::jsonb)->>'score')::numeric = 2.33 and (((:'res')::jsonb)->>'percent')::int = 58 and ((:'res')::jsonb)->>'kind' = 'homework',
  'the server marks it: right, wrong, matching 1 of 3, right = 2.33 of 4 (58%)');
select t_ok(((:'res')::jsonb)->'marks'->0->>'why' <> '' and ((:'res')::jsonb)->'marks'->1->>'answer' = 'true',
  '… and gives back each right answer with its explanation');
reset role;
select t_ok((select answered_at is not null and answer_text like '%58%%' from homework where id = :'hw'), 'the homework is marked answered with the score');
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'homework_id' = :'hw' and data->>'body_ar' like '%58%%'), 'the tutor is told the score');

\echo '--- Batch 11 (14.10) the library: shared items wait for the Dars team'
select t_as(:'tut'); set role authenticated;
select t_err(format($$select share_teach_item(%L, 'mine')$$, :'q1'), 'Choose why', 'sharing needs a reason it may be shared');
select share_teach_item(:'q1', 'own');
reset role;
select t_ok((select library = 'pending' and rights = 'own' and rights_at is not null from teach_items where id = :'q1'), 'a shared item waits for the Dars team');
select t_as(:'kid'); set role authenticated;
select t_ok(jsonb_array_length(library_items()) = 0, 'nothing shows in the library before it is approved (the library starts empty)');
reset role;
select t_as(:'tut'); set role authenticated;
select t_err(format($$select admin_review_teach_item(%L, true)$$, :'q1'), 'Admins only', 'a tutor cannot approve his own item');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok((select count(*) = 1 from jsonb_array_elements(admin_library_items('pending')) e where e->>'id' = :'q1'), 'the dashboard lists it as waiting');
select t_err(format($$select admin_review_teach_item(%L, false, '')$$, :'q1'), 'Write the reason', 'refusing needs a reason');
select admin_review_teach_item(:'q1', true);
reset role;
select t_ok(exists (select 1 from notifications where user_id = :'tut' and data->>'item_id' = :'q1'), 'the tutor is told it is in the library');
select t_as(:'other'); set role authenticated;
select t_ok((select count(*) = 1 from jsonb_array_elements(library_items('quiz', 'math', 7)) e where e->>'id' = :'q1'), 'now anyone finds it by subject and school year');
select t_ok((select e->'body'->>'count' = '4' and e->'body'->'questions' is null from jsonb_array_elements(library_items('quiz')) e where e->>'id' = :'q1'),
  '… a student sees the number of questions, not the answers');
select t_ok(jsonb_array_length(library_items('quiz', 'physics')) = 0 and jsonb_array_length(library_items(null, null, 9)) = 0, 'the filters work');
select t_ok((select count(*) = 1 from jsonb_array_elements(library_items(null, null, null, null, null, 'كسور')) e), 'search by title or unit');
select submit_quiz(:'q1', '[1, true, ["0.5","0.25","0.75"], 1]'::jsonb) as res2 \gset
select t_ok((((:'res2')::jsonb)->>'percent')::int = 100 and ((:'res2')::jsonb)->>'kind' = 'practice' and ((:'res2')::jsonb)->>'band' is null,
  'a library game played alone is practice, all right = 100%');
select t_err(format($$select copy_teach_item(%L)$$, :'q1'), 'Tutors only', 'a student cannot copy it');
select report_teach_item(:'q1', 'this is copied from a book');
select t_err(format($$select report_teach_item(%L, 'again please')$$, :'q1'), 'already reported', 'one open report a person');
reset role;
select t_as(:'tut3'); set role authenticated;
select t_ok((select e->'body'->'questions' is not null from jsonb_array_elements(library_items('quiz')) e where e->>'id' = :'q1'), 'a tutor sees the whole game to use it');
select copy_teach_item(:'q1') as q1copy \gset
select t_ok((select e->>'title' = 'الكسور' and e->>'library' = 'no' from jsonb_array_elements(my_teach_items()) e where e->>'id' = :'q1copy'), 'a tutor copies a library game into his own');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok((select (e->>'reports')::int = 1 from jsonb_array_elements(admin_library_items('reported')) e where e->>'id' = :'q1'), 'the dashboard shows the report');
reset role;
-- a change sends it back to the Dars team
select t_as(:'tut'); set role authenticated;
select save_teach_item(jsonb_build_object('id', :'q1', 'kind', 'quiz', 'title', 'الكسور 2', 'subject_id', 'math', 'grade', 7,
  'body', (select e->'body' from jsonb_array_elements(my_teach_items('quiz')) e where e->>'id' = :'q1')));
reset role;
select t_ok((select library = 'pending' from teach_items where id = :'q1'), 'a shared item that changes waits for the Dars team again');

\echo '--- Batch 11 (14.10) materials and their files'
select t_as(:'tut'); set role authenticated;
select t_err($$select save_teach_item('{"kind":"material","title":"ورقة","subject_id":"math","body":{}}')$$, 'Add a file or write the text', 'a material needs a file or a text');
select t_err($$select save_teach_item('{"kind":"material","title":"ورقة","file_path":"library/00000000-0000-0000-0000-0000000000c2/x/a.pdf"}')$$,
  'not in your folder', 'a file in someone else''s folder is refused');
select save_teach_item(jsonb_build_object('kind', 'material', 'title', 'ورقة عمل الكسور', 'subject_id', 'math', 'grade', 7, 'material_type', 'worksheet',
  'file_path', 'library/' || :'tut' || '/abc/worksheet.pdf', 'file_name', 'worksheet.pdf')) as m1 \gset
reset role;
insert into storage.objects (bucket_id, name) values ('library', :'tut' || '/abc/worksheet.pdf');
select t_as(:'other'); set role authenticated;
select t_ok(not exists (select 1 from storage.objects where bucket_id = 'library'), 'a private material''s file cannot be read by others');
select t_err($$insert into storage.objects (bucket_id, name) values ('library', 'dars/x/a.pdf')$$, 'row-level security', 'a student cannot put files in the library');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok(exists (select 1 from storage.objects where bucket_id = 'library'), 'its owner can read it');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_save_library_item('{"kind":"material","title":"بكالوريا علمي — رياضيات 2023","subject_id":"math","grade":12,"track":"scientific",
  "material_type":"exam_bac","exam_year":2023,"file_path":"library/dars/e1/bac-2023.pdf","file_name":"bac-2023.pdf"}'::jsonb) as m2 \gset
select t_err($$select admin_save_library_item('{"kind":"material","title":"x","file_path":"library/someone/x.pdf"}')$$, 'library folder', 'the Dars team''s files go in the dars folder');
reset role;
insert into storage.objects (bucket_id, name) values ('library', 'dars/e1/bac-2023.pdf');
select t_as(:'other'); set role authenticated;
select t_ok((select count(*) = 1 from jsonb_array_elements(library_items('material', 'math', 12, 'exam_bac')) e where e->>'id' = :'m2'),
  'a Dars item is in the library at once (past baccalaureate exams by subject and year)');
select t_ok((select count(*) = 1 from storage.objects where bucket_id = 'library'), '… and its file can be read; the tutor''s private one still cannot');
reset role;

\echo '--- Batch 11 (14.11) level tests'
select t_as(:'tut'); set role authenticated;
select t_err($$select save_teach_item('{"kind":"quiz","title":"x","level_test":true,"body":{"questions":[{"t":"tf","q":"?","answer":true}]}}')$$,
  'needs a subject', 'a level test needs its subject');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_save_library_item('{"kind":"quiz","title":"تحديد المستوى — رياضيات الصف السابع","subject_id":"math","grade":7,"level_test":true,"time_limit_min":20,
  "body":{"questions":[{"t":"tf","q":"1","answer":true},{"t":"tf","q":"2","answer":true},{"t":"tf","q":"3","answer":true},{"t":"tf","q":"4","answer":true}]}}'::jsonb) as lt \gset
reset role;
select t_as(:'kid'); set role authenticated;
select t_ok((select count(*) = 1 from jsonb_array_elements(library_items('quiz', 'math', 7, null, true)) e where e->>'id' = :'lt'), 'the student finds the level test for his subject and year');
select t_ok((quiz_for_play(:'lt')->>'time_limit_min')::int = 20, 'it comes with its time limit');
select t_ok((submit_quiz(:'lt', '[true, true, true, false]')->>'band') = 'strong', '75% = strong');
select t_ok((submit_quiz(:'lt', '[true, true, false, false]')->>'band') = 'middle', '50% = middle');
select t_ok((submit_quiz(:'lt', '[true, null]')->>'band') = 'start', '25% (unanswered count as wrong) = start');
select t_err(format($$select submit_quiz(%L, '{"a":1}')$$, :'lt'), 'could not be read', 'answers that are not a list are refused');
select t_ok((select count(*) = 4 from jsonb_array_elements(quiz_results_of(:'kid'))), 'the student sees all his results');
reset role;
select t_as(:'par'); set role authenticated;
select t_ok((select count(*) = 4 from jsonb_array_elements(quiz_results_of(:'kid'))), 'the parent sees them too');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok((select count(*) = 4 and bool_and(e->>'kind' in ('level', 'homework')) from jsonb_array_elements(quiz_results_of(:'kid')) e),
  'the student''s tutor sees the level tests and his own game');
reset role;
select t_as(:'tut3'); set role authenticated;
select t_err(format($$select quiz_results_of(%L)$$, :'kid'), 'Not allowed', 'a tutor who does not teach him sees nothing');
reset role;
select t_as(:'other'); set role authenticated;
select t_ok((select count(*) = 1 and bool_and(e->>'kind' = 'practice') from jsonb_array_elements(quiz_results_of(:'other')) e), 'another student has only his own result');
select t_err(format($$select quiz_results_of(%L)$$, :'kid'), 'Not allowed', '… and cannot read the first student''s');
select t_err($$select * from quiz_results$$, 'permission denied', 'the results table itself cannot be read');
reset role;

\echo '--- Batch 11 (14.9) lesson plans: templates, timed steps, carried over'
select t_as(:'tut'); set role authenticated;
select save_teach_item('{"kind":"plan","title":"درس جديد — 60 دقيقة","body":{"steps":[{"title":"مراجعة","min":10},{"title":"شرح","min":20},{"title":"تمارين","min":20},{"title":"ملخص وواجب","min":10}]}}'::jsonb) as plan1 \gset
select t_ok((select count(*) = 1 from jsonb_array_elements(my_teach_items('plan'))), 'a tutor saves a plan template');
select t_err($$select save_teach_item('{"kind":"plan","title":"x","body":{"steps":[{"title":"a","min":0}]}}')$$, '1 to 180 minutes', 'a step needs its minutes');
select t_err($$select save_teach_item('{"kind":"plan","title":"x","body":{"steps":[{"title":"a","min":180},{"title":"b","min":180},{"title":"c","min":180},{"title":"d","min":180}]}}')$$,
  '10 hours at most', 'a plan longer than 10 hours is refused');
select save_lesson_plan(:'l_old', '[{"id":"s1","title":"مراجعة","min":10,"done":true},{"id":"s2","title":"شرح الكسور","min":20,"done":true},
  {"id":"s3","title":"تمارين","min":20,"done":false},{"id":"s4","title":"واجب","min":10}]'::jsonb);
select t_ok(jsonb_array_length(lesson_plan(:'l_old')->'steps') = 4 and (lesson_plan(:'l_old')->>'saved')::boolean, 'the lesson''s plan is saved');
select t_ok((select jsonb_agg(e->>'title' order by o) = '["تمارين","واجب"]'::jsonb and bool_and((e->>'carried')::boolean) and not bool_or((e->>'done')::boolean)
             from jsonb_array_elements(lesson_plan(:'l_new')->'carried') with ordinality x(e, o)),
  'the next lesson with the same student gets the unfinished steps, marked as carried over');
select t_ok(lesson_plan(:'l_new')->>'carried_from' = :'l_old' and not (lesson_plan(:'l_new')->>'saved')::boolean, '… and says which lesson they come from');
select t_err(format($$select save_lesson_plan(%L, '[{"title":"","min":5}]')$$, :'l_new'), 'Write every step', 'every step needs a title');
reset role;
select t_as(:'kid'); set role authenticated;
select t_err(format($$select lesson_plan(%L)$$, :'l_old'), 'Lesson not found', 'the plan is the tutor''s: the student cannot read it');
select t_err(format($$select save_lesson_plan(%L, '[]')$$, :'l_old'), 'Lesson not found', '… nor change it');
select t_err($$select * from lesson_plans$$, 'permission denied', 'the plans table itself cannot be read');
reset role;

\echo '--- Batch 11 archive and Arabic'
select t_as(:'tut'); set role authenticated;
select archive_teach_item(:'plan1');
select t_ok(jsonb_array_length(my_teach_items('plan')) = 0, 'an archived item leaves "mine"');
reset role;
select t_ok((select archived_at is not null from teach_items where id = :'plan1'), '… and is kept, not deleted');
select t_ok((select count(*) = 45 from server_texts where id between 1601 and 1645), 'every new refusal has Arabic');
