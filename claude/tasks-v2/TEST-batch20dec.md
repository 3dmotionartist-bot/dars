# Tester list — batch "20 Dec" (items 1, 2, 4, 7-11)

Before testing: the owner ran `20261220000052_batch20dec_a.sql` (PR A) and `20261220000053_batch20dec_b.sql` (PR B)
in the Supabase SQL editor, the PRs are merged, and the new build is installed. Admin pages update ~10 min after the merge.

| # | Item | Steps | Expected | Device |
|---|---|---|---|---|
| 1.1 | Price filter (3.1) | Student account → Tutors tab | No number on the filter button, tutors listed (not 0) | Browser + Redmi |
| 1.2 | | Tap the filter button | The filter sheet opens (level, curriculum, gender, mode, price) | Browser + Redmi |
| 1.3 | | Set price "up to" just above your level's price of one tutor and just below another's | Only the cheaper one stays; card prices are your own level's price | Browser |
| 1.4 | | Pick another study level in the filter, Apply | Filter button shows 1; prices filter at that level, cards still show your level price | Browser |
| 2.1 | Admin settings (10.2) | Admin → Settings: change any setting, Save (3 times) | The reports and help-request numbers in the menu stay on screen (no blink) | Admin |
| 4.1 | Admin Today | Sign in to Admin | The first page is "Today" with 10 tiles and short lists | Admin |
| 4.2 | | Tap each tile / "Open" | Goes to Payments, Lessons (cancelled), Alerts, Reports, Live help, Invites, Problems | Admin |
| 4.3 | | On a phone, end a call that never connects (other side offline / data off) | Within a minute it shows under "Failed calls" | Redmi + Admin |
| 7.1 | Share my profile | Approved tutor → Home → "Share my profile" | Sheet with the link, WhatsApp, Facebook, Copy | Redmi |
| 7.2 | | Send the link by WhatsApp to a phone WITHOUT Dars | Preview with the Dars image; the page shows name, photo, subjects, "from" price, rating; no number or contact | 2nd phone |
| 7.3 | | Tap "Book in Dars" there | Opens the web app on that tutor's profile (after sign-in) | 2nd phone |
| 7.4 | | Tap the link on a phone WITH the new Dars build | The app opens on that tutor's profile | Redmi |
| 8.1 | Start checklist | New / incomplete tutor → Home | Card "Get your profile ready" with % and the missing steps | Redmi |
| 8.2 | | Tap each missing step, finish it, come back | The step disappears, % goes up; at 100% the card hides | Redmi |
| 8.3 | | Admin → Tutors | "Profile ready" column with each tutor's %; hover shows what is missing | Admin |
| 9.1 | Data saver | Account → Data saver → "Lower video quality"; start a lesson with video | Video is smaller/softer; the choice is still there after closing the app | Redmi |
| 9.2 | | Lesson room → network button → "Voice + board only" | Both cameras stop, voice and board go on | Redmi + laptop |
| 9.3 | | After a lesson: Account | "Data used in the last lesson: X MB · N min" | Redmi |
| 10.1 | Report a problem | Account → Report a problem: type a line, keep the screenshot, Send | "The Dars team got your report" | Redmi + browser |
| 10.2 | | Lesson room → bug button → send | Same; Admin shows place "Lesson room" and the lesson number | Redmi |
| 10.3 | | Admin → Problems | The report with build, device, network, last error; Screenshot opens; Seen / Solved work; Today shows it | Admin |
| 11.1 | Admin export | Admin → Export for the accountant → pick this month → each of the 4 buttons | 4 CSV files download and open in Excel with Arabic names readable | Admin |
| 11.2 | | Open the same page signed in as a non-admin (web app account) | Not possible (Admin refuses the sign-in; the server answers "Admins only") | Browser |
