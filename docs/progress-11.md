# Dars batch 11: progress (15–16 Dec 2026)

Teaching tools (14.8, 14.9, 14.10, 14.11). Branch `claude/project-thread-wchqwe`, one PR, not merged. Built on main after batch 10 (PR #53).

No library files and no copyright rule were sent, so the library starts **empty** and a **suggested copyright rule** is used (below). Every other choice is listed under «Choices made for now» so you can change it in review.

## Built
- **14.8 Games for every subject.** Tutor dashboard > «أدوات التدريس» > «ألعاب واختبارات». A game has a title, subject, school year, unit and 1 to 50 questions of four kinds: multiple choice, true / false, matching, and spot the mistake (the tutor writes the lines of a worked answer and marks the wrong one). Each question can have a short «why» shown after the hand-in. The tutor can try a game, share it in the library, or archive it. A game is used three ways:
  - **In the lesson room:** the tutor taps «لعبة» in the top bar, chooses a game; the student plays it on their device; the tutor sees the questions with the answers and, live, the student's score.
  - **As homework:** in the student's workspace «أرسل لعبة واجباً» with a due date. The student plays it from the homework list; the server marks it, the homework is marked answered with the score, and the tutor gets a notification.
  - **Alone** from the library (practice).
- **14.9 Timed lesson plan.** «خطط الدروس»: the tutor keeps plan templates (steps with minutes, up to 30 steps / 10 hours), and three ready templates are offered (new topic 60 min, exercises 45 min, before the exam 90 min). In the lesson room the tutor (only) has «الخطة»: choose a template or start empty, change steps, tick them done, and ▶ on a step starts the shared timer for that step's minutes. The plan is saved for that lesson. **Steps not ticked last time with the same student come first next time**, marked «لم تكتمل في الدرس السابق».
- **14.10 Materials library.** «موادي»: a tutor's own files (PDF or picture, up to 20 MB) or text, by subject, school year (1–12, with scientific / literary for secondary), unit, type (lesson, worksheet, summary, past baccalaureate exam, past ninth-grade exam, other) and exam year. In the room the file panel has «من موادي أو المكتبة» to show one in the lesson. Students open «المكتبة» on their home page; tutors in «أدوات التدريس» > «المكتبة»: search and filter, open, copy into «موادي» (tutors), report. Files are in a **private** storage bucket and open only for their owner, the Dars team, or anyone when the item is approved in the library.
- **Admin dashboard > «المكتبة»** (new page under Quality): four lists (waiting for review, in the library, Dars items, reported) with approve, reject with a reason (sent to the tutor), and remove (hidden, nothing deleted). «إضافة مادة من درس» adds the Dars team's own items (file upload to the library bucket, approved at once). Reports on library items show on the Reports page too.
- **14.11 Level test.** A game marked «اختبار تحديد مستوى» (needs a subject; optional time limit). Students tap «اختبار تحديد المستوى» on their home page, choose subject and year, and take the test; the server marks it and gives a level: بداية (under 40%), متوسط (40–74%), متقدّم (75% and up) with one line of advice. Results stay in the student's list; the tutors who teach the student see them in the workspace. Level tests come from the Dars team or from tutors' shared tests once approved.

## Before you merge
1. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261216000038_batch11.sql` (a copy is in the project files as `dars-batch11/run-in-supabase-batch11.sql`). Safe to run twice, deletes nothing. It adds the table `teach_items` (games, plans and materials in one place), `quiz_results`, `lesson_plans`, `homework.item_id`, the private storage bucket `library` with its rules, the functions the app and dashboard call, a new report type `teach_item`, and Arabic texts 1601 to 1645.
2. CI green on the PR (checks and the Windows build).

## Suggested copyright rule for tutors' uploads (change it in review)
- «موادي» stay private: only the tutor sees them and uses them in their own lessons.
- To share into the library the tutor must choose one: «كتبته بنفسي», or «مادة رسمية منشورة للجميع» (for example past Ministry of Education exam papers). Pages of books, paid summaries or another tutor's work are not allowed.
- Nothing shows to others before the Dars team approves it. A shared item that is changed goes back to «بانتظار المراجعة».
- Anyone signed in can report a library item; the Dars team removes it (archive) when a rights holder complains or it breaks the rule.
The tutor sees this rule in the share box before sending; the dashboard shows it on the Library page.

## Laptop + phone checklist (tutor on the laptop, student on the phone)
1. Laptop (tutor): dashboard > «أدوات التدريس» > «ألعاب واختبارات» > new. Title, subject, year; add one question of each kind (choice, true/false, matching, spot the mistake). Save. Open the ⋮ menu > «جرّبها», answer, hand in: the result shows the marks and the right answers.
2. ⋮ > «شاركها في المكتبة»: the rule shows; choose «كتبته بنفسي» > «أرسل للمراجعة». The item shows «بانتظار فريق درس».
3. Admin dashboard > «المكتبة» > «بانتظار المراجعة»: the game is there. «اعتماد». The tutor gets a notification. Phone (student): home > «المكتبة» > the game shows; play it.
4. Make a second game, share it, and in the dashboard «رفض» with a reason: the tutor gets the reason.
5. Dashboard > «إضافة مادة من درس»: a past baccalaureate PDF (type «أسئلة بكالوريا سابقة», year, subject, year 12). It shows in «مواد درس». Phone: «المكتبة» > «مواد» > open it. Report it from the phone with a reason: it shows in «عليها بلاغ» and on the Reports page.
6. Laptop: make a level test (tick «اختبار تحديد مستوى», subject, year, time limit 5), share, approve in the dashboard. Phone: home > «اختبار تحديد المستوى» > same subject and year > take it: the clock counts down; the level and advice show; the result stays in the list.
7. Laptop: the student's workspace > «أرسل لعبة واجباً» > choose a game and a date. Phone: the homework shows with a game icon; play it; the laptop gets a notification and the workspace shows the score.
8. Both join a test lesson. Laptop: top bar «لعبة» > «اختر لعبة» > a game. Phone: the game opens on the student's side; hand it in; the laptop shows «نتيجة الطالب».
9. Laptop: «الخطة» > «من قالب» > «درس جديد — 60 دقيقة» > ▶ on the first step: the shared timer shows 10:00 on both. Tick the first two steps, «حفظ», leave the lesson. Book/open the next lesson with the same student > «الخطة»: the two unticked steps show first, marked «لم تكتمل في الدرس السابق».
10. Laptop: «موادي» > new material with a PDF. In a lesson: file panel > «من موادي أو المكتبة» > choose it: it shows on both screens.
11. An older build (batch 10) on the phone: the room, homework and workspace work; a game homework shows as a homework with its title; the «لعبة» tab is ignored there (the board stays).

## Choices made for now (change any in review)
1. One store (`teach_items`) for games, plan templates and materials; each has a kind. Up to 500 items per tutor; archive hides, nothing is deleted.
2. School years are the Syrian 1–12 (12 = baccalaureate) with scientific / literary for 10–12; the curriculum is Syrian by default.
3. The library starts empty. Dars items are added from the dashboard and are approved at once; tutors' items need the Dars team's approval, and change → review again.
4. Copyright: the suggested rule above (own work or official public material; report; Dars removes).
5. Answers never go to a student's device: the server sends the questions without answers and marks the hand-in (matching gets part marks per pair). A student can hand in 60 times a day at most.
6. Level bands: under 40% start, 40–74% middle, 75%+ strong. Without a time limit there is no clock; with one, the test is handed in when time ends.
7. Who sees results: the student; the tutor of a game given as homework; the tutors who teach the student see level tests and results of their own games. The server already lets a parent read their child's results, but no parent screen shows them yet.
8. A tutor's own students can play that tutor's games in the lesson (not shared in the library); others only approved library games.
9. The lesson plan is the tutor's only (the student never sees it). Carried steps come from the last lesson with the same student that had a saved plan.
10. In the room the tutor leads the game; the student's score comes back to the tutor live and is saved as a practice result. The «لعبة» and «الخطة» chips sit after «فتح المكالمة العادية» so it never goes out of sight.
11. Room files can come from «موادي» or the library (copied into the lesson's files, as with an upload).
12. Library files: PDF, JPEG, PNG, WebP, up to 20 MB, in a private bucket.

## Not in this batch
- A parent screen for level tests and game results (the server side is ready).
- Ready content in the library (it starts empty until you or tutors add items).

## Tests
- Server: `tests/batch11.sql` (80 checks: games and every question rule, server marking with part marks, homework games, the library, approval, rejection reasons, reporting, copying, the private file rules, level tests and bands, plans and carried steps, limits, Arabic texts, runs twice). Full backend suite: 1242 checks pass.
- Dashboard: `tests/admin_dashboard.test.mjs` adds 8 checks for the Library page (41 in all).
- App: `test/batch11_test.dart` (19 tests: the four kinds of question and their rules, marks and levels, what the student gets, results, plan rules, carried steps, templates, library items, game homework, the room game op, picking a game in the room, the plan step starting the timer, making and trying a game, handing in with questions left, the empty library). Full app suite: 365 tests pass; `flutter analyze` no errors or warnings.

## Time
Started 15 Dec 22:06 Damascus.
