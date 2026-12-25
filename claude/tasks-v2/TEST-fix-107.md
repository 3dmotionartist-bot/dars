# Retest: build 107 fixes (18 items, one PR)

Before: run SQL 062 (build107_fixes) in the Supabase SQL editor, then merge. Right after the merge, sign in to Admin again: it asks you to set up the two-step sign-in (scan the QR code with Google Authenticator or Microsoft Authenticator, type the 6-digit code). Then install the next build.
AI assistant: after the merge the ai-assistant function needs a new deploy (separate OK). Admin -> Settings -> AI assistant model: gemini-3.8-flash (or leave empty), prices 0 / 0 on the free tier.

| # | Item | Steps | Expected | Device |
|---|------|-------|----------|--------|
| 1 | AI game maths | Tutor -> assistant -> Game, topic "adding fractions", Match type | Pairs are right (1/2 + 1/3 = 5/6). The banner starts "Check every answer before saving or sending." | Redmi |
| 2 | Slow draft | Ask on a slow connection (or the first request of the day) | After about a minute without a draft: "No draft came back within a minute. Press Try again." and a Try again button that asks again | Redmi |
| 3 | Tutor notice | Open the assistant | Fixed line at the top: "What you write is sent to Google Gemini. Never write a student's name, phone or personal details." (AR + EN) | Redmi |
| 4 | Button + title | Tutor -> teaching tools on the Redmi | The assistant buttons have a visible border; the panel title is shown whole ("مساعد الذكاء الاصطناعي") | Redmi |
| 5 / 18 | Lesson summary text | Student -> My lessons -> Previous; tutor -> My lessons -> Past, a lesson with a summary (Arabic) | The summary uses the whole card width; no letter-by-letter breaking | Redmi + tutor phone |
| 6 | ")" alone | Tutor -> Earnings; tutor -> My students (totals at the top) | Amount in pounds on one line, "($…)" small under it; ")" never alone | Redmi |
| 7 | Admin Today counter | Try an under-13 sign-up on a phone while Admin -> Today is open | The refused count goes up within 15 seconds without pressing Refresh (also when you open Today again) | Admin |
| 8 | WhatsApp link | Website footer, Contact page, Tutors page with no result; app -> Account -> Support and Home "Need help booking?" | With no number in Admin -> Settings -> Support WhatsApp (or still +963000000000): no WhatsApp link on the site, the app says the number is not set yet. Set a real number: the links open WhatsApp on it | Browser + Redmi |
| 9 | Group: one per group (F.2) | Group lesson with 2 students | Tutor gets ONE alarm per reminder time and ONE "write the summary" item for the group; writing it once fills it for every student | Tutor phone |
| 10 | Rating rule | After a lesson ends | Rating box right after the end; one reminder next day only if not rated (TEST-group-lessons F.2 / F.2b updated) | Phones |
| 11 | Join on notices | Stay on the notifications screen from 15 minutes before a lesson | A Join button appears on that lesson's notice (no need to go back to Home) | Redmi |
| 12 | New homework + keyboard | Tutor -> My students -> New homework, type in Details | The box scrolls; the due-date line never covers the buttons | Redmi |
| 13 | Parent price (T.4) | Parent with a child profile at a cheaper level -> tutor -> Book | "Lesson for" is the first choice; with the child chosen every price shown is the child's level price (e.g. 2,000), the same as charged. The tutor page lets a parent pick the level and starts on the first child's level | Parent phone |
| 14 | Admin two-step | Sign out of Admin, sign in | Password, then a 6-digit code from the authenticator app. A wrong code says so. Without the code nothing in Admin loads | Admin |
| 15 | Parent level | New parent account -> Account | Under the name only "ولي أمر / Parent", no school level | Parent phone |
| 16 | 12-hour time | Chat with a tutor outside the lesson time -> tap the grey call button | "… Next lesson: today 9:15 PM" (12-hour, ص/م in Arabic) | Redmi |
| 17 | Mark delivered | Tutor: a 60-minute lesson, 7 minutes in, student not in the room | No Mark delivered button; a line says from when (45 minutes after the start). At 45 minutes with the student never in the room: pressing it shows "The student did not join this lesson…". After the student joined: it works. Group lesson: same time rule; only the students who joined are delivered | Tutor + student phones |

Emergency (only if Admin two-step ever locks you out): in the SQL editor run
`update app_settings set value = 'false' where key = 'admin_mfa_required';`
or remove the factor in Supabase -> Authentication -> Users -> the admin -> MFA.
