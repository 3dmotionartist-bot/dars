# Dars batch 10: progress (15 Dec 2026)

Lesson report and live help (14.5, 14.6, 14.7). Branch `claude/project-thread-uf2t4r`, one PR, not merged. Built on main after batch 8 (PR #52).

The detailed item file for batch 10 was not in the repo, so each item was built from its line in the feature list and the batch plan; every choice is listed below so you can change it in review.

## Built
- **29 (14.6) Participation meter.** In the lesson room the tutor (only) sees a chip «المشاركة» in the top bar. Once people talk it shows the student's share of the talking, e.g. «الطالب 35%», amber when under 20%. A tap opens the details: talking time of each side, items added to the board, letters typed in the shared notes. The student never sees it. Every minute and on leaving, the tutor's app saves the totals for that lesson.
- **Lesson report screen.** «اكتب ملخص الدرس» on a past lesson now opens a full screen instead of the small box. It has the summary (goes to the student and parent, as before), the participation card with «أضف إلى الملخص» (adds one line such as «مشاركة الطالب: تحدّث 35% من وقت الحديث، أضاف 7 على اللوح، كتب 90 حرفاً في الملاحظات.»), and the AI draft card (only when AI is switched on). Nothing is sent until the tutor presses «إرسال للطالب».
- **30 (14.7) Duty hours.** Tutor settings > «ساعات المناوبة للمساعدة الفورية»: weekly hours, set like working hours (days can be left with no duty). During those hours live-help requests reach the tutor by themselves, as if «متاح الآن» were on. Do-not-disturb still pauses them. The dashboard shows «أنت في ساعات المناوبة حتى …» while on duty. Live help stays on the current call.
- **Live help for the student.** The live-help screen shows how many tutors are ready now for the chosen subject, or, when none is, when the next duty hours start.
- **28 (14.5) AI lesson report: switched OFF, no provider.** Everything around it is ready and stays off: a setting `ai_report_enabled` (false), a consent switch for each account (shown in notification settings only once the setting is on), a place for the draft on each lesson, and the draft card in the report screen (shows only when the setting is on and both student and tutor agreed). Nothing is recorded and nothing is sent anywhere. The step that turns lesson audio into a draft is not built: it needs the provider you choose.

## Before you merge
1. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261215000037_batch10.sql` (safe to run twice, deletes nothing). It adds the table `tutor_duty_slots` and its functions (`set_duty_hours`, `tutor_on_duty`, `live_help_now`), sends live-help requests to tutors on duty too (`create_live_request`), adds the table `lesson_participation` and its functions, the AI switch (`ai_report_enabled` = off), the consent column `profiles.ai_report_ok`, the draft columns on `lessons`, `lesson_report_info`, and Arabic texts 1501 to 1503.
2. CI green on the PR (checks and the Windows build).

## What you choose later for the AI draft (nothing needed to merge)
1. An AI provider whose service works from Syria and that can turn speech into text and write a short summary.
2. A monthly spending limit with that provider.
3. Its key, added by you as a Supabase secret (never in chat or in the repo).
4. Then: the step that records lesson audio (only when both sides agreed), sends it, writes the draft and deletes the audio, and turning `ai_report_enabled` on.

## Laptop + phone checklist (one round: tutor on the laptop, student on the phone)
1. Laptop (tutor): Settings > «ساعات المناوبة للمساعدة الفورية». Add today with a period that covers now, save. The card shows the hours. Make sure «متاح الآن» is off.
2. Laptop: the dashboard shows «أنت في ساعات المناوبة حتى …: تصلك الطلبات الفورية.»
3. Phone (student): Live help > pick a subject the tutor teaches. The screen shows «معلّمون جاهزون الآن لهذه المادة: 1». Send a short question. The laptop gets the request although «متاح الآن» is off.
4. Laptop: turn on do-not-disturb for 30 minutes. Phone: the count goes to 0 (go back and open Live help again) and shows when the next duty starts if there is one. Turn do-not-disturb off.
5. Laptop: change the duty period to end before now, save. Phone: «لا يوجد معلّم جاهز الآن…».
6. Both: join a test lesson with sound. Laptop: the top bar shows «المشاركة», then a percent after a few seconds of talking. Let the student talk more: the percent goes up. Tap it: the details show talking time, board and notes.
7. Phone: add a shape to the board and type in «ملاحظات». Laptop: the details count them. The phone shows no meter anywhere.
8. Leave the lesson on both after at least one minute. Laptop: Lessons > that lesson > «اكتب ملخص الدرس». The report screen shows the participation card. Tap «أضف إلى الملخص», add a line, «إرسال للطالب». The phone gets the summary as before.
9. Account > notification settings on both: no AI switch shows (AI is off).
10. An older build (batch 8) on the laptop: the summary box, the room and live help work as before; nothing breaks.

## Choices made for now (change any in review)
1. Duty hours turn requests on by themselves in those hours; do-not-disturb pauses them; «متاح الآن» still works at any time. The public "available now" dot on the tutor's profile is unchanged (only «متاح الآن»).
2. Duty hours use the tutor's own time zone (the same one as working hours), up to 28 periods a week.
3. The meter counts talking when the call's sound level is 0.02 or more, once a second; a gap longer than 3 seconds counts as 3 (the app was asleep). Board: only new items count (moves and deletions don't). Notes: only added letters count.
4. Under 20% student share is shown in amber. The numbers are for the tutor only; they reach the student only if the tutor adds the line to the summary.
5. Rejoining the same lesson adds to the totals (each time in the room is saved apart and summed). The tutor's app saves; the student's app saves nothing.
6. AI: off, nothing recorded; both sides must switch it on; the draft is never sent by itself, the tutor copies it into the summary and edits it.

## Tests
- App: `test/batch10_test.dart` (12 tests: talking time and the level, gaps, board and notes counting, saving and reading totals, the report line in both languages, both ways of reading the sound level, duty periods and their end, when requests reach a tutor, the meter chip in the room for the tutor only, the report screen with participation, AI off, AI on without and with both agreeing, and a server without batch 10). Full app suite passes; `flutter analyze` no errors or warnings.
- Server: `tests/batch10.sql` (duty hours: who can set them, limits, on and off duty, requests reach tutors on duty and not during do-not-disturb, ready now and next duty; participation: only the lesson's tutor saves, limits, totals summed, nobody reads the table directly; AI switch off by default, consent, the draft hidden unless on and both agreed; Arabic texts; runs twice). Full backend suite passes.

## Time
Started 15 Dec about 08:00 Damascus.
