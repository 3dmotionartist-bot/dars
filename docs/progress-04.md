# Dars batch 4: progress (16 Dec 2026)

Reminders, alarms, nudge, booking details, emails and the get-ready card (6.1, 6.2, 12.3, 12.4, 12.5, 04). Branch `claude/project-thread-xp3mc8`, one PR, not merged. Built on main after the AI draft (PR #55).

Payments are postponed, so nothing here touches bank accounts, payment providers or payouts. No email domain or Resend key was sent, so **emails are built but switched off**, and the sender and website link are placeholders. Every choice is listed under «Choices made for now» so you can change it in review.

## Built
- **6.2 Reminders each person chooses.** Account > notifications > «التذكير والأصوات والبريد». Each person picks up to 4 times before a lesson (5, 10, 15, 30 minutes, 1, 2 or 24 hours; default 24 hours, 1 hour, 10 minutes). The server now sends each person their own reminders (before, one reminder went per lesson for both).
  - **Android alarm that rings with no internet:** the app sets the next week's reminders as phone alarms (exact when Android allows it). They ring until opened, with the sound chosen (the phone's own alarm, ringtone or notification sound). A reminder the alarm already rang is not shown twice when the push arrives.
  - **Ring when the lesson starts** (on by default): at the start time both people get a ringing alert with «Join».
  - Windows and the web show and sound the reminders while Dars is open.
- **Nudge in chat (12.x).** Chat ⋮ > «نكزة» sends a short ring to the other person (only between two people who already have a chat; once a minute, 20 an hour). It rings like a call when their call alerts are on, otherwise a normal notification. The admin can switch it off.
- **6.1 After booking:** a tick, a live countdown to the lesson, and «أضف إلى التقويم» (Google Calendar, works on phones, Windows and the web without asking for calendar permission).
- **12.3 Booking details in notifications.** «New lesson booked», «Payment & booking confirmed», «New booking», «Lesson rescheduled» and «Lesson cancelled» now carry a second line: subject, day and time (in the tutor's own time zone for the tutor, Damascus time for others), length, price (pounds when the display currency is SYP) and how it was paid (balance, package or the payment method).
- **12.4 Get-ready card.** From 10 minutes before an online lesson until it ends, a card at the top of the student's and the tutor's home: who, the countdown, «فحص الكاميرا والميكروفون» and «انضم».
- **12.5 Camera and microphone check.** Account > «فحص الكاميرا والميكروفون» (and from the get-ready card): live picture, a microphone level bar, choose the camera and the microphone, and «ادخل والكاميرا مغلقة». Calls and lessons use the chosen devices (and fall back to the usual ones if the chosen one fails).
- **04 Emails (off until you switch them on).** Booking confirmation and changes, reminders of 1 hour or more, and a weekly summary for parents (Friday 18:00 Damascus). Each email has a one-tap «stop these emails» link; each person can turn each kind off in the same settings screen. They go out through Resend from the new edge function `send-emails`.
- **Admin dashboard > الإعدادات:** «إرسال البريد الإلكتروني», «عنوان المُرسِل», «رابط الموقع», «زر النكزة في المحادثة».

## Choices made for now (change any in review)
- Email sending: **off** (`email_enabled = false`).
- Sender: `Dars <no-reply@example.com>` (placeholder; must be a domain you verify in Resend).
- Website link: `https://3dmotionartist-bot.github.io/dars` (placeholder, used in email links).
- Sounds: the phone's own alarm, ringtone and notification sounds (no sound files added, so nothing to license).
- Reminder times on offer: 5, 10, 15, 30, 60, 120, 1440 minutes; at most 4 per person; default 24 h, 1 h, 10 min.
- Nudge: once a minute per pair, 20 an hour, only between people who already have a chat.
- Weekly parent summary: Friday 18:00 Damascus.
- Email reminders only for times of 1 hour or more (shorter ones are phone-only).

## Skipped (payments postponed)
- Emails for top-ups, payments, payouts and refunds.

## Before you merge
1. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261216000040_batch4.sql` (a copy is in the project files as `dars-batch4/run-in-supabase-batch4.sql`). Safe to run twice, deletes nothing.
2. CI green on the PR.

## After merge (when you want them)
- **Push for nudge and the start ring with the app closed:** redeploy the `push-notifications` edge function (one line changed).
- **Emails:** add and verify your domain in Resend, add `RESEND_API_KEY` to the Supabase secrets, deploy `send-emails` with `--no-verify-jwt`, add a database webhook `dars_send_emails` on `email_outbox` insert pointing to it (header `x-dars-hook` = your `DARS_HOOK_SECRET`), then in the dashboard set the sender and website link and tick «إرسال البريد الإلكتروني». The steps are also at the top of `send-emails/index.ts`.

## Known limits
- After a phone restart the alarms come back when Dars is opened once.
- Windows and the web ring only while Dars is open.
- Notification bodies now have a second details line (older builds show it as part of the text).

## Phone + laptop checklist
1. Phone: Account > notifications > «التذكير والأصوات والبريد». Tick 30 minutes, untick 24 hours. Try a fifth time: it says at most 4.
2. Book a lesson starting in about 40 minutes: the booked screen shows the tick, the countdown and «أضف إلى التقويم». The notification shows the details line.
3. Turn on airplane mode on the phone: at 30 and 10 minutes before, the alarm rings with the chosen sound.
4. 10 minutes before: the get-ready card shows on both homes. «فحص الكاميرا والميكروفون»: speak, the bar moves; pick another camera.
5. At the start time both get the ring; «Join» opens the lesson.
6. Chat ⋮ > «نكزة»: the other device rings (after push-notifications is redeployed, also with Dars closed).
7. Dashboard > الإعدادات: the four new rows show; switch «زر النكزة» off and the nudge says it is off.
8. An older build: lessons, chat and notifications work; it gets one reminder per time as before.
