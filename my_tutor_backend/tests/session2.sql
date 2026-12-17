-- Session 2 fixes (17 Dec 2026): do not disturb keeps the available switch; the library refusal carries its reason.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set admin '00000000-0000-0000-0000-0000000000a1'

reset role;
update profiles set status = 'active' where id in (:'tut', :'admin');

\echo '--- Session 2 (O.3) do not disturb keeps "available now" as the tutor left it'
select t_as(:'tut'); set role authenticated;
select set_availability(false);
select set_availability(false, 0, 30);
reset role;
select t_ok((select not available_now and dnd_until between now() + interval '29 minutes' and now() + interval '31 minutes'
             from tutor_profiles where user_id = :'tut'), 'switch off + 30 minutes of quiet: still off, quiet for 30 minutes');
select t_as(:'tut'); set role authenticated;
select set_availability(true, 0, 30);
reset role;
select t_ok((select available_now and dnd_until > now() from tutor_profiles where user_id = :'tut'), 'switch on + quiet: still on');
select t_as(:'tut'); set role authenticated;
select set_availability(true, 2);
reset role;
select t_ok((select available_now and dnd_until between now() + interval '119 minutes' and now() + interval '121 minutes'
             from tutor_profiles where user_id = :'tut'), 'older builds: two arguments in hours still work');
select t_as(:'tut'); set role authenticated;
select set_availability(true);
reset role;
select t_ok((select available_now and dnd_until is null from tutor_profiles where user_id = :'tut'), 'older builds: one argument clears the quiet time');
select t_ok(not has_function_privilege('anon', 'set_availability(boolean, integer, integer)', 'execute'), 'a signed-out caller cannot use it');

\echo '--- Session 2 (P.3) the refusal reason reaches the tutor in English too'
select t_as(:'tut'); set role authenticated;
select save_teach_item('{"kind":"quiz","title":"Session 2 game","subject_id":"math","grade":7,"body":{"questions":[{"t":"mc","q":"1+1?","choices":["1","2"],"answer":1}]}}'::jsonb) as qi \gset
select share_teach_item(:'qi', 'own');
reset role;
select t_as(:'admin'); set role authenticated;
select admin_review_teach_item(:'qi', false, 'copied from a book');
reset role;
select t_ok((select body like '%Reason: copied from a book%' and data->>'body_ar' like '%السبب: copied from a book%' and data->>'type' = 'library'
             from notifications where user_id = :'tut' and data->>'item_id' = :'qi' order by id desc limit 1),
  'the notice says why, in English and in Arabic');
select t_ok((select library = 'rejected' and review_note = 'copied from a book' from teach_items where id = :'qi'), '… and the item is marked not added');
delete from notifications where data->>'item_id' = :'qi';
delete from teach_items where id = :'qi';
update tutor_profiles set available_now = true, dnd_until = null where user_id = :'tut';
select set_config('request.jwt.claims', '', false);
