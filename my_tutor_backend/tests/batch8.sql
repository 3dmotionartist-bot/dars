-- Batch 8 (15 Dec 2026, file 10): who may join which private live channel.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set stu2  '00000000-0000-0000-0000-0000000000b2'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set tut2  '00000000-0000-0000-0000-0000000000c2'
\set admin '00000000-0000-0000-0000-0000000000a1'
\set room  'kqzpt-mwhra-bcdeg-xyzab'

reset role;
insert into conversations (student_id, tutor_id) values (:'stu', :'tut')
  on conflict (student_id, tutor_id) do update set flagged = conversations.flagged returning id as cv \gset
-- the call rules (lesson time only) are not what is tested here: add the call message without them
set session_replication_role = replica;
insert into messages (conversation_id, sender_id, kind, body) values (:'cv', :'tut', 'call', 'video:' || :'room');
set session_replication_role = origin;
insert into lessons (student_id, tutor_id, starts_at, duration_min, mode, status, price, commission, created_at)
  values (:'stu', :'tut', now() + interval '50 days 2 hours', 60, 'online', 'confirmed', 20, 3, now()) returning id as lb \gset

\echo '--- Batch 8 (file 10) my own channels'
select t_as(:'stu'); set role authenticated;
select t_ok(realtime_can_join('dars-' || :'stu'), 'I may join my own chat and notification channel');
select t_ok(realtime_can_join('dars-wallet-' || :'stu'), '… and my own wallet channel');
select t_ok(not realtime_can_join('dars-' || :'tut'), 'nobody else''s');
select t_ok(not realtime_can_join('dars-wallet-' || :'tut'), 'nobody else''s wallet');
select t_ok(not realtime_can_join('something-else'), 'an unknown channel is refused');
select t_ok(not realtime_can_join(null) and not realtime_can_join(''), 'no name is refused');

\echo '--- Batch 8 (file 10) typing, chat calls and lessons'
select t_ok(realtime_can_join('dars-typing-' || :'cv'), 'the student of a chat may join its typing channel');
select t_ok(realtime_can_join('dars-call-' || :'room'), 'the student may join a call started in the chat');
select t_ok(realtime_can_join('dars-room-' || :'room'), '… and its room channel');
select t_ok(not realtime_can_join('dars-call-abcde-fghij-klmno-zzzzz'), 'a call room that no chat of mine has is refused');
select t_ok(realtime_can_join('dars-call-lesson-' || :'lb'), 'the student may join the lesson''s call');
select t_ok(realtime_can_join('dars-room-lesson-' || :'lb'), '… and the lesson room');
select t_ok(not realtime_can_join('dars-call-lesson-not-a-uuid'), 'a broken lesson room name is refused');
select t_ok(not realtime_can_join('dars-call-' || repeat('a', 200)), 'a very long name is refused');
select t_ok(not realtime_can_join('dars-call-bad;room'), 'a room with other characters is refused');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok(realtime_can_join('dars-typing-' || :'cv') and realtime_can_join('dars-call-' || :'room')
            and realtime_can_join('dars-room-lesson-' || :'lb'), 'the tutor may join the same three');
reset role;
select t_as(:'stu2'); set role authenticated;
select t_ok(not realtime_can_join('dars-typing-' || :'cv'), 'another student may not join the chat''s typing channel');
select t_ok(not realtime_can_join('dars-call-' || :'room'), '… nor its call');
select t_ok(not realtime_can_join('dars-call-lesson-' || :'lb'), '… nor the lesson''s call');
select t_ok(not realtime_can_join('dars-room-lesson-' || :'lb'), '… nor the lesson room');
reset role;
select t_as(:'tut2'); set role authenticated;
select t_ok(not realtime_can_join('dars-call-' || :'room'), 'another tutor may not join the call');
reset role;
select t_as(:'admin'); set role authenticated;
select t_ok(not realtime_can_join('dars-call-lesson-' || :'lb'), 'not even an admin joins a lesson call');
reset role;
select set_config('request.jwt.claims', '', false);
set role anon;
select t_err($$select realtime_can_join('dars-x')$$, 'permission denied', 'a signed-out app cannot ask');
reset role;

\echo '--- Batch 8 (file 10) the rules Realtime asks (realtime.messages)'
insert into realtime.messages (topic, event, payload) values ('dars-call-' || :'room', 'hello', '{}'), ('dars-call-other-room-zz', 'hello', '{}');
select t_as(:'stu'); set role authenticated;
select set_config('realtime.topic', 'dars-call-' || :'room', false) is not null as set_topic \gset
select t_ok((select count(*) from realtime.messages) > 0, 'a member reads the private call channel');
insert into realtime.messages (topic, event, payload) values ('dars-call-' || :'room', 'offer', '{}');
select set_config('realtime.topic', 'dars-call-other-room-zz', false) is not null as set_topic \gset
select t_ok((select count(*) from realtime.messages) = 0, 'a channel that is not mine shows nothing');
select t_err($$insert into realtime.messages (topic, event, payload) values ('dars-call-other-room-zz', 'offer', '{}')$$,
  'row-level security', 'and I cannot send on it');
reset role;
select t_as(:'stu2'); set role authenticated;
select set_config('realtime.topic', 'dars-call-' || :'room', false) is not null as set_topic \gset
select t_ok((select count(*) from realtime.messages) = 0, 'someone outside the chat reads nothing on the call channel');
select t_err(format($$insert into realtime.messages (topic, event, payload) values (%L, 'offer', '{}')$$, 'dars-call-' || :'room'),
  'row-level security', 'and cannot send on it');
reset role;
select set_config('realtime.topic', '', false) is not null as set_topic \gset

\echo '--- Batch 8 (file 10) the public channels stay on until batch L'
select t_ok((select value = 'true'::jsonb from app_settings where key = 'realtime_public_fallback'), 'public channels beside the private ones: on');
select t_as(:'stu'); set role authenticated;
select t_ok((select value = 'true'::jsonb from app_settings where key = 'realtime_public_fallback'), 'a signed-in app can read the switch');
reset role;
select t_ok(exists (select 1 from pg_indexes where indexname = 'messages_call_body'), 'call rooms are found by an index');
