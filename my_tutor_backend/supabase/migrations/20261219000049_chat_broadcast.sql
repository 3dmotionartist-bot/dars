-- Chat broadcast (19 Dec 2026): chat messages reach the app as private broadcasts, not through the database's
-- live change feed ("postgres_changes").
--   Why: the load test on build 87 showed chat is the first thing to slow down at 200 people online. With
--   postgres_changes, Realtime checks every new message against every connected person (the read rule of
--   "messages"), so the work grows with the number of people online. A broadcast goes straight to the people
--   it is for.
--   How: after a message is saved (or its "read" / "deleted" / contact-filter fields change), the server sends it
--   on the private channel of each of the chat's two members, "priv:dars-<member id>". That is the channel each
--   app already keeps open for its own updates; realtime_can_join lets only that member in (batch 8 rules on
--   realtime.messages, unchanged here). One channel per person, not per chat: someone with 40 chats would
--   otherwise hold 40 channels, and Supabase caps the channels of one connection.
--   Who gets what (the same as the read rule of "messages"):
--     - a message held by the contact filter (blocked) goes to its sender only;
--     - a member whose account is not active gets nothing.
--   Older builds: nothing changes for them. "messages" stays in the live change feed (publication
--   supabase_realtime), so they keep receiving through postgres_changes until min_app_build is raised.
--   Switch: setting "chat_broadcast" (true / false), true here. New builds read it at each start: true = chat by
--   broadcast; false = back to postgres_changes like older builds (no app release needed). With false the server
--   also stops sending the broadcasts.
-- Run BEFORE merging the pull request. Safe to run more than once; changes no data.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. The switch (on)
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('chat_broadcast', 'true'::jsonb) on conflict (key) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Send each new or changed message to the two members
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function chat_broadcast_message() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  conv record;
  member uuid;
  ev text := case when tg_op = 'INSERT' then 'message' else 'message_update' end;
  row_json jsonb;
begin
  if tg_op = 'UPDATE' and new is not distinct from old then return null; end if;
  if coalesce((select value #>> '{}' from app_settings where key = 'chat_broadcast'), 'true') = 'false' then
    return null;
  end if;
  select c.student_id, c.tutor_id into conv from conversations c where c.id = new.conversation_id;
  if not found then return null; end if;
  row_json := to_jsonb(new);
  foreach member in array array[conv.student_id, conv.tutor_id] loop
    continue when member is null;
    -- Held by the contact filter: only the sender sees it (read rule of "messages").
    continue when new.blocked and member is distinct from new.sender_id;
    -- Blocked / removed accounts read nothing.
    continue when not exists (select 1 from profiles p where p.id = member and p.status = 'active');
    -- A Realtime hiccup must never stop a chat message from being saved: the app's safety-net reload
    -- picks the message up anyway.
    begin
      perform realtime.send(row_json, ev, 'priv:dars-' || member::text, true);
    exception when others then
      raise warning 'chat_broadcast_message: % (message %)', sqlerrm, new.id;
    end;
  end loop;
  return null;
end $$;
revoke execute on function chat_broadcast_message() from public, anon, authenticated;

do $$
begin
  if to_regprocedure('realtime.send(jsonb,text,text,boolean)') is null then
    raise notice 'realtime.send not found: chat broadcast trigger skipped (apps stay on postgres_changes)';
    update app_settings set value = 'false'::jsonb where key = 'chat_broadcast';
    return;
  end if;
  execute 'drop trigger if exists messages_broadcast on messages';
  execute 'create trigger messages_broadcast after insert or update on messages
             for each row execute function chat_broadcast_message()';
end $$;
