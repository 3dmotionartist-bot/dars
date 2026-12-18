# Dars — test list for the build 83 fixes (PR #62, 18 Dec 2026)

This list stands alone: the tester does not need any other file. It checks every fix in PR #62 (the "build 83 full app test" round: MUST, SHOULD, section c remarks and admin). It is a new list for these fixes, not a re-run of the old script. Same format as `TEST-full-app.md` and `TEST-batches4-11.md`. Record PASS / FAIL / NOT RUN for each ID; for every FAIL write what you saw (screen, message, time) and, if possible, a screenshot or `adb logcat` lines. Change nothing live yourself; steps marked **Owner** are done by Moaaz.

IDs use new letters (S, T, U, V, W, X, Y, Z) so they never mix with the A–R IDs of the earlier lists. The number in brackets after a title, like (9.2), is the item number in the build 83 test report.

## Before you start

### Which build
- **Build 85 or later.** PR #62 was merged on 18 Dec; build 85 is the first build made from it (GitHub → Actions → "Build Dars" run 85). Builds 83 and 84 do **not** have these fixes. Check Account → version on every device (S.1).
- The server part (both build 83 migrations) is already live, so older builds already get the server fixes (Z group).
- Keep **build 84** on the tablet for group Z until Z is done, then update it.

### One step that is not done yet (Owner)
- The `push-notifications` edge function has **not been redeployed** since PR #62. Until Moaaz redeploys it (Supabase → Edge Functions → push-notifications → deploy from `main`), a call during "Do not disturb" still reaches an Android phone **as a ringing push**. So: V.2 (Android, app closed) and V.3 must be run **after** the redeploy. If they are run before, write NOT RUN, not FAIL. The other DND tests (V.1 Windows, V.4 app open) work without it.

### Devices and who plays whom
| Short name | Device | Plays |
|---|---|---|
| Laptop | Windows app (build 85+), and Chrome for the web app, the admin dashboard and the meeting link page | Tutor |
| Redmi | Android phone over adb, build 85+ | Student |
| Tablet | Android tablet, build 85+ (build 84 first for group Z) | Second student, or the student on a tablet (X.1) |
| Admin | Admin dashboard in Chrome on the laptop | The Dars team (an admin account) |

In the Devices column: **2** = needs two devices at once, **Admin** = needs the admin dashboard, **Owner** = Moaaz does a step in Supabase.

### Test accounts (test accounts only, never real users)
- **Tutor:** approved, teaches **at least two subjects** (for example Maths and Physics) so the package subject test (U.4) means something; working hours that cover the test day; price set for at least two study levels with different prices (for U.6).
- **Student:** test account with some Dars balance (admin can add test credit), study level set (for example year 12).
- **Second student** (optional): for U.6 (searching from another level) and W.8.
- **Admin:** an admin account for the dashboard.

### Settings to check before the first test
| Setting | Where | Must be |
|---|---|---|
| Booking payment deadline | Admin → الإعدادات → "Booking payment deadline" (`unpaid_hold_hours`) | Note the value (for example 2 hours); U.8 checks the app shows the same number |
| Top-up receipt window | Admin → الإعدادات → the field now labelled as the top-up receipt window (`pending_payment_hours`) | Leave as it is; only check the label (Y.5) |
| Free cancel after booking | `free_cancel_minutes` (Owner) | Leave as it is |
| Redmi permissions | Android settings → Apps → Dars | Notifications on; MIUI Autostart on; Battery saver "No restrictions" |
| Do not disturb | Tutor app → Settings → «عدم الإزعاج» | **Off** at the start (turned on only in group V) |

