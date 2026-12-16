# Dars — test list for batches 4–11 and the Gemini draft (16 Dec 2026)

This list stands alone: the tester does not need any other file. It covers everything new in PR #48–#57: first job, batches 4, 5, 6, 7, 8, 9, 10, 11 and the Gemini lesson-report draft. Same format as `TEST-full-app.md`. Record PASS / FAIL / NOT RUN for each ID; for every FAIL write what you saw (screen, message, time) and, if possible, a screenshot or `adb logcat` lines. Change nothing live yourself; settings changes marked **Owner** are done by Moaaz.

IDs continue after A–F of the full list: G, H, I, J, K, M, N, O, P, Q, R (no L, so it is never mixed up with batch L, the launch batch).

## Before you start

### Which build
- **Batches 4 and 5 are not in build 78.** Build 78 (15 Dec) has batches 6–11 and Gemini. The build after batch 4 was cancelled and the build after batch 5 failed (a network error while downloading Gradle files, not a code error). Moaaz re-runs it: GitHub → Actions → the failed "Build Dars" run on `main` → Re-run failed jobs. Test on **build 79 or later** (Account → version shows the build number) on the Redmi, the tablet, the Windows app and the web app.
- Keep **build 70** (or 69) on the tablet for group R (older builds). If the tablet must run the new build for other groups, do group R first, then update it.

### Devices and who plays whom
| Short name | Device | Plays |
|---|---|---|
| Laptop | Windows app (build 79+), and Chrome for the web app and the admin dashboard | Tutor (tutors teach from a computer: `tutor_lessons_computer_only` is on) |
| Redmi | Android phone over adb, build 79+ | Student |
| Tablet | Android tablet | Parent linked to the student (groups K, M); older build 70 (group R) |
| Admin | Admin dashboard in Chrome on the laptop | The Dars team (an admin account) |

In the Devices column: **2** = needs two devices at once, **3** = three devices, **Admin** = needs the admin dashboard, **Owner** = Moaaz changes a setting in Supabase.

### Test accounts (test accounts only, never real users)
- **Tutor:** approved, teaches at least one subject the student will pick (for example Maths, Syrian curriculum, year 12), working hours that cover the test day.
- **Student:** a test account aged **18 or over** (the Gemini draft is only used with adult test accounts).
- **Parent:** a test account linked to the student and approved.
- **Admin:** an admin account for the dashboard.
- **Second student** (optional, for badges on the search card, H.13).

### Settings that must be on (check before the first test)
| Setting | Where | Must be |
|---|---|---|
| Lesson room | Supabase → Table editor → `app_settings` → `lesson_room` (**Owner**) | `true` (it is now) |
| Public channels kept for older builds | `app_settings` → `realtime_public_fallback` (**Owner**); Supabase → Realtime → Settings → "Allow public access" | `true`; public access **on** |
| Nudge button | Admin → الإعدادات → «زر النكزة في المحادثة» | on |
| AI lesson report draft (Gemini) | Admin → الإعدادات → "AI lesson report draft" | on (for this test round only) |
| AI switch for each person | Tutor and student apps → Account → notification settings → AI switch | on for both (only appears when the admin setting is on) |
| Emails | Admin → الإعدادات → «إرسال البريد الإلكتروني» | **off** (emails are not tested in this round) |
| Tutor start times | Tutor app → Settings → Availability → «Lesson start times» | «Every 15 minutes» (group H/I) |
| Redmi permissions | Android settings → Apps → Dars | Notifications on; "Alarms & reminders" allowed; MIUI **Autostart on**; Battery saver **No restrictions**. Without these, alarms (I.3) may not ring: if so, write FAIL and note the MIUI setting |

### Order of the day (about 2½ hours)
1. Group R with the older build on the tablet (15 min), then update the tablet if needed.
2. Group G and H: set-up and preparation (30 min).
3. Group I: book the lesson 40 minutes ahead and watch the reminders (40 min, do group N chat tests while waiting).
4. Group J: **the 30-minute lesson** (all lesson-room tests in one lesson).
5. Groups K and Q right after the lesson (20 min).
6. Group M: a second short lesson with the same pair (15 min).
7. Groups O and P (30 min). H.12 / K.13 the next day (24-hour reminders).

