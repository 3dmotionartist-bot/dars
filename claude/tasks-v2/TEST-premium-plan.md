# Tester list — premium tutor plan (feature 9, 22 Dec)

Before testing: the owner ran `20261222000057_premium_plan.sql` in the Supabase SQL editor, the PR is merged, and the
new build is installed. The plan starts **fully off**. Older apps never show the plan screen; a tutor's «مميز» badge and
the premium wallet line only show in the new build (older builds show the charge as "Balance adjustment · Premium plan").

Three switches, in Admin → Settings:
- **Premium plan (whole plan)** — `premium_enabled`
- **Premium plan: search lift** — `premium_search_lift_enabled`
- **Premium plan: wallet charges** — `premium_wallet_charges_enabled`

Placeholder numbers (owner's call, change in Settings): $5 every 30 days, 3 grace days, lift 3 points for rating 4.5+
with 3+ reviews, 1,000 items (others 500), AI assistant for premium tutors on with 10 extra drafts a day, commission 0
(= no change).

Accounts: tutor T (approved, rating 4.5+ with 3+ reviews, at least $5 available — top up by receipt if needed),
tutor U (approved, little or no balance), student S, Admin. Pick a subject both T and U teach.

| # | Item | Steps | Expected | Device |
|---|---|---|---|---|
| A.1 | All off | T → Account | No "Premium plan" row. S → search: no «مميز» badge anywhere | Tutor phone + Redmi |
| A.2 | | Admin → Premium plan (Money group) | "The premium plan is switched off now", the three switches all Off, "Nobody has joined yet" | Admin |
| B.1 | Whole plan on, charges off | Admin: whole plan = on (charges still off). T → pull to refresh → Account | "Premium plan" row shows | Tutor phone |
| B.2 | | T → Premium plan | Price $5 (in pounds with dollars small) every 30 days, available balance, "What you get" list; red line "Premium sign-up is paused for now"; the button is greyed out | Tutor phone |
| C.1 | Charges on, join | Admin: wallet charges = on. T → Premium plan → Switch on premium | Dialog: "$5 is taken from your Dars balance now, then every 30 days", "Next renewal: <date 30 days on>", "You can stop renewal any time" | Tutor phone |
| C.2 | | Cancel the dialog | Nothing taken (Wallet unchanged) | Tutor phone |
| C.3 | | Switch on again → Switch on | "Your premium plan is on", "Renews on <date> for $5"; Wallet shows one line "Premium plan −$5"; balance went down by exactly $5 | Tutor phone |
| C.4 | Double charge | Tap Stop renewal → Back; leave and reopen the screen several times; pull to refresh | Still exactly one "Premium plan" line in the wallet | Tutor phone |
| C.5 | Badge | S → search the subject; open T's profile | «مميز» badge on T's card and profile | Redmi |
| C.6 | Numbers | T → Premium plan | "Last 30 days": profile views = 1 (S's visit; T's own visits don't count), bookings, students | Tutor phone |
| D.1 | Search lift off | Admin: search lift = off. S → search the subject with no other filters, order "best match" | Same order as before T joined (note T's place) | Redmi |
| D.2 | Lift on | Admin: search lift = on. S → same search (pull to refresh) | T moves up a little (about half a star's worth), only among tutors in the list; "price" and "rating" orders don't change | Redmi |
| D.3 | | S → search another subject T doesn't teach | T never appears | Redmi |
| D.4 | Lift off again | Admin: search lift = off; S searches again | Usual order at once; T keeps the badge | Redmi |
| E.1 | Short balance | U has less than $5 → U → Premium plan | Red "Your balance is not enough. Top up your wallet first.", a "Top up" link to the wallet, the button greyed out | Second tutor |
| E.2 | Not approved | A pending tutor → Premium plan | "The premium plan is for approved tutors." | Any |
| F.1 | Stop renewal | T → Stop renewal | Dialog "Your premium plan stays until <date>, then ends. Nothing more is taken." → Stop renewal → "Ends on <date> and won't renew", button "Switch renewal on" | Tutor phone |
| F.2 | | Switch renewal on → Switch on | "Nothing is taken now"; wallet unchanged; "Renews on <date>" again | Tutor phone |
| G.1 | Admin: give days | Admin → Premium plan → pick U → Give days → 7 | U gets a notice "Premium days from Dars"; U's screen: "Premium days from Dars, ends on <date>, won't renew"; badge on U; nothing taken from U | Admin + second tutor |
| G.2 | Admin: refund | Admin → T's charge → Refund fee → note → Refund fee | T's balance +$5, wallet line "Premium plan refund", notice "Premium fee refunded"; the charge shows "Refunded" with no second button; T is still premium | Admin + Tutor phone |
| G.3 | | Try to refund the same charge again | Not possible (no button; the server also refuses) | Admin |
| G.4 | Admin: end | Admin → U → End plan → confirm | U loses the badge; nothing refunded | Admin |
| H.1 | Charges switch off | Admin: wallet charges = off | T stays premium (badge stays). T → Premium plan: nothing can be charged; Stop renewal still works. A new tutor can't join ("paused") | Admin + Tutor phone |
| H.2 | Whole plan off | Admin: whole plan = off | Badge gone everywhere, "Premium plan" row gone after refresh, search back to normal | All |
| H.3 | | Whole plan on again | T's plan and days are back | All |
| I.1 | Extras | T → Teaching tools: (only if Admin AI assistant is on) the ✨ assistant shows for T even if not chosen, with 30 drafts a day | Tutor laptop |
| I.2 | Arabic | Phone in Arabic | Every line on the plan screen, dialogs and notices in Arabic | Tutor phone |

Renewal (needs a day to pass, or the developer moves the dates on a test copy): the daily job runs at 09:00 Damascus.
With enough balance it takes $5 and says "Premium plan renewed"; short balance → "Top up to keep your premium plan" and
3 grace days with the badge kept; still short after that → "Premium plan ended". These are covered by the automatic
server tests (premium_plan.sql).

## To switch it on for real (owner)
1. Decide the price, the extras and whether a lower commission comes with it; set them in Admin → Settings.
2. Whole plan = on, then wallet charges = on. Leave the search lift off until a few tutors have joined, then try it on.
3. If anything looks wrong: switch off only the part with the problem (search lift, or wallet charges, or the whole
   plan). A charge that went wrong can be refunded in Admin → Premium plan → Refund fee.
