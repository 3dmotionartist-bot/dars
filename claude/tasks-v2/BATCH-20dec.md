# Batch "20 Dec" — what was done (PR A: items 1-6, PR B: items 7-11)

Migrations, run in this order in the Supabase SQL editor BEFORE merging: `20261220000052_batch20dec_a.sql`, then
`20261220000053_batch20dec_b.sql`. Both are safe to run twice and delete no data. No edge function changed (no redeploy).

## Part A
1. Price filter (3.1). Cause: the Tutors tab is built at app start (kept alive in the tab stack), before the profile
   arrives, and copied a level and curriculum into the filters: "2 filters" and tutors without that level/curriculum
   dropped out (0 results). Now nothing is pre-set; prices and the price filter use the student's own level (server,
   unchanged since build 83); the list searches again when the profile's level arrives; the filter sheet opens on the
   root navigator; the two buttons have names (screen readers / browser automation). Old builds (≤ 92) keep the old
   behaviour until updated.
2. Admin blink (10.2): a save no longer deletes the menu counts; they refresh in the background.
3. Weekly jobs: `dars-weekly-parent-summary` is unscheduled and its function returns 0; the one Friday job saves the
   report once and sends push + (when e-mail is on) e-mail from that same report. Second run that day: nothing.
4. Admin "Today": first page after sign-in, `admin_today()` read only. Failed calls = call connections the app
   reports from this build on (app_errors context 'call'); missed calls = the existing "Missed call" notices.
   Crash reports have no page of their own: they are listed on Today.
5. Subjects after PR 68 (report only): build 91 is PR 69's build and does NOT have PR 68; build 92 is the first with
   it. Live list today = the same 12 subjects the old builds know, all shown, so every build shows them the same.
   Old builds (≤ 91): a NEW subject added in Admin shows as "Math" on tutor cards/lessons (old fallback), a hidden one
   is still offered, renames don't show. Advice: add or hide no subject until min_app_build is 92 or more.
6. Clean-up: analyzer 17 → 5 infos; 28 unused app texts removed (old card / BNPL payment texts and others).
   Left as risky (behaviour could change, list only): context used after await in login_screen 254,
   live_call_screen (Join after permission), transfer_screens 261, booking_screen 596/601.

## Part B
7. Share my profile: link `https://3dmotionartist-bot.github.io/dars/tutor/?id=<id>`; Android App Link opens the app
   (new builds); page `my_tutor_tutor/` published at /tutor/ reads `public_tutor_card()` (name, photo, subjects,
   lowest price, rating, hours; nothing else). Preview image is the same for every tutor: GitHub Pages is a static
   site, so it cannot put each tutor's name/photo in the preview. Per-tutor previews need a small server (e.g. the
   Cloudflare worker planned for launch).
8. Start checklist: `tutor_checklists()`; card on tutor home; "Profile ready" % in Admin → Tutors.
9. Data saver: per device; low = ≤200 kbit/s and 240p; voice = voice + board only (both sides). Chat videos already
   load only on tap. Data used per lesson = WebRTC transport bytes of that lesson's connections.
10. Report a problem: `problem_reports`, private bucket `problem-shots`, `report_problem()` blanks passwords /
    tokens / keys (app and server). Admin → Problems + Today.
11. Export: `admin_export_month(kind, month)`, Admin → Export (CSV with BOM, formula-safe cells, SYP at today's rate).