### Order of the day (about 2 hours)
1. Group Z with build 84 on the tablet (10 min), then update the tablet.
2. Group S: set-up (10 min).
3. Group X: start and reliability (15 min), including the tablet offline start.
4. Group U: booking, packages, search (25 min). Book two lessons for group T while here: one starting in 20 minutes (lesson A) and one tomorrow (lesson B).
5. Group T: lesson buttons, cancel, no-show, start box, rating (30 min, around lesson A's start).
6. Group V: calls, DND, corner window, reconnect, meeting link (25 min).
7. Group W: chat (15 min), can be done while waiting for lesson A.
8. Group Y: admin (15 min).

---

## S. Set-up checks

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| S.1 | Right build everywhere | Account → version on Redmi, tablet, Windows app, web app | Build 85 or later on each (tablet: build 84 until group Z is done) | Each device | Must |
| S.2 | Demo sign-in line gone (remark c) | Sign out on the Redmi and look at the sign-in screen | No demo / test sign-in line under the form | Redmi | Should |
| S.3 | Empty country row hidden (remark c) | Open a tutor page and your own Account page where no country is set | No empty "Country" row | Redmi | Should |

## T. Lessons: buttons by time, tutor cancel, no-show, start box, rating

Use lesson A (starts about 20 minutes after booking, 30 minutes long) and lesson B (tomorrow).

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| T.1 | Buttons before the start (remark c) | Before lesson A starts, open it on both sides | Student: Reschedule, Cancel (and Pay if unpaid) are shown; tutor: no "Mark delivered" and no "No-show" yet | 2 | Must |
| T.2 | Buttons after the start (remark c) | Right after lesson A's start time | Reschedule / Cancel / Pay are gone; Join is shown; tutor sees "Mark delivered"; still no "No-show" | 2 | Must |
| T.3 | No-show button from start + 15 min (remark c) | 15 minutes after the start | Tutor now sees "No-show"; Join is still there until the end time | Laptop | Must |
| T.4 | **No-show refused when the student came (9.2)** | Student (Redmi) joins lesson A's room and stays 1 minute, then leaves. After start + 15 min the tutor presses "No-show" → "Are you sure?" → Yes | An "Are you sure?" box comes first; then a clear refusal: the student joined, so it can't be a no-show (Arabic: «دخل الطالب هذا الدرس، فلا يمكن تسجيله غائباً»); the lesson stays Confirmed | 2 | Must |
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
| T.15 | Android alarm inside a lesson (known open) | Student is inside lesson A's room at the start time | Record what happens. **Known not fixed:** the alarm the app plans itself may still ring. Write the result; it is not a FAIL of this round | Redmi | Info |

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
| V.2 | **DND call on Android, app closed (MUST 9) — after the redeploy** | Use the tutor account on the Redmi (or a phone with the tutor signed in), DND on, app swiped away; call it from the other device | No ringing and no vibration; a silent missed-call notice in the notification bar (channel "Missed calls (Do not disturb)"). Before the redeploy: NOT RUN | 2 · Owner | Must |
| V.3 | DND "not answered" notice is quiet — after the redeploy | Same as V.2, let the caller wait until "not answered" | Only one quiet missed-call notice, no loud one | 2 · Owner | Should |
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

## Z. Older builds (do first, with build 84 on the tablet)

| ID | Test | How | Pass when | Devices | Priority |
|---|---|---|---|---|---|
| Z.1 | Old build buys a package | Tablet (build 84) as a student buys a package | It works (no subject picker on the old build); no error | Tablet | Must |
| Z.2 | Old build cancels and declines | Old build: student cancels a lesson; tutor (laptop) declines a request from the old build | Both work; the old build shows the notices | 2 | Must |
| Z.3 | Old build chat file | Old build sends a PDF | Sends; the new build shows it | 2 | Should |

---

## Summary for the tester
- **Two devices at once:** T.1, T.2, T.4–T.7, U.1, U.2, U.5, U.12, all of V except V.5 and V.10–V.11, W.1–W.4, Y.2, Y.3, Z.2, Z.3.
- **Admin dashboard:** T.8, all of Y.
- **Owner (Supabase):** redeploy `push-notifications` before V.2 and V.3.
- **Known open, not part of this round:** the Android alarm inside a lesson (T.15); payments (postponed); the load test.
- **Ready for the next step** when every **Must** is PASS.
