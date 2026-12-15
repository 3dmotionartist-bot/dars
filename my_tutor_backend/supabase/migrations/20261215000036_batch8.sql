-- Batch 8 (15 Dec 2026, file 10): private live channels and private call rooms.
--   Today every live channel is public: anyone who knows a channel's name can join it. Supabase Realtime
--   Authorization lets a channel be "private": the app opens it with private: true and Realtime asks these
--   rules (policies on realtime.messages) whether the signed-in person may read or send on it.
--   Who may join which channel:
--     dars-<my id>, dars-wallet-<my id>   my own chat / notification and wallet updates: only me
--     dars-typing-<chat id>               "typing…" of one chat: the student and the tutor of that chat
--     dars-call-lesson-<lesson id>,
--     dars-room-lesson-<lesson id>        a lesson's call and lesson room: the lesson's student and tutor
--     dars-call-<room>, dars-room-<room>  a call started from a chat: the two people of the chat that has
--                                         the call message ("video:<room>", "voice:<room>", "meet:<room>")
--   Setting "realtime_public_fallback" (true / false), true for now (owner choice, 15 Dec): new apps open the
--   private channel AND the public one of the same name, so they still talk to older builds, which only know
--   the public one. Batch L raises min_app_build, then the Dars team sets it to false and switches
--   "Allow public access" off in Supabase > Realtime settings (an owner step; nothing here changes it).
-- Safe to run more than once; deletes no data. Older app versions do not use any of it.

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. May the signed-in person join this channel?
-- ─────────────────────────────────────────────────────────────────────────────
create or replace function realtime_can_join(p_topic text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  t text := coalesce(p_topic, '');
  room text;
begin
  if me is null or t = '' or length(t) > 120 then return false; end if;
  if t = 'dars-' || me::text or t = 'dars-wallet-' || me::text then return true; end if;
  if t like 'dars-typing-%' then
    room := substring(t from 13);
    if room !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
    return exists (select 1 from conversations c where c.id = room::uuid and me in (c.student_id, c.tutor_id));
  end if;
  if t like 'dars-call-%' then
    room := substring(t from 11);
  elsif t like 'dars-room-%' then
    room := substring(t from 11);
  else
    return false;
  end if;
  if room like 'lesson-%' then
    return is_lesson_member(substring(room from 8));
  end if;
  if room !~ '^[a-zA-Z0-9-]{8,64}$' then return false; end if;
  return exists (
    select 1 from messages m join conversations c on c.id = m.conversation_id
     where m.kind = 'call' and m.body in ('video:' || room, 'voice:' || room, 'meet:' || room)
       and me in (c.student_id, c.tutor_id));
end $$;
revoke execute on function realtime_can_join(text) from public, anon;
grant execute on function realtime_can_join(text) to authenticated;

-- Finding a call's chat by its room, quickly (call messages only; their body is at most 70 characters).
create index if not exists messages_call_body on messages (body) where kind = 'call';

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. The rules Realtime asks for private channels (receive = select, send = insert)
-- ─────────────────────────────────────────────────────────────────────────────
do $$
begin
  if to_regclass('realtime.messages') is null then
    raise notice 'realtime.messages not found: private channel rules skipped';
    return;
  end if;
  execute 'drop policy if exists "dars private channels read" on realtime.messages';
  execute 'create policy "dars private channels read" on realtime.messages for select to authenticated
             using (public.realtime_can_join(realtime.topic()))';
  execute 'drop policy if exists "dars private channels send" on realtime.messages';
  execute 'create policy "dars private channels send" on realtime.messages for insert to authenticated
             with check (public.realtime_can_join(realtime.topic()))';
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. The switch for the public channels beside the private ones (on until batch L)
-- ─────────────────────────────────────────────────────────────────────────────
insert into app_settings (key, value) values ('realtime_public_fallback', 'true'::jsonb) on conflict (key) do nothing;
