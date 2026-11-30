# Load test (dars-test only)

Fake students and tutors ("bots") sign in, search tutors, open profiles, book, chat, upload files, stay online and
bounce call-signalling messages, against the separate **dars-test** Supabase project. Nothing touches the live project:
`run.mjs` stops if it sees the live ref, and `setup.sql` refuses to install on a project with real accounts.

1. Once: run every file of `../supabase/migrations`, then `setup.sql`, in the dars-test SQL editor.
2. Once: add repository secrets `DARS_TEST_PUBLISHABLE_KEY` and `DARS_TEST_SECRET_KEY` (dars-test → Project Settings → API Keys).
3. GitHub → Actions → "Load test (dars-test)" → Run workflow. The report is on the run's Summary page (and as an artifact).

Bots are `student-NNN@loadtest.dars.invalid` / `tutor-NNN@loadtest.dars.invalid`, with a new random password every run.
`loadtest_reset()` removes their lessons and chats; the accounts stay for the next run.
