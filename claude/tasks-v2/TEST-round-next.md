# Dars — test list for the next tester round (build 87, 18 Dec 2026)

This list stands alone: the tester does not need any other file. It has three parts:

- **Part 1 (groups AA–AH):** the new fixes of the open-items PR (security review of PR #62, the live contact mask, failed-load screens, delete a whole game or material, rating reminder text), the retests of PR #64, and every earlier test that failed and was fixed or was never run.
- **Part 2 (groups S–Z):** the 69 tests for the build 83 fixes (PR #62). None of them has been run yet. They are copied here from `TEST-build83-fixes.md` (PR #63), with the changes this PR makes marked **(changed)**.

Same format as `TEST-full-app.md` and `TEST-batches4-11.md`. Record PASS / FAIL / NOT RUN for each ID; for every FAIL write what you saw (screen, message, time) and, if possible, a screenshot or `adb logcat` lines. Change nothing live yourself.

**Who does what:** steps marked **Owner** are Moaaz's (Supabase, GitHub, the push redeploy, the probe script). Steps marked **Moaaz signs in** need a password or sign-in that only Moaaz has: he signs the device in, or gives the tester the test account in person, never in a chat. The tester never types a real user's password.

IDs in part 1 use two letters (AA, AB …) so they never mix with the A–Z IDs of the earlier lists.

## Before you start

### Which build
- **Build 87 or later** on the Redmi, the Windows app and the web app (Account → version shows the build number). Build 87 is the first build with the open-items PR. If another PR was merged first, the number is higher: GitHub → Releases shows "Dars test build N".
- **Build 86 on the tablet first**, for group AB (older builds). Update the tablet to build 87 after AB.4.
- The server part (the open-items SQL) is live before the merge, so older builds already get the server checks.

### Owner steps, in this order
| When | Step | Needed before |
|---|---|---|
| Before the round | Redeploy the `push-notifications` edge function (see `STEPS.md` of the open-items folder) | AG.6, V.2, V.3 |
| Right after build 87 is out (do AB.1–AB.3 and group Z first only if the tester is ready then) | Run `2-run-after-release-close-public-realtime.sql` (raises the minimum app build to 87 and closes the public channels), switch off "Allow public access" in Supabase Realtime settings, run the probe: it must say **CLOSED** | AB.4, AB.5, AG.4 |

### Devices and who plays whom
| Short name | Device | Plays |
|---|---|---|
| Laptop | Windows app (build 87+), and Chrome for the web app and the admin dashboard | Tutor |
| Redmi | Android phone over adb, build 87+ | Student |
| Tablet | Android tablet, build 86 for group AB, then build 87+ | Parent, second student or the child account |
| Admin | Admin dashboard in Chrome on the laptop (**Moaaz signs in**) | The Dars team |

In the Devices column: **2** = two devices at once, **3** = three devices, **Admin** = the admin dashboard, **Owner** = Moaaz does a step, **Moaaz signs in** = needs a password only Moaaz has.

### Test accounts (test accounts only, never real users; **Moaaz signs in** each device)
- **Tutor:** approved, two subjects, working hours over the test day, prices for two study levels.
- **Student:** 18 or over, some Dars balance, study level set.
- **Child account:** under 18, linked to a parent (for AG.4).
- **Parent:** linked to the student (K.12).
- **Admin:** for the dashboard.

### Order of the day (about 4 hours, can be split over two days)
1. AB.1–AB.3 with build 86 on the tablet (15 min), then the Owner closes Realtime, then AB.4–AB.5.
2. AA set-up (10 min).
3. Part 2 groups S, X, U (50 min). Book lessons A (in 20 minutes) and B (tomorrow) for group T.
4. AC and part 2 group T around lesson A (45 min).
5. AD failed-load screens (20 min), AE delete (15 min), AF rating text (5 min).
6. AG retests of PR #64 (25 min), part 2 groups V, W, Y (55 min).
7. AH earlier tests (40 min). AF.3 the next day.

---

# Part 1

## AA. Set-up checks

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AA.1 | Right build everywhere | Account → version on every device | Build 87+ (tablet: 86 until AB.4) | Each device | Must |
| AA.2 | Push function redeployed | **Owner** confirms the redeploy of `push-notifications` is done | Owner says done (date and time) | Owner | Must |
| AA.3 | Admin dashboard loads | Open every page | All load, no error panels | Admin · Moaaz signs in | Must |

## AB. Older builds and closing the public channels

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AB.1 | Old build sends a file and a voice note | Tablet (build 86) sends a PDF and a voice note to the laptop | Both arrive and open on the new build | 2 | Must |
| AB.2 | Old build board text is masked | Tablet (build 86) joins a lesson with the laptop; in the room, add board text `call 0991234567` | The laptop (new build) shows `call •••` on the board, not the number | 2 | Must |
| AB.3 | Old build lesson | Same lesson: talk and draw for a minute | Works as before, no crash | 2 | Must |
| AB.4 | Old build asked to update (after the Owner closes Realtime) | Open Dars on the tablet (build 86) | It asks to update to the new build | Tablet · Owner | Must |
| AB.5 | Probe says CLOSED | **Owner** runs `node realtime_probe.mjs` (see `STEPS.md`) | Ends with **CLOSED** | Owner | Must |

If the Owner closed Realtime before AB.1–AB.3 and group Z were run, write NOT RUN for them: old builds must update anyway. Now update the tablet to build 87+.

## AC. Security fixes of the open-items PR

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AC.1 | **A program can't be sent as a file** (review 1) | On the laptop, copy any `.exe` (for example `notepad.exe`) and rename the copy `notes.pdf`. Send it in the chat | Refused with «هذا النوع من الملفات غير مسموح» / "This file type is not allowed"; nothing reaches the other side | Laptop | Must |
| AC.2 | **No program file at all** (review 1) | Chat → attach a file: look for `setup.exe`, `run.bat` or `x.js` | The picker does not offer them; if one gets through, it is refused with the same message | Laptop | Must |
| AC.3 | Real files still work | Send a real PDF, a photo, a Word file and a voice note each way | All send and open | 2 | Must |
| AC.4 | **Hidden right-to-left mark removed** (review 7) | On the laptop, in PowerShell, in a folder with any PDF `a.pdf`: `Copy-Item a.pdf ("report" + [char]0x202E + "gpj.pdf")`. In Explorer the copy looks like `reportfdp.jpg`. Send it in the chat | Both sides show `reportgpj.pdf` (no hidden mark, the real type at the end); it opens as a PDF | 2 | Must |
| AC.5 | **A brief join doesn't block the no-show** (review 2) | Student joins lesson A's room **1 minute** after the start and leaves after **1 minute**. After start + 15 min the tutor presses "No-show" | The no-show is **accepted** (1 minute is not attendance) | 2 | Must |
| AC.6 | **An early join doesn't count** (review 2) | On another lesson: student opens the room 10 minutes before the start and leaves 6 minutes before it. Tutor reports a no-show after start + 15 min | Accepted | 2 | Must |
| AC.7 | **2 minutes inside the lesson counts** (review 2) | Student stays in the room **3 minutes** after the start, then leaves. Tutor reports a no-show after start + 15 min | Refused: «دخل الطالب هذا الدرس، فلا يمكن تسجيله غائباً»; the lesson stays Confirmed | 2 | Must |
| AC.8 | **Board text masked live** (item 7) | Tutor in the room: text tool → `0991234567 واتساب` → Add | The student's board shows `••• •••` at once; the tutor sees the masked text and a note that contact details were hidden | 2 | Must |
| AC.9 | **Shared notes masked live** (item 7) | Student types `my number 0 9 9 1 2 3 4 5 6 7` in «ملاحظات» | Within a second the tutor sees `my number •••`; the student's own box is masked too, with the same note | 2 | Must |
| AC.10 | Ordinary maths still shows | Board text and notes: `x² + 3 = 12`, `2024`, `15 + 27` | Shown as typed, nothing masked | 2 | Must |
| AC.11 | Settings history hides secrets (review 6) | Admin → الإعدادات → the TURN password row | Shows who changed it and when, never the value | Admin | Must |

Covered by automated tests only (no tester step, because the app has no button for them): the server refuses a tutor's cancel after the lesson started (review 4) and caps a closed-package refund at what the student paid (review 5).

## AD. Failed load shows an error, never an empty list

Do these on the Redmi (student) and the laptop (tutor). "No internet" means Wi-Fi off and mobile data off, or a VPN that blocks the server.

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AD.1 | **Lessons with no internet, first time** | Sign out, **Moaaz signs in** again with the internet on, then go offline before opening Lessons; pull to refresh | «تعذّر التحميل», a short line to check the internet, and «حاول مجدداً». Never «لا توجد دروس هنا» | Redmi · Moaaz signs in | Must |
| AD.2 | **Lessons kept from last time** | Open Lessons online (list shows), close the app, go offline, open the app again | The old list shows with a banner «تعذّر تحديث القائمة، وهذه آخر نسخة محفوظة.» and «حاول مجدداً» | Redmi | Must |
| AD.3 | **Notifications** | Same as AD.1 and AD.2 on the notifications screen | Error with «حاول مجدداً», or the saved list with the banner; never «لا توجد إشعارات» | Redmi | Must |
| AD.4 | **«مساحتي»** | Offline: open «مساحتي» (never opened before on this phone), then open one that was opened online before | First: the error with «حاول مجدداً». Second: the saved copy with the banner. Never an empty «مساحتي» | Redmi | Must |
| AD.5 | Tutor lessons | Laptop offline: open the tutor's lessons | Error or saved list with banner, never the empty text | Laptop | Must |
| AD.6 | «حاول مجدداً» works | Go online, press «حاول مجدداً» | The list loads and the banner goes | Redmi | Must |
| AD.7 | Real empty still says empty | A new student account with no lessons, online | «لا توجد دروس هنا» shows (the empty text only when the load worked) | Redmi · Moaaz signs in | Should |

## AE. Delete a whole game or material

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AE.1 | **Delete a game** | Tutor → «أدوات التدريس» → «ألعاب» → a test game's ⋮ → «حذف» | A box asks first; after yes the game is gone from the list and a note says it was deleted | Laptop | Must |
| AE.2 | **Delete a material** | «موادي» → a test PDF's ⋮ → «حذف» → yes | Gone from the list; it no longer opens from the room's file panel | Laptop | Must |
| AE.3 | Cancel keeps it | ⋮ → «حذف» → cancel | Nothing changes | Laptop | Should |
| AE.4 | Game used as homework | Delete a game that was sent as homework | Gone from the tutor's list; the student's homework still shows with its title and result | 2 | Must |
| AE.5 | Shared game | Delete a game shared in the library | Gone from the library for students too | 2 | Should |

## AF. Rating reminder 24 hours after the lesson end

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AF.1 | **"Later" text** | Right after a lesson ends, the rating sheet opens on the Redmi; close it without a star | The note says «سنذكّرك بتقييم الدرس بعد 24 ساعة من نهايته.» | Redmi | Must |
| AF.2 | Not asked again the same day | Open the app again a few times that day | No rating sheet for that lesson | Redmi | Must |
| AF.3 | **Reminder 24 hours after the end** (next day, replaces K.13) | Note the lesson's end time; wait | One push «كيف كان درسك؟» about 24 hours after the end (not after the press) | Redmi | Should |

## AG. Retests of PR #64 (tester findings 18 Dec)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| AG.1 | Contact details in shared texts | Tutor puts `0991234567` in: About me, a game question, a lesson summary, a homework text, a cancel reason | The other side sees ••• in each; admins see a flag | 2 · Admin | Must |
| AG.2 | Arabic and spaced digits | Same with `٠٩٩١٢٣٤٥٦٧` and `0 9 9 1 2 3 4 5 6 7` and `واتساب` | Masked | 2 | Must |
| AG.3 | Refund notice in SYP | Cancel a paid lesson in time | The notice shows the amount like `3,000 ل.س`, not `$` | Redmi | Must |
| AG.4 | **Non-member refused from a lesson room** (after AB.5) | Tablet as the child account (**Moaaz signs in**) tries to open another student's lesson room (same link or lesson number) | Refused; nothing of that lesson shows | Tablet · Moaaz signs in | Must |
| AG.5 | **Android alarm stops in the lesson** | Redmi: student joins the room 2 minutes before a lesson that has a start alarm | The alarm does not ring inside the room; if it was ringing, joining stops it | Redmi | Must |
| AG.6 | Missed call in Do not disturb (after AA.2) | See V.2 and V.3 in part 2 | As there | 2 · Owner | Must |

## AH. Earlier tests that failed and were fixed, or never ran

Copied from `TEST-batches4-11.md` (the H–T IDs keep their old numbers so the results can be compared).

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| H.13 | Profile stats and badges (never run) | Open a tutor with 5+ lessons, 3+ students and 3+ replies (if the test tutor has fewer, write NOT RUN: not enough data) | Profile shows «حضور …٪», «… درس لكل طالب», «يرد خلال …», and «ما يقوله الطلاب» with counts; search card shows up to 2 badges (a badge needs 2 students) | Redmi | Should |
| I.6 | Ring at the start (failed, fixed in PR #60) | At the start time, Dars open on the laptop and closed on the Redmi | Both get a ringing alert with «Join»; Join opens the lesson room | 2 | Must |
| J.8 | Photo on the board (failed, fixed in PR #60) | Redmi: photo button → take a photo of a notebook page | Appears on both boards | 2 | Must |
| J.12 | Camera and screen together (never confirmed) | Laptop: Screen tab → «Share the screen» → pick a window | Redmi's Screen tab shows the window while the call still shows the tutor's camera; the picker shows previews | 2 | Must |
| J.16 | Game in the room (failed, fixed in PR #60) | Laptop: «لعبة» → «اختر لعبة» → a game | Game opens on the Redmi without answers; student hands in; laptop shows «نتيجة الطالب» live | 2 | Must |
| K.2 | Badges and comment (failed, fixed in PR #60) | Pick 3 badges, try a 4th, write a comment, send | 4th says at most 3; sent | Redmi | Must |
| K.6 | Notes and board kept (slow load left open) | Student: Lessons → «مساحتي» → Lessons → that lesson | Notes and board show within a few seconds | Redmi | Must |
| K.12 | Parent view (device check) | Tablet (parent, **Moaaz signs in**): Family → the student → «مساحة الدراسة» | Homework, cards count and lessons show, read only (no edit buttons) | Tablet · Moaaz signs in | Must |
| M.2 | Lesson room switched off (never run) | **Owner** sets `lesson_room` = `false`; both Join | Normal call opens (no room); set back to `true` and Join again → room | 2 · Owner | Should |
| N.10 | Web call page (failed, fixed in PR #60) | Open a meeting link in Chrome | Still connects (after AB.5 it works only through the Dars app or web app, and says so) | 2 | Should |
| P.4 | Dars material (failed, fixed in PR #60) | Admin → «إضافة مادة من درس» → a PDF, type «أسئلة بكالوريا سابقة», year, subject, year 12 | Shows under «مواد درس»; student opens it from «المكتبة» → «مواد» | 2 · Admin | Must |
| O.1–O.4 | Live help and duty hours (no result on record) | As in `TEST-batches4-11.md` group O: set duty hours, student asks for live help, do-not-disturb pauses it, off duty | As written there | 2 | Should |
| Q.1–Q.6 | Gemini draft (no result on record; test accounts only) | As in `TEST-batches4-11.md` group Q | As written there | 2 · Admin | Should |
| T2e | Clean up | Remove the content named "TEST T2e" left from the 18 Dec laptop session | Gone | Laptop | Should |

---

# Part 2: the build 83 fixes (PR #62), not run yet

## S. Set-up checks

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| S.1 | Right build everywhere | Account → version on Redmi, tablet, Windows app, web app | Build 87 or later on each (same as AA.1) | Each device | Must |
| S.2 | Demo sign-in line gone (remark c) | Sign out on the Redmi and look at the sign-in screen | No demo / test sign-in line under the form | Redmi | Should |
| S.3 | Empty country row hidden (remark c) | Open a tutor page and your own Account page where no country is set | No empty "Country" row | Redmi | Should |

## T. Lessons: buttons by time, tutor cancel, no-show, start box, rating

Use lesson A (starts about 20 minutes after booking, 30 minutes long) and lesson B (tomorrow).

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| T.1 | Buttons before the start (remark c) | Before lesson A starts, open it on both sides | Student: Reschedule, Cancel (and Pay if unpaid) are shown; tutor: no "Mark delivered" and no "No-show" yet | 2 | Must |
| T.2 | Buttons after the start (remark c) | Right after lesson A's start time | Reschedule / Cancel / Pay are gone; Join is shown; tutor sees "Mark delivered"; still no "No-show" | 2 | Must |
| T.3 | No-show button from start + 15 min (remark c) | 15 minutes after the start | Tutor now sees "No-show"; Join is still there until the end time | Laptop | Must |
| T.4 | **No-show refused when the student came (9.2) (changed)** | Student (Redmi) joins lesson A's room after the start and stays **3 minutes** (1 minute no longer counts, see AC.5), then leaves. After start + 15 min the tutor presses "No-show" → "Are you sure?" → Yes | An "Are you sure?" box comes first; then a clear refusal: the student joined, so it can't be a no-show (Arabic: «دخل الطالب هذا الدرس، فلا يمكن تسجيله غائباً»); the lesson stays Confirmed | 2 | Must |
| T.5 | No-show still works when the student never came | Use a lesson the student never opened (book a short one that starts in 5 min, or use one of the old test lessons that are still "Confirmed"). After start + 15 min the tutor reports a no-show | Lesson becomes No-show; the student gets "Missed lesson … report within 48 hours" | 2 | Must |
| T.6 | **Tutor cancel button (4.4)** | Tutor opens lesson B (tomorrow) → Cancel | A Cancel button is there on a confirmed lesson before its start; it asks for a reason and won't go on with an empty reason | Laptop | Must |
| T.7 | **Student told the refund and the reason (4.4)** | Finish T.6 with the reason "test: I am ill" | Student gets "The tutor cancelled lesson #N. X is back in your Dars balance. Reason: test: I am ill" (Arabic on an Arabic phone); balance goes up by the full lesson price | 2 | Must |
| T.8 | Tutor cancel counted | Admin → tutors → this tutor | "Tutor cancels" shows 1 (or one more than before) | Admin | Should |
| T.9 | No tutor cancel after the start | Look at lesson A after its start time on the tutor side | No Cancel button | Laptop | Should |
| T.10 | **Start box skipped inside the lesson (MUST 8)** | Student joins lesson A's room a few minutes **before** the start and stays in it across the start time | The "Your lesson starts now" box does not pop up over the room | Redmi | Must |
| T.11 | Start box still shown outside the lesson | For a lesson whose room is not open, be on the home screen at the start time | "Your lesson starts now" shows once | Redmi | Should |
| T.12 | **Rating not before the end, not in a call (MUST 8)** | During lesson A, and while in any chat call, watch the student side; then wait until the end time | No rating box before the end time or during a call; it opens after the end (or when the tutor marks delivered after the end) | Redmi | Must |
| T.13 | Lesson summaries card (remark c) | With 2 or more delivered lessons that have a summary, open the tutor dashboard | One card lists up to 3 lessons with their dates; it never covers the Accept button of a booking request; "Later" hides it for 24 hours | Laptop | Should |
| T.14 | "This month" counts delivered only (13) | Tutor dashboard / earnings: compare "This month" before and after marking lesson A delivered | "This month" counts only delivered lessons; booked ones show apart as "Expected" | Laptop | Should |
| T.15 | Android alarm inside a lesson **(changed: fixed in PR #64)** | Student is inside lesson A's room at the start time | The alarm does not ring inside the room (same as AG.5) | Redmi | Must |

## U. Booking, packages, search and texts

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| U.1 | Accept and Decline show a spinner (MUST 3) | Student books a lesson that needs the tutor's answer; tutor presses Accept on one, Decline on another | Each button shows a spinner and can't be pressed twice; the result shows only after the server answered | 2 | Must |
| U.2 | **Decline reason reaches the student (11)** | Tutor declines a request with the reason "test: that time is taken" | Student's notice and the lesson card both show the reason; full amount back in the balance | 2 | Must |
| U.3 | Waiting-for-tutor text after paying (10) | Student books a lesson that needs the tutor's answer and pays | After paying, the card says it waits for the tutor to accept | Redmi | Should |
| U.4 | **Package subject picker (3.6)** | Student → tutor page → package step | A subject picker shows the tutor's subjects; pick the **second** subject (not the first) and buy | Redmi | Must |
| U.5 | **Package lesson uses that subject (3.6)** | Book a lesson from the U.4 package | Lesson shows the subject picked in U.4, on both sides; package texts no longer say "waits for the tutor" | 2 | Must |
| U.6 | **Price filter uses the chosen level (3.1)** | Search → filter: pick a study level different from the student's own, set a price range that only the other level's price fits; then sort by price | Tutors are filtered and sorted by the chosen level's price; the price shown on each card is still the student's own level price | Redmi | Must |
| U.7 | Trial price never higher (remark c) | Open a tutor whose trial lesson is set high; compare trial price per minute with a normal lesson at the same level | Trial costs no more a minute than a normal lesson | Redmi | Should |
| U.8 | Unpaid hold uses the server's hours (10) | Book a lesson and don't pay; read the hold text | The hours in the text match "Booking payment deadline" in admin (S settings table) | Redmi | Should |
| U.9 | Pay step shows both currencies (remark c) | Open the pay step of an unpaid booking | Amount reads like "20,050 ل.س (≈ $133.67)" | Redmi | Should |
| U.10 | Settings switch waits for the server (MUST 3) | Tutor → Settings: turn any switch on and off with Wi-Fi on; then turn Wi-Fi off and try again | With internet: switch moves after a short spinner. Without: it does not move, and an error shows within about 15 s | Laptop | Must |
| U.11 | Tutor page Share → Copy (12) | Tutor → own page → Share | "Copy" copies text only, with no made-up link; no meet.dars.app suggestion anywhere | Laptop | Should |
| U.12 | Student sees the tutor's lesson link (12) | Tutor sets a lesson link on a lesson; student opens that lesson after the start | Student sees and can open the tutor's link (opens outside the app) | 2 | Should |

## V. Calls: Do not disturb, corner window, reconnect, meeting link page

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| V.1 | **DND call on Windows (MUST 9)** | Tutor (Laptop) turns on «عدم الإزعاج». Student calls the tutor from the chat | Laptop does not ring and shows no corner window; a quiet notice "Missed call from X (Do not disturb)" appears | 2 | Must |
| V.2 | **DND call on Android, app closed (MUST 9) (after AA.2)** | Use the tutor account on the Redmi (or a phone with the tutor signed in), DND on, app swiped away; call it from the other device | No ringing and no vibration; a silent missed-call notice in the notification bar (channel "Missed calls (Do not disturb)"). Run after AA.2 (the redeploy) | 2 · Owner | Must |
| V.3 | DND "not answered" notice is quiet (after AA.2) | Same as V.2, let the caller wait until "not answered" | Only one quiet missed-call notice, no loud one | 2 · Owner | Should |
| V.4 | DND with the app open | Tutor DND on, app open on Android; call in | No ringing screen; quiet missed-call notice | 2 | Must |
| V.5 | DND switch text (MUST 9) | Tutor → Settings → «عدم الإزعاج» | The switch text says it also silences calls | Laptop | Should |
| V.6 | Calls ring again after DND off | Turn DND off; call again | It rings normally | 2 | Must |
| V.7 | **Windows idle, then Decline (MUST 3, 15)** | Leave the Windows app idle in the tray for 10+ minutes (screen locked is fine). Student calls. Tutor presses Decline on the corner window | The corner window acts on the **first** press; the call ends on the student side; after Decline the app goes back to the tray (no main window pops open) | 2 | Must |
| V.8 | **Corner window first press: Answer (15)** | Student calls again; tutor presses Answer once | The call opens on the first press | 2 | Must |
| V.9 | **Reconnect (16)** | In a video call, turn Wi-Fi off on the Redmi for 20 s, then on | While off: "your internet seems to be off" (not a relay error). After it is back: the call reconnects within about 8 s, with no restart | 2 | Must |
| V.10 | Front camera listed once (16) | In a call on the Redmi, open the camera picker | The front camera appears once | Redmi | Should |
| V.11 | **Meeting link page: camera busy (7.6)** | On the laptop, open a meeting link in Chrome while another app uses the camera | The page says the camera is busy (not a general error), with "Join with voice only" and "Try again" | Laptop | Must |
| V.12 | Meeting link page: voice only and Try again | Press "Join with voice only", then close the other app and press "Try again" in a new attempt | Voice only joins without camera; Try again joins with the camera once it is free | 2 | Should |
| V.13 | Same invite link for everyone (12) | Open the meeting link from two accounts | It is the same link; no per-user code is added | 2 | Should |

## W. Chat

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| W.1 | **PDF keeps its name (remark c)** | Send a PDF named `Lesson plan 3.pdf` from each side | Both sides see "Lesson plan 3.pdf", not a bare 📎; it opens | 2 | Must |
| W.2 | File name with contact details | Send a PDF named `call me 0991234567.pdf` | Shown as 📎 (the name is not kept) | 2 | Should |
| W.3 | **Windows voice note opens in the system player (remark b)** | Student sends a voice note; tutor plays it on the Windows app | It opens in the computer's own player (not in Chrome) and plays | 2 | Must |
| W.4 | Windows video opens in the system player | Student sends a short video; tutor opens it on Windows | It opens in the computer's own player | 2 | Should |
| W.5 | Esc closes the viewer (remark c) | Windows: open a chat photo full screen, press Esc; same for a video in the web app | The viewer closes | Laptop | Should |
| W.6 | **Emoji in colour on the laptop (16)** | Send and read 😀 🎉 ❤️ in the Windows app | Emoji show in colour, not black-and-white | Laptop | Should |
| W.7 | **YouTube tab without WebView (16)** | On a device without WebView (Windows app if it has none), open the YouTube tab in the lesson room or «مساحتي» | A clear line says this device can't play it here, with "Open on YouTube", which opens it outside | Laptop | Should |
| W.8 | "You blocked this person" bar (remark c) | Block the other person from the chat menu | A bar "You blocked this person" with Unblock shows; Unblock works | Redmi | Should |
| W.9 | «مساحتي» loads fast (16) | Open «مساحتي» on the Redmi twice | Its three parts load together; the second time a saved lesson shows at once | Redmi | Should |

## X. Start and reliability

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| X.1 | **Tablet started offline (6.5)** | Tablet signed in as the student, Wi-Fi off, close the app fully, open it | The app opens within a few seconds with the saved profile and chats (no endless spinner) | Tablet | Must |
| X.2 | Back online after an offline start | Turn Wi-Fi back on | Lessons and chats refresh by themselves | Tablet | Must |
| X.3 | **Action after the app was idle (MUST 3)** | Leave the Redmi app open in the background 15+ minutes; come back and send a message, then accept a lesson change or save a setting | Each action works on the first press; if the connection drops, one automatic retry, then a visible error (never a silent loss) | Redmi | Must |
| X.4 | A server refusal is not retried | Try something the server refuses (for example cancel a lesson that already started) | One clear error, shown once (no second try) | Redmi | Should |

## Y. Admin dashboard

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| Y.1 | **Packages list (admin 3a)** | Admin → Students → Packages panel | The U.4 package is listed with hours used, price, refund amount and status | Admin | Must |
| Y.2 | **Close and refund a package (admin 3a)** | Close the U.4 package with refund on | The box shows the amount first; the amount is the unused share and never more than what was paid; student balance goes up by it; the student gets "Package closed" (Arabic on an Arabic phone); the package shows as closed | Admin · 2 | Must |
| Y.3 | Lesson from a closed package cancelled later | Before Y.2, book one lesson from the package; after Y.2, cancel that lesson | Its share goes back to the student's balance; the package stays closed | Admin · 2 | Should |
| Y.4 | Package with a receipt waiting | Try to close a package whose receipt is under review | Refused: "confirm or reject it first" | Admin | Should |
| Y.5 | **Lesson refund box (admin 3b)** | Admin → a paid lesson → Refund | The box shows the lesson number and the amount that goes back **first**, before Confirm; the student's notice is in Arabic on an Arabic phone (3d) | Admin | Must |
| Y.6 | Settings history (10.2) | Admin → الإعدادات | Under **every** setting: "Last change: name · time"; every setting has a readable name; the TURN password shows who and when, never its value | Admin | Must |
| Y.7 | Payment deadline labels (3.5) | Admin → الإعدادات | "Booking payment deadline" edits the unpaid booking hold; the other field is labelled as the top-up receipt window | Admin | Should |
| Y.8 | "Open chat" on chat reports | Admin → reports → a chat report | "Open chat" opens that conversation | Admin | Should |
| Y.9 | Arabic dispute texts | Admin → a lesson dispute | Dispute texts are in Arabic | Admin | Should |
| Y.10 | Tutor cancels in the tutor list | Admin → tutors | The tutor from T.6 shows a "Tutor cancels" count | Admin | Should |

## Z. Older builds (do with group AB, build 86 on the tablet, before the Owner closes Realtime)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| Z.1 | Old build buys a package | Tablet (build 86) as a student buys a package | It works (no subject picker on the old build); no error | Tablet | Must |
| Z.2 | Old build cancels and declines | Old build: student cancels a lesson; tutor (laptop) declines a request from the old build | Both work; the old build shows the notices | 2 | Must |
| Z.3 | Old build chat file | Old build sends a PDF | Sends; the new build shows it | 2 | Should |

---

## Summary for the tester
- **Owner steps (Moaaz):** the push redeploy before the round (AA.2, needed by V.2, V.3, AG.6); closing Realtime after AB.3 (AB.4, AB.5); M.2.
- **Moaaz signs in (passwords only he has):** the admin dashboard (AA.3, AC.11, AG.1, P.4, Q, all of Y), the child account (AG.4), the parent account (K.12), the new empty student (AD.7), and the first sign-in of every test device.
- **Two devices at once:** AB.1–AB.3, AC.3–AC.10, AE.4, AE.5, AG.1, AG.2, AG.6, I.6, J.8, J.12, J.16, M.2, N.10, P.4, O, Q, and the part 2 tests marked 2.
- **Automated only:** tutor cancel after the start refused by the server; closed-package refund cap.
- **Not in this round:** payments (postponed), emails (off), the load test (Owner), two-network calls through the Cloudflare relay (after its set-up).
- **Ready for the next step** when every **Must** is PASS.
