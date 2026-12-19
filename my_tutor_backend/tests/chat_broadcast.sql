-- Chat broadcast (19 Dec 2026): new and changed chat messages go to the two members' private channels.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set tut   '00000000-0000-0000-0000-0000000000c1'

\ir ../supabase/migrations/20261219000049_chat_broadcast.sql

reset role;
select set_config('request.jwt.claims', '', false);
update profiles set status = 'active' where id in (:'stu', :'tut');
update app_settings set value = 'true' where key = 'chat_broadcast';
select id as cv from conversations where student_id = :'stu' and tutor_id = :'tut' \gset
select coalesce(max(id), 0) as rt0 from realtime.messages \gset

\echo '--- 19 Dec chat broadcast: a new message goes to both members'
select t_ok((select value = 'true'::jsonb from app_settings where key = 'chat_broadcast'), 'the switch "chat_broadcast" is on');
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, body) values (:'cv', :'stu', 'broadcast hello') returning id as m1 \gset
reset role;
select t_ok((select count(*) = 2 from realtime.messages where id > :rt0 and event = 'message' and (payload->>'id')::bigint = :m1),
  'one broadcast per member');
select t_ok((select array_agg(topic order by topic) = array['priv:dars-' || :'stu', 'priv:dars-' || :'tut']
               from realtime.messages where id > :rt0 and (payload->>'id')::bigint = :m1),
  '… on "priv:dars-<member>", the private channel each app already has open');
select t_ok((select bool_and(private) from realtime.messages where id > :rt0 and (payload->>'id')::bigint = :m1), '… as private broadcasts');
select t_ok((select payload->>'body' = 'broadcast hello' and payload->>'conversation_id' = :'cv' and payload->>'sender_id' = :'stu'
               and payload ? 'created_at' and payload ? 'client_id' and payload ? 'read_at'
               from realtime.messages where id > :rt0 and (payload->>'id')::bigint = :m1 limit 1),
  '… carrying the saved row, with the same fields as postgres_changes gives older builds');

\echo '--- only the two members may join those channels'
select t_as(:'stu');
select t_ok(realtime_can_join('priv:dars-' || :'stu'), 'the student may join priv:dars-<student>');
select t_ok(not realtime_can_join('priv:dars-' || :'tut'), '… but not the tutor''s channel');
select t_as(:'tut');
select t_ok(realtime_can_join('priv:dars-' || :'tut') and not realtime_can_join('priv:dars-' || :'stu'), 'and the other way round');
reset role;

\echo '--- a message held by the contact filter goes to its sender only'
select coalesce(max(id), 0) as rt1 from realtime.messages \gset
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, body) values (:'cv', :'stu', 'واتساب 0944 555 666') returning id as m2 \gset
reset role;
select t_ok((select blocked from messages where id = :m2), '(the phone number is held)');
select t_ok((select count(*) = 1 and min(topic) = 'priv:dars-' || :'stu' from realtime.messages where id > :rt1 and (payload->>'id')::bigint = :m2),
  'only the sender''s channel gets it, as the read rule of messages says');

\echo '--- "read" ticks go out as message_update'
select coalesce(max(id), 0) as rt2 from realtime.messages \gset
select t_as(:'tut'); set role authenticated;
select mark_conversation_read(:'cv') > 0 as marked \gset
reset role;
select t_ok(:'marked'::boolean, '(the tutor opened the chat)');
select t_ok((select count(*) >= 2 from realtime.messages where id > :rt2 and event = 'message_update' and (payload->>'id')::bigint = :m1
               and payload->>'read_at' is not null),
  'the student hears that the message was read (event message_update, read_at filled in)');
select t_ok((select count(*) = 1 from realtime.messages where id > :rt2 and event = 'message_update' and (payload->>'id')::bigint = :m2),
  'the held message''s update still goes to its sender only');
select coalesce(max(id), 0) as rt3 from realtime.messages \gset
update messages set read_at = read_at where id = :m1;
select t_ok((select count(*) = 0 from realtime.messages where id > :rt3), 'an update that changes nothing sends nothing');

\echo '--- an account that is not active gets nothing'
select coalesce(max(id), 0) as rt4 from realtime.messages \gset
update profiles set status = 'blocked' where id = :'tut';
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, body) values (:'cv', :'stu', 'are you there') returning id as m3 \gset
reset role;
update profiles set status = 'active' where id = :'tut';
select t_ok((select count(*) = 1 and min(topic) = 'priv:dars-' || :'stu' from realtime.messages where id > :rt4 and (payload->>'id')::bigint = :m3),
  'a blocked tutor''s channel gets no broadcast');

\echo '--- the switch: off = no broadcasts (apps use postgres_changes again)'
update app_settings set value = 'false' where key = 'chat_broadcast';
select coalesce(max(id), 0) as rt5 from realtime.messages \gset
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, body) values (:'cv', :'stu', 'switch off') returning id as m4 \gset
reset role;
select t_ok((select count(*) = 0 from realtime.messages where id > :rt5), 'with chat_broadcast = false nothing is broadcast');
select t_ok((select count(*) = 1 from messages where id = :m4), '… and the message is saved as usual');
update app_settings set value = 'true' where key = 'chat_broadcast';

\echo '--- a Realtime failure never stops a message'
alter function realtime.send(jsonb, text, text, boolean) rename to send_ok;
create function realtime.send(payload jsonb, event text, topic text, private boolean default true) returns void
language plpgsql as $$ begin raise exception 'realtime down'; end $$;
select t_as(:'stu'); set role authenticated;
insert into messages (conversation_id, sender_id, body) values (:'cv', :'stu', 'still saved') returning id as m5 \gset
reset role;
drop function realtime.send(jsonb, text, text, boolean);
alter function realtime.send_ok(jsonb, text, text, boolean) rename to send;
select t_ok((select count(*) = 1 from messages where id = :m5), 'with realtime.send failing, the message is still saved');

\echo '--- older builds are not touched'
select t_ok(not has_function_privilege('authenticated', 'chat_broadcast_message()', 'execute'), 'nobody can call the trigger function directly');
select t_ok((select count(*) = 1 from pg_trigger where tgrelid = 'messages'::regclass and tgname = 'messages_broadcast'), 'the trigger is on messages');
select t_ok(exists (select 1 from pg_policy where polrelid = 'messages'::regclass and polname = 'party_read'),
  'the read rule of messages (used by postgres_changes for older builds) is unchanged');
