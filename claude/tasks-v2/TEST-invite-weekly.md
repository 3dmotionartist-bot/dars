# Test list: invite code (4) and weekly parent report (5), 20 Dec 2026

Before testing: run `my_tutor_backend/supabase/migrations/20261220000051_invite_weekly.sql` in the Supabase SQL editor,
then in Admin → Settings switch **Invite code** on and check the dollar rate (`usd_to_syp`) is set
(the largest discount is in pounds; with no rate there is no discount).

## 4. Invite code

| # | What to do | Expected |
|---|---|---|
| I.1 | Student A: Account → **Invite a friend** | A 6-letter code; **Copy** copies the invite text, **Share** opens WhatsApp with it |
| I.2 | New account B on another phone: type A's code at sign-up | "Done! You get 20% off your first lesson." |
| I.3 | B books a single lesson | Booking shows **Invite discount (first lesson)**; B pays the price minus 20% (at most the Admin maximum) |
| I.4 | Admin approves B's receipt; the lesson is delivered | A's balance grows by the same amount and A gets an "Invite reward" notice; the tutor's earning is the full price minus commission |
| I.5 | New account C on B's phone (or on A's phone) types A's code | Message: no discount on this phone; C books at full price; Admin → **Invite codes** shows the flag |
| I.6 | Type a wrong code, your own code, or a code on an account that already has lessons | Refused with a clear message |
| I.7 | Admin refunds B's discounted lesson | B gets back only what B paid; A's reward is taken back |
| I.8 | A's 6th rewarded friend in one month (cap 5), or a friend who used A's receipt picture | No reward; flagged in Admin → Invite codes |
| I.9 | Admin switches Invite code off | The Account row and the sign-up field disappear; no discount on new bookings |

## 5. Weekly parent report

| # | What to do | Expected |
|---|---|---|
| W.1 | Parent linked to a child who had or has lessons this week: wait for Friday 18:00 Damascus | In-app notice + push "Weekly report"; tapping it opens the report |
| W.2 | Read the report | Per child: last 7 days (Attended / Missed, tutor's summary), next 7 days, homework (handed in / late / reviewed) |
| W.3 | Account → **Weekly reports** | The reports, newest first; a new one is marked "New" |
| W.4 | Account → Notification settings → **Weekly report** off | No report the next Friday |

To see a report before Friday on the test project (dars-test only): `select build_weekly_parent_reports();`.
