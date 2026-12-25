# Retest: age check + home Join (PR 83, migration 059, new build)

Before: run `20261224000059_age_check.sql` in the Supabase SQL editor, merge PR 83, then the new build.

## Sign-up (app and web)
1. Welcome → Student → Get started: the year of birth screen comes first, before e-mail/phone. No Skip button.
2. Student, year that makes 12 or under: "Ask your parent" message, can't go on.
3. Parent, year that makes 16: "This account is for adults" message, can't go on. Same for Tutor.
4. Student 14: goes on, account created, then parent-approval code shows (under 18).
5. Parent 30: goes on, account created, wizard has no year field.
6. "I have an account" → e-mail → switch to "Create account" → Create: the year screen opens first.
7. Kill the app on the wizard after sign-up, reopen, sign in: the account keeps its year; no way in without it.

## Old build (103 or older)
8. Try to create a new account: refused with "تعذّر إنشاء الحساب. حدّث تطبيق درس…". Signing in to an existing account still works.

## Admin → Today
9. After steps 2 and 3: tile "Sign-ups refused for age" shows 2, list shows type, reason and time only (no name, e-mail or year).

## Home Join
10. Lesson tomorrow: no Join on the home "next lesson" card.
11. 15 minutes before the start: Join appears by itself (within 20 seconds) and opens the lesson room, not the list.

# Night session fixes (same PR 83, migration 060 after 059)

## Group lesson
12. G.5: group-call not deployed, no SFU keys: Video tab says "Group video is not set up yet". Board and chat work.
13. After the group's end time: no "Open the lesson room" for the tutor, and no Join for the student.
14. Tutor presses Mark delivered: page shows "3 of 3 seats taken" (the real count), Mark delivered and Cancel are gone, the room button is gone.
15. Summary for the group: still offered until it is sent once, then gone.

## YouTube on the tablet
16. In the lesson room on the tablet: "Open on YouTube" is the first button and opens the video. The tester can read the WebView state on the tablet: Settings → Apps → ⋮ (or the filter) → Show system apps → "Android System WebView". It should be installed and not "Disabled"; if it says Disabled, press Enable. (Some tablets: Developer options → WebView implementation.)

## Lesson alerts
17. Lesson at 2:30: at 2:20 the alert says "Your lesson starts in 10 minutes"; at 2:30 it says "Your lesson starts now". Also check the tablet's clock matches the real time (Settings → Date & time → Automatic).

## Booking
18. Book a lesson paid fully from credit: "Booking request sent" shows with no "still due" line, before and after the screen changes.

# Review follow-up (25 Dec)
19. New phone number (OTP): Get started → year → phone → code: account created with its year (no "Database error").
20. "I have an account" → phone → a number with no account: "No account with this number…", no account created.
21. Parent adds a child (Account → My children): works as before (children are profiles, not sign-ups).
22. Admin → Today: press the age refusal 25 times in a minute: the count goes up by 20 at most.
23. Website Terms, section 1 (Arabic and English): the line that ages come from the year of birth only.
