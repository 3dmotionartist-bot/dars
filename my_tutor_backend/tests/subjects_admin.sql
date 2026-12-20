-- Subjects follow the admin list (20 Dec 2026): Add subject, hidden subjects keep their name.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set admin '00000000-0000-0000-0000-0000000000a1'
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'

\ir ../supabase/migrations/20261220000050_subjects_admin.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'admin', :'stu', :'tut');
delete from tutor_subjects where subject_id in (select id from subjects where id not in
  ('math','english','arabic','physics','chemistry','biology','exams','programming','quran','accounting','french','kids'));
delete from subjects where id not in
  ('math','english','arabic','physics','chemistry','biology','exams','programming','quran','accounting','french','kids');
select coalesce(sum(price_factor), 0) as factors_before from study_levels \gset

\echo '--- 20 Dec subjects: the admin adds a subject'
select t_as(:'stu'); set role authenticated;
select t_err($$select admin_add_subject('العلوم', 'Science')$$, 'Only an admin', 'a student cannot add a subject');
reset role;
select t_as(:'tut'); set role authenticated;
select t_err($$select admin_add_subject('العلوم', 'Science')$$, 'Only an admin', '… nor a tutor');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_add_subject('  العلوم ', 'Science') as sci \gset
select t_err($$select admin_add_subject('', 'History')$$, 'both the Arabic and the English name', 'both names are needed');
select t_err($$select admin_add_subject('التاريخ', '   ')$$, 'both the Arabic and the English name', '… also when one is only spaces');
select t_err($$select admin_add_subject('علوم أخرى', 'SCIENCE')$$, 'already in the list', 'the same English name again is refused (any case)');
select t_err($$select admin_add_subject('العلوم', 'Natural science')$$, 'already in the list', 'the same Arabic name again is refused');
select t_err(format('select admin_add_subject(%L, %L)', repeat('ع', 41), 'Long'), 'at most 40', 'a name over 40 characters is refused');
select admin_add_subject('علوم الحاسوب', 'Computer Science') as cs \gset
select admin_add_subject('علوم.', 'Science.') as sci2 \gset
reset role;
select t_ok(:'sci' = 'science', 'Science gets the id "science"');
select t_ok((select name_ar = 'العلوم' and active and color ~ '^#[0-9A-F]{6}$' and sort = (select max(sort) from subjects where id <> 'science' and id <> 'computer-science' and id <> 'science-2') + 1
               from subjects where id = 'science'), '… with the Arabic name trimmed, shown in the app, a colour of its own, at the end of the list');
select t_ok(:'cs' = 'computer-science', '"Computer Science" gets the id computer-science');
select t_ok(:'sci2' = 'science-2', 'an id already taken gets a number (science-2), never reused');
select t_ok((select sort from subjects where id = 'computer-science') > (select sort from subjects where id = 'science'), 'each new subject goes after the last one');

\echo '--- a tutor can teach the new subject'
select t_as(:'tut'); set role authenticated;
insert into tutor_subjects values (:'tut', 'science');
reset role;
select t_ok(exists (select 1 from tutor_subjects where tutor_id = :'tut' and subject_id = 'science'), 'the tutor adds Science to their subjects');

\echo '--- a hidden subject keeps its name for old bookings and profiles'
update subjects set active = false where id = 'science';
select t_as(:'stu'); set role authenticated;
select t_ok((select name_en = 'Science' and not active from subjects where id = 'science'), 'a student can still read a hidden subject''s name (and that it is hidden)');
select t_ok((select count(*) from subjects) = (select count(*) from subjects where active) + 1, '… so the app can leave it out of its choices');
reset role;
select set_config('request.jwt.claims', '', false);
set role anon;
select t_ok(exists (select 1 from subjects where id = 'science'), 'the website (signed out) reads the same list');
reset role;
select t_ok(exists (select 1 from tutor_subjects where tutor_id = :'tut' and subject_id = 'science'), 'hiding a subject leaves it on the tutor''s profile');
select t_as(:'stu'); set role authenticated;
update subjects set name_en = 'Hacked' where id = 'math';
reset role;
select t_ok((select name_en = 'Math' from subjects where id = 'math'), 'nobody but an admin can change a subject');
select t_ok((select coalesce(sum(price_factor), 0) from study_levels) = :factors_before, 'level price factors are not touched');

-- leave the list as it was for the files after this one
delete from tutor_subjects where subject_id in ('science', 'computer-science', 'science-2');
delete from subjects where id in ('science', 'computer-science', 'science-2');
