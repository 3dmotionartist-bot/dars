# Dars batch 8: progress (15 Dec 2026)

Private live channels and private call rooms (file 10). One PR, not merged. Built on batch 9 (PR #51).

## Built
- **Server rules for private channels** (Supabase Realtime Authorization, policies on `realtime.messages`). Who may join:
  - `dars-<my id>`, `dars-wallet-<my id>`: my own chat, notification and wallet updates. Only me.
  - `dars-typing-<chat>`: "typing…" of one chat. Only that chat's student and tutor.
  - `dars-call-lesson-<lesson>`, `dars-room-lesson-<lesson>`: a lesson's call and lesson room. Only that lesson's student and tutor.
  - `dars-call-<room>`, `dars-room-<room>`: a call started in a chat. Only the two people of the chat that has that call message.
  - Anything else, signed-out apps and other people are refused. An admin account is not let into calls either.
- **The app opens every live channel private first.**
  - Calls, lesson rooms and typing: the private channel and the public one of the same name are open together. Each message goes on both with one id, and a message heard on both is used once. So a batch 8 app still talks to an older build, which only knows the public channel.
  - My own updates and wallet: private only; the public channel opens only if the server refuses the private one (for example before the migration is run).
  - The call's debug line now shows which channels are in (`subscribed private+public`).
- **Setting `realtime_public_fallback`** (true for now): the public channels stay open beside the private ones. At batch L the Dars team sets it to false; apps then open private channels only.
- **Load test:** the existing load test (Actions → "Load test (dars-test)") has a new "channels" choice: `public` (before), `both` (batch 8 apps), `private` (after batch L).

## Before you merge
1. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261215000036_batch8.sql` (safe to run twice, deletes nothing). Run batch 9's migration first if you have not yet. It adds the function `realtime_can_join`, the two rules on `realtime.messages`, an index to find a call's chat by its room, and the setting `realtime_public_fallback` = true.
2. Keep Supabase > Realtime > Settings > "Allow public access" **on** until batch L. Older builds and the web call page still use public channels.
3. CI green on the PR (checks and the Windows build).

## Load test (your step, the last open one)
The dars-test secrets and the Nov 30 scripts are already in the repo (`my_tutor_backend/loadtest`). On dars-test:
1. dars-test SQL editor: run the batch 9 migration, then the batch 8 migration.
2. GitHub → Actions → "Load test (dars-test)" → Run workflow on `main`, channels = `public` (the "before" run).
3. Run it again with channels = `both` (what batch 8 apps do), and once with `private` (after batch L).
4. Compare the three reports (Summary page of each run): connected, messages lost, delivery delay, call round trip, DB connections. Send me the three summaries if you want me to read them.

## Laptop + phone checklist (tutor on the laptop, student on the phone, both on the new build)
1. Both: sign in. Send a chat message each way: it arrives at once (my updates channel, private).
2. Laptop: type in the chat; the phone shows "typing…".
3. Laptop: start a video call from the chat; the phone rings and answers. Open the call's debug line: it shows `private+public`.
4. Both: Join a test lesson; the lesson room works (board, notes, files) as in batch 9.
5. Phone: hang up and decline the next call from the notification's Decline button: the laptop stops calling.
6. An older build (batch 7 or before) on another phone: chat, call and lesson with the laptop still work.
7. A call link opened in the web call page: it still connects (public channel).

## Choices made for now (change any in review)
1. Older builds: new apps open the private and the public channel together (private first) until batch L; the setting `realtime_public_fallback` switches the public ones off.
2. My own updates and wallet: private only, public only if the server refuses (they carry no messages between two apps).
3. Call rooms are checked by the chat's call message (`video:`, `voice:`, `meet:`), lesson rooms by the lesson. A call link opened by someone outside the chat works only through the public channel, so only until batch L.
4. Parents and admins are not let into call, room or typing channels.

## Open for batch L (not in this batch)
- The web call page (`my_tutor_call/index.html`) and Android's notification Decline button still use the public channel. Before public access is switched off they need the signed-in user (or a room token from the server).
- Switch "Allow public access" off and set `realtime_public_fallback` = false after `min_app_build` is raised.

## Tests
- App: `test/batch8_test.dart` (10 tests: the message id, a message heard twice used once, what the screen hears when one channel fails, the wiring of every channel, the setting). Full app suite passes; `flutter analyze` no errors or warnings.
- Server: `tests/batch8.sql` (35 checks: my own channels, typing, chat calls, lessons, other students, tutors, admins, signed-out apps, reading and sending on `realtime.messages`, the setting, the index, runs twice). Full backend suite passes.
