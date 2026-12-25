# Retest — premium plan test notes (PR 80, 24 Dec)

No SQL. Admin part works right after merge (wait ~10 min for Pages). App part needs the next build.
Setup as in TEST-premium-plan.md: tutor T on the plan, student S, Admin; whole plan + wallet charges on.

| # | Note | Steps | Expected | Device |
|---|---|---|---|---|
| 1 | Balance history | T → Dashboard → Earnings → scroll down | "Balance history" lists "Premium plan −$5" (and "Premium plan refund +$5" if Admin refunded one), lesson earnings and payouts, newest first | Tutor phone |
| 2 | Paused renewal | Admin: wallet charges = off. T → Premium plan → pull down | "Renewal is paused by Dars and nothing is taken now. Your plan keeps working." — no "Renews on … for $5" | Tutor phone |
| 3 | Search refresh | S → search; Admin gives U premium days (or lift on/off); S pulls the list down | Spinner, then the list loads again with the new badge / order, without leaving the app | Redmi |
| 4 | Own profile students | T → Account → Public profile | Students = the same number S sees on T's profile (3 in the last test) | Tutor phone |
| 5 | Card rating | S rates T, opens T's profile, goes back to search | The card shows the same rating as the profile (no pull needed) | Redmi |
| 6 | Admin page | Admin on Premium plan page; T joins (or Admin gives days in another tab) | The new row shows within 15 s, and at once when you leave the page and open it again | Admin |