---

## G. Set-up checks

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| G.1 | Right build everywhere | Account → version on Redmi, tablet, Windows app, web app | Build 79 or later on each new device; build 70 on the tablet for group R | Each device | Must |
| G.2 | Settings in place | Check the table "Settings that must be on" | Every row as listed | Admin + Owner | Must |
| G.3 | Admin dashboard loads | Open every page, including the new «المكتبة» under Quality and الإعدادات | All load, no error panels; الإعدادات shows «إرسال البريد الإلكتروني», «عنوان المُرسِل», «رابط الموقع», «زر النكزة في المحادثة» and "AI lesson report draft" | Laptop · Admin | Must |

## H. Before the lesson: tutor page, booking times, teaching tools prepared (batches 5, 6, 11, 4)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| H.1 | First-lesson text sent for review | Tutor: Edit profile → "What the first lesson looks like" → write up to 1,000 characters → Save | A "sent for review" note shows; over 1,000 characters is refused | Laptop | Must |
| H.2 | First-lesson text shows after approval | Admin approves the tutor's change; student opens the tutor's page | «First lesson» section shows the text under About | 2 (Laptop + Redmi) · Admin | Must |
| H.3 | Record-checked badge on and off | Admin → the tutor → «Record checked» On; student opens the tutor page; then Off | Green «Record checked» badge shows, then goes; tutor cannot set it from the app | 2 · Admin | Must |
| H.4 | 15-minute starts offered | Tutor: Availability → «Every 15 minutes». Student: book this tutor | Times show :00, :15, :30, :45 inside working hours, none overlapping a booked lesson | 2 | Must |
| H.5 | 30-minute and hourly starts | Tutor switches to «Every 30 minutes», then «On the hour»; student reopens booking each time | Only :00/:30, then only :00 starts | 2 | Should |
| H.6 | Reminder choices | Student: Account → notifications → «التذكير والأصوات والبريد»: tick 30 min, untick 24 h, keep 1 h and 10 min; try a 5th time | Saved; a 5th says at most 4 | Redmi | Must |
| H.7 | Reminder sound | Same screen: choose the alarm sound (phone's alarm / ringtone / notification) | Choice saved and used in I.3 | Redmi | Should |
| H.8 | Camera and microphone check | Student and tutor: Account → «فحص الكاميرا والميكروفون»: speak; switch camera and microphone; try «ادخل والكاميرا مغلقة» | Live picture; level bar moves with the voice; switching works; the chosen devices are used in the lesson (J.1) | Redmi, Laptop | Must |
| H.9 | Make a game with all four kinds | Tutor: dashboard → «أدوات التدريس» → «ألعاب واختبارات» → new: title, subject, year; one multiple choice, one true/false, one matching, one spot-the-mistake, each with a «why»; Save; ⋮ → «جرّبها» and hand in | Result shows marks, right answers and the «why» lines | Laptop | Must |
| H.10 | Make a level test | New game, tick «اختبار تحديد مستوى», subject, year, time limit 5 min, Save | Saved as a level test | Laptop | Must |
| H.11 | Lesson-plan templates (14.9) | «خطط الدروس»: open the ready «درس جديد — 60 دقيقة» and save your own copy with 3 steps | Saved; at most 30 steps / 10 hours accepted | Laptop | Must |
| H.12 | Material in «موادي» | «موادي» → new material: a PDF (under 20 MB), subject, year, unit, type | Saved; it opens for the tutor only | Laptop | Must |
| H.13 | Profile stats and badges | Open a tutor with 5+ lessons, 3+ students and 3+ replies (if the test tutor has fewer, write NOT RUN: not enough data) | Profile shows «حضور …٪», «… درس لكل طالب», «يرد خلال …», and «ما يقوله الطلاب» with counts; search card shows up to 2 badges (a badge needs 2 students) | Redmi | Should |

## I. Booking and the countdown (batches 4 and 6). Book about 40 minutes ahead, at a :15 or :45 start, 30 minutes long

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| I.1 | Booked screen | Student books the 30-minute lesson at a quarter-hour start (tutor on «Every 15 minutes») and pays from balance as usual | Tick, a live countdown and «أضف إلى التقويم»; the calendar button opens Google Calendar with the right time; lesson shows at the same time on both apps | 2 | Must |
| I.2 | Details line in notifications | Look at «New lesson booked» (student) and «New booking» (tutor) | Second line shows subject, day and time (Damascus time for the student, tutor's own time zone for the tutor), length, price, how it was paid | 2 | Must |
| I.3 | Alarm with no internet | Redmi: airplane mode before the 30-minute mark; wait | At 30 and 10 minutes before, the phone rings with the chosen sound until opened (even with Dars closed); no duplicate notification when the internet comes back | Redmi | Must |
| I.4 | Reminders while open on the laptop | Laptop: Dars open at 10 minutes before | Reminder shows and sounds in the Windows app | Laptop | Should |
| I.5 | Get-ready card | From 10 minutes before, open the home screen on both | Card at the top: who, countdown, «فحص الكاميرا والميكروفون» and «انضم» | 2 | Must |
| I.6 | Ring at the start | At the start time, Dars open on the laptop and closed on the Redmi | Both get a ringing alert with «Join»; Join opens the lesson room | 2 | Must |
| I.7 | Change time keeps quarter hours | (Before the lesson, optional) student: «Change time» on another booked lesson | Quarter-hour times offered; «Lesson rescheduled» notification has the details line | 2 | Should |

## J. The 30-minute lesson: lesson room and private channels (batches 7, 8, 9, 10, 11, first job)

Tutor on the laptop (Windows app), student on the Redmi. Do the steps in this order; minutes are a guide. If a step fails, note it and go on.

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| J.1 | Room opens (0') | Both press Join | Laptop: board in the middle, video and chat on the right. Redmi: board fills the screen, small video bubble top right; tap it → big call; «Back to the board» returns. Both hear and see each other with the devices chosen in H.8 | 2 | Must |
| J.2 | Private channels in use (1') | Open the call's debug line on either side | Shows `subscribed private+public` | 2 | Must |
| J.3 | Board tools (2') | Laptop: pen, line, arrow, rectangle, circle, highlighter, eraser; 2 colours, 2 widths | Redmi shows each one as it is drawn; eraser removes on both | 2 | Must |
| J.4 | Undo is own only (3') | Redmi draws 2 strokes, then Undo | Only the Redmi's last stroke goes, on both | 2 | Must |
| J.5 | Typed maths (4') | Laptop: text tool → `x² + √9 = ?` with the symbol bar → Add | Same text on the Redmi, symbols correct | 2 | Must |
| J.6 | Laser and reactions (5') | Laptop: laser over the board; both send 👍 and ❓ | Red dot on the Redmi fades after a second; reactions show big on both for 2 s | 2 | Should |
| J.7 | Pages and paper (6') | Laptop: New page → Squared → change to Axes → back to page 1 | Redmi follows to page 2 with axes, then back | 2 | Must |
| J.8 | Photo on the board (7') | Redmi: photo button → take a photo of a notebook page | Appears on both boards | 2 | Must |
| J.9 | PDF together (8') | Laptop: File tab → «Add a PDF or picture» → a 3+ page PDF; turn pages; both write on page 2; go to 3 and back | Redmi switches to the file and follows pages; page 2 keeps both writings | 2 | Must |
| J.10 | Timer (11') | Laptop: Timer → 1 min; try pause, resume, +1 min | Both count down together; at 00:00 both hear a sound and see "Time is up" | 2 | Must |
| J.11 | YouTube together (12') | Laptop: Video tab → paste a YouTube link → Show; use play / pause / ±10 s | Windows app: shows control buttons and «Open on YouTube»; the Redmi's player plays, pauses and jumps with them | 2 | Must |
| J.12 | Camera and screen together (14') | Laptop: Screen tab → «Share the screen» → pick a window | Redmi's Screen tab shows the window while the call still shows the tutor's camera; the picker shows previews of each window and screen (first job) | 2 | Must |
| J.13 | Shared notes (16') | Laptop: «ملاحظات» → type `x² + 3 = 12` with the symbol bar; Redmi adds a line | Each side sees the other's text within a moment | 2 | Must |
| J.14 | Talk-time meter (18') | Talk for a minute, student talks more; tutor taps «المشاركة» | Tutor sees «الطالب …%» (amber under 20%), and the details: talking time each side, board items, letters in notes; **Redmi shows no meter anywhere** | 2 | Must |
| J.15 | Lesson plan in the room (14.9) (19') | Laptop: «الخطة» → «من قالب» → «درس جديد — 60 دقيقة» → ▶ on step 1; tick steps 1 and 2; «حفظ» | Shared timer starts with that step's minutes on both; plan only on the laptop; saved | 2 | Must |
| J.16 | Game in the room (21') | Laptop: «لعبة» → «اختر لعبة» → the game from H.9 | Game opens on the Redmi without answers; student hands in; laptop shows «نتيجة الطالب» live | 2 | Must |
| J.17 | Material from the library (24') | Laptop: file panel → «من موادي أو المكتبة» → the PDF from H.12 | Shows on both screens | 2 | Must |
| J.18 | Reconnect (25') | Redmi: airplane mode 10 s, then off | Call reconnects; board, notes, open tab, page, file and timer all back | 2 | Must |
| J.19 | Leave and come back (27') | Both leave, wait 10 s, Join again | Notes and board still there | 2 | Must |
| J.20 | Tutor leaves: student is told (28') | Tutor leaves the lesson (student stays) | Student sees a message that the tutor left (first job) | 2 | Must |
| J.21 | Normal call from the room (29') | Tutor rejoins; Redmi: «فتح المكالمة العادية» → confirm | Redmi opens the normal call; the laptop reconnects to it | 2 | Must |
| J.22 | Picture and sound for 30 minutes | Over the whole lesson | No drop longer than 10 s, no crash, no freeze on either side | 2 | Must |

## K. After the lesson (batches 5, 9, 10, 11, 4)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| K.1 | Rating sheet | Student opens Dars after the lesson ends | «كيف كان الدرس؟»; one tap on 4 stars sends at once | Redmi | Must |
| K.2 | Badges and comment | Pick 3 badges, try a 4th, write a comment, send | 4th says at most 3; sent | Redmi | Must |
| K.3 | Change later | My lessons → «تم التقييم» on that lesson | Opens with the badges and comment; a change saves | Redmi | Should |
| K.4 | Tutor summary prompt | Tutor home 10 minutes after the end | Asks «اكتب ملخص الدرس»; «اكتبه الآن» opens the report screen | Laptop | Must |
| K.5 | Report with participation | Report screen → participation card → «أضف إلى الملخص» → edit → «إرسال للطالب» | A line like «مشاركة الطالب: تحدّث …%…» is added; nothing goes before Send; student gets the summary | 2 | Must |
| K.6 | Notes and board kept | Student: Lessons → «مساحتي» → Lessons → that lesson | Notes and board show | Redmi | Must |
| K.7 | PDF download | Same lesson → «تنزيل PDF» | PDF opens with the notes and each board page | Redmi | Should |
| K.8 | Homework given and answered | Tutor: My students → the student → «واجب جديد» (due tomorrow). Student answers with text + a photo. Tutor comments and marks reviewed | Notification at each step; answer and photo show for the tutor; comment shows for the student | 2 | Must |
| K.9 | Game as homework | Tutor: student's workspace → «أرسل لعبة واجباً» → the H.9 game + date. Student plays it | Game icon in homework; server marks it; tutor gets a notification and sees the score | 2 | Must |
| K.10 | Review cards | Tutor: «مساحة الطالب» → Cards → «أضف بطاقة» `كتاب` / `book`. Student: «مساحتي» → Cards → review → Good | Card shows front, «أظهر الجواب», 4 buttons; after Good it leaves the list until tomorrow | 2 | Must |
| K.11 | Task before the lesson (14.4, flipped classroom) | Tutor: an upcoming lesson → «مهمة قبل الدرس» `Read page 4` | Student sees it on that lesson's card and can answer it | 2 | Must |
| K.12 | Parent view | Tablet (parent): Family → the student → «مساحة الدراسة» | Homework, cards count and lessons show, read only (no edit buttons) | Tablet | Must |
| K.13 | 24-hour rating reminder (next day) | Close the rating sheet without a star on a second lesson; wait 24 h | Not asked again the same day; one push «كيف كان درسك؟» after 24 h | Redmi | Should |
| K.14 | Tutor summary push | Leave a lesson without a summary for 30 minutes | One push to write the summary | Laptop | Should |

## M. Second short lesson with the same pair (batch 11 carry-over, batch 7 switch)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| M.1 | Unfinished steps come first | Book a 15- or 30-minute lesson with the same student; Join; «الخطة» | Steps 3 onward of the J.15 plan show first, marked «لم تكتمل في الدرس السابق» | 2 | Must |
| M.2 | Lesson room switched off | **Owner** sets `lesson_room` = `false`; both Join | Normal call opens (no room); set back to `true` and Join again → room | 2 · Owner | Should |
| M.3 | Chat call is never the room | After the lesson, start a video call from the chat | Normal call, no room | 2 | Must |

## N. Chat and calls (batches 4, 8, 9) — can be done while waiting in group I

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| N.1 | Messages on the private channel | Send a message each way | Arrives at once | 2 | Must |
| N.2 | Typing | Laptop types in the chat | Redmi shows "typing…" | 2 | Must |
| N.3 | Correction | Student sends `I goed to school`; tutor: message menu → «تصحيح» → `I went to school` | Both see the old text crossed out and the new one in bold | 2 | Must |
| N.4 | Short clip | Redmi: attach → «سجّل مقطعاً قصيراً (دقيقة)» → a few seconds → send | Laptop plays it; recording stops by itself at 60 s | 2 | Should |
| N.5 | Nudge, app open | Chat ⋮ → «نكزة»; try again within a minute | Other device rings (like a call if call alerts are on); second try within a minute is refused with a message | 2 | Must |
| N.6 | Nudge, app closed | Close Dars on the Redmi; nudge from the laptop | Redmi rings or shows a notification | 2 | Must |
| N.7 | Nudge switched off | Admin: «زر النكزة في المحادثة» off; try a nudge; switch back on | Says the nudge is off | 2 · Admin | Should |
| N.8 | Chat call on both channels | Start a video call from the chat (during lesson time); open the debug line | Rings and connects; debug shows `private+public` | 2 | Must |
| N.9 | Decline from the notification | Redmi closed; call it; press Decline on the notification | Laptop stops calling | 2 | Must |
| N.10 | Web call page | Open a meeting link in Chrome | Still connects | 2 | Should |

## O. Live help and duty hours (batch 10)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| O.1 | Duty hours set | Tutor: Settings → «ساعات المناوبة للمساعدة الفورية» → today, a period covering now; «متاح الآن» off | Saved; dashboard shows «أنت في ساعات المناوبة حتى …» | Laptop | Must |
| O.2 | Request reaches a tutor on duty | Student: Live help → the tutor's subject | Shows «معلّمون جاهزون الآن لهذه المادة: 1»; a sent question reaches the laptop although «متاح الآن» is off | 2 | Must |
| O.3 | Do-not-disturb pauses it | Tutor: do-not-disturb 30 min; student reopens Live help | Count 0 and the next duty time if any; turn DND off after | 2 | Must |
| O.4 | Off duty | Tutor: duty period ends before now | Student sees «لا يوجد معلّم جاهز الآن…» | 2 | Should |

## P. Library and level tests (batch 11)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| P.1 | Share a game: the rule shows | Tutor: game ⋮ → «شاركها في المكتبة» | Copyright rule shows; choose «كتبته بنفسي» → «أرسل للمراجعة»; item shows «بانتظار فريق درس» | Laptop | Must |
| P.2 | Admin approves | Admin → «المكتبة» → «بانتظار المراجعة» → «اعتماد» | Tutor notified; student: home → «المكتبة» shows and plays it | 2 · Admin | Must |
| P.3 | Admin rejects with a reason | Share a second game; Admin «رفض» with a reason | Tutor gets the reason | 2 · Admin | Must |
| P.4 | Dars material | Admin → «إضافة مادة من درس» → a PDF, type «أسئلة بكالوريا سابقة», year, subject, year 12 | Shows under «مواد درس»; student opens it from «المكتبة» → «مواد» | 2 · Admin | Must |
| P.5 | Report a library item | Student reports that PDF with a reason | Shows in Admin «عليها بلاغ» and on the Reports page | 2 · Admin | Must |
| P.6 | Remove | Admin removes a library item | Gone from the student's library (hidden, not deleted) | 2 · Admin | Should |
| P.7 | Level test | Share and approve the H.10 test; student: home → «اختبار تحديد المستوى» → same subject and year | Clock counts down from 5:00; level (بداية / متوسط / متقدّم) and advice show; result stays in the list; the tutor sees it in the workspace | 2 · Admin | Must |
| P.8 | Changed item goes back to review | Tutor edits the approved game | Shows «بانتظار المراجعة» again until approved | Laptop · Admin | Should |
| P.9 | Practice room «جرّب الغرفة» (13.7) | Tutor dashboard → «جرّب الغرفة»: draw, notes, timer → «إنهاء التجربة» | Room works with no call; nothing is saved | Laptop | Must |

## Q. Gemini lesson-report draft (test accounts only)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| Q.1 | Draft card needs both switches | AI switch on for the tutor, off for the student; open the report screen; then switch the student on | Card hidden while one is off; shows when both are on | 2 | Must |
| Q.2 | Draft written | Report screen of the J lesson: quick points (Arabic, 2–3 lines) → «اكتب مسودة» | A 60–140 word draft fills the box (what was covered, how the student did, next step); nothing reaches the student | Laptop | Must |
| Q.3 | Personal details removed | Quick points include the student's name, a phone number `0991234567`, an email and a link | Draft has no phone number, email or link, and no name | Laptop | Must |
| Q.4 | Use the draft | «استخدم المسودة ثم عدّلها» → edit → «إرسال للطالب» | Text goes into the summary; student gets only the edited summary | 2 | Must |
| Q.5 | Three tries a lesson | Press «اكتب مسودة» 4 times on the same lesson | 4th is refused with a clear message | Laptop | Should |
| Q.6 | Admin switch off | Admin: "AI lesson report draft" off; reopen the report screen and notification settings | Draft card and AI switches are gone; summary still works. Switch back on only while testing continues | 2 · Admin | Must |

## R. Older builds and web (do first, with build 70 on the tablet)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| R.1 | Old build books | Tablet (build 70) as a student: open the tutor page and book | Books whole hours as before; no crash | Tablet | Must |
| R.2 | Old build in a lesson | Tablet joins a lesson with the laptop (new build) | They talk on the normal call; after 20 s the laptop shows that the other side has not opened the room; board works; no crash | 2 (Laptop + Tablet) | Must |
| R.3 | Old build chat and calls | Message, correction, chat call between tablet and laptop | All work; a correction shows on the old build as a reply starting with ✏️ | 2 | Must |
| R.4 | Old build rating and reminders | Rate a lesson on the tablet; watch a reminder | Old rating box (stars + comment) works; one reminder per time | Tablet | Should |
| R.5 | Old build homework | A game homework on the tablet | Shows as a homework with its title; nothing breaks | Tablet | Should |
| R.6 | Web app | In Chrome (web app, build 79+), repeat J.1, J.11 and J.12 as the tutor | Room opens; YouTube plays on both sides (inside the page); screen + camera works | 2 | Should |

---

## Summary for the tester
- **Two devices at once:** H.2–H.5, I.1, I.2, I.5–I.7, all of J, K.5, K.8–K.11, all of M, N, O.2–O.4, P.2–P.7, Q.1, Q.4, Q.6, R.2, R.3, R.6.
- **Admin dashboard:** G.2, G.3, H.2, H.3, N.7, P.2–P.8, Q.6.
- **Owner (Supabase):** G.2, M.2.
- **Not tested in this round:** emails (off until a Resend key and domain exist), payments (postponed), the load test (owner's step), private-only channels (after batch L).
- **Ready for the next step** when every **Must** is PASS.
