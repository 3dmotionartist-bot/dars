# Dars — launch plan with dates (18 Dec 2026)

`LAUNCH.md` (14 Dec) was on Moaaz's PC and is not in the repo, so this plan is rebuilt from its list as the 14 Dec feature list and the progress sheets quote it: Cloudflare relay and two-network tests, full test round on the final build (with the old refund check), speed and load test, remove the APK from Pages, `min_app_build`, Supabase Pro, sign-in limits, Terms and Privacy, first tutors, launch day, first week. Gemini (paid tier or off) and closing public Realtime are added from the 16 and 18 Dec reviews.

Moaaz works Sunday to Thursday. "Mine" means Claude does it in a thread and Moaaz reviews or merges; "Moaaz" means only he can do it (money, sign-ins, his PC, people).

## In order

| # | Step | Who | Time | Dates |
|---|---|---|---|---|
| 1 | Run the open-items SQL, merge the open-items PR, wait for build 87 | Moaaz | 30 min | Sat 19 or Sun 20 Dec |
| 2 | Redeploy `push-notifications` (Do not disturb calls) | Moaaz (or his word in the thread and I deploy it) | 5 min | Sun 20 Dec |
| 3 | Close public Realtime: after-release SQL (minimum build 87), Supabase switch off, probe says CLOSED | Moaaz | 20 min | Sun 20 Dec, right after build 87 |
| 4 | Rotate the TURN password (it showed once in a tester log) | Moaaz | 15 min | Sun 20 Dec |
| 5 | Tester round `TEST-round-next.md` (about 4 hours; Moaaz signs the devices in) | Tester + Moaaz | 1 day | Sun 20 Dec (his 10 AM–12 PM block covers the Moaaz parts) |
| 6 | Fix PR for anything that failed in step 5, then build 88 | Mine, Moaaz merges | 1 day | Mon 21 Dec |
| 7 | Cloudflare relay O1–O3 (calls that work across two different networks) | Moaaz sets up the Cloudflare account, I wire and test it | 1 day | Mon 21 – Tue 22 Dec |
| 8 | Two-network call tests (phone on mobile data, laptop on home Wi-Fi) | Tester | 2 hours | Tue 22 Dec |
| 9 | Load test on `dars-test`: add the dars-test key as a GitHub secret, run Actions → "Load test (dars-test)" | Moaaz adds the secret, I read the results | Half a day | Tue 22 Dec |
| 10 | Terms and Privacy pages (Arabic and English), linked from the app and the website | I draft, Moaaz reviews (a lawyer's look is worth it: the users are children) | 1 day me + 1–2 days his review | Draft Mon 21, final Thu 24 Dec |
| 11 | Sign-in limits (attempts per hour, sign-up limits, e-mail and phone checks) | Mine, Moaaz changes the Supabase settings | Half a day | Wed 23 Dec |
| 12 | Supabase Pro (backups, no pausing, more room). It needs a card, and payments were postponed, so this needs his decision | Moaaz | 15 min | Wed 23 Dec |
| 13 | Gemini at launch: I suggest off (Gemini doesn't serve Syria even on the paid tier) | Moaaz decides; off is one switch | 5 min | Decide by Thu 24 Dec, switch on launch eve |
| 14 | First tutors: 5–10 real tutors signed up, checked and approved, with working hours and prices | Moaaz | 1–2 weeks, start now | 20 Dec – 2 Jan |
| 15 | Library content (past exams) and the final copyright rule | Moaaz | Optional for launch | Any time |
| 16 | Full test round on the final build, with the old refund check | Tester | 1 day | Sun 27 Dec |
| 17 | Last fixes, if any | Mine | 1 day | Mon 28 Dec |
| 18 | Launch eve: `min_app_build` = final build, remove the APK from Pages, Gemini off, final probe | Moaaz | 1 hour | Sat 2 Jan 2027 |
| 19 | Launch day | Moaaz | | **Sun 3 Jan 2027** |
| 20 | First week: daily check of errors, payments by receipt, reports, tutor sign-ups | Moaaz, I can prepare a daily check | 1 week | 3 – 7 Jan 2027 |

## Earliest realistic launch: Sunday 3 January 2027
- **Earliest possible:** Wednesday 30 December, only if both test rounds pass the first time and 5+ tutors are approved by then.
- **What sets the date:** the first tutors (step 14). Everything technical fits in the week of 20–24 December, with the final test on the 27th.
- Launching on a Sunday gives a full working week to watch the first days.

## Not needed for this launch
Online payments and payouts (postponed), emails (off until a Resend key and domain), group lessons, recording, AI assistant, chat during the old call, premium accounts.
