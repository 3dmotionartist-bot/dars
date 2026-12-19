# Load test (dars-test only)

Fake students and tutors ("bots") sign in, search tutors, open profiles, book, chat, upload files, stay online and
bounce call-signalling messages, against the separate **dars-test** Supabase project. Nothing touches the live project:
`run.mjs` stops if it sees the live ref, and `setup.sql` refuses to install on a project with real accounts.

1. Once: run every file of `../supabase/migrations`, then `setup.sql`, in the dars-test SQL editor.
2. Once: add repository secrets `DARS_TEST_PUBLISHABLE_KEY` and `DARS_TEST_SECRET_KEY` (dars-test → Project Settings → API Keys).
3. GitHub → Actions → "Load test (dars-test)" → Run workflow. The report is on the run's Summary page (and as an artifact).

Bots are `student-NNN@loadtest.dars.invalid` / `tutor-NNN@loadtest.dars.invalid`, with a new random password every run.
`loadtest_reset()` removes their lessons and chats; the accounts stay for the next run.

Batch 8 (private live channels): the "channels" choice of the workflow says which live channels the bots open:
`public` (builds before batch 8: the "before" run), `both` (batch 8 apps: private first, public beside it for calls)
and `private` (after batch L). For `both` and `private`, dars-test needs the batch 8 migration
(`20261215000036_batch8.sql`) first; the call round trip then uses the private channel of each pair's own chat.

Lesson room (19 Dec, build 87): after the 30 Nov phases, the "room" choice (`pairs;seconds;board messages a second`,
default `5,10,25,50,100;30;5`) puts that many student–tutor pairs in a lesson happening now. Both sides record
attendance, mark the room, read its files, open `dars-call-lesson-<id>` and `dars-room-lesson-<id>` (private, private +
public twin, or public, as the "channels" choice says), draw on the board both ways, ping the call channel, send one
attendance heartbeat and leave. Needs `setup.sql` run again after the build 87 migrations (it adds
`loadtest_room_lessons`). Each run's report is also kept on dars-test in the table `loadtest_reports`.
