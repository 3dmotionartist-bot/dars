# Retest after SQL 061 (signed-out lock-down)

Run on the live app/website after you run 061 in the Supabase SQL editor. Each check: expected result.

## Signed out
1. Website home page: tutor list shows (not the sample tutors).
2. Public tutor page `/tutor/?id=<a real tutor id>` in a private browser window: name, photo, price, stats show.
3. Guest call link (`/call/?room=...`) in a private window: the page opens, camera/mic prompt, the call connects.
4. Website "help request" form: sends, and the request shows in Admin → Help requests.
5. App sign-up with email: account made, birth year step works.
6. App sign-up with phone code (OTP): code arrives, account made.
7. App sign-up with a year under 13: refused; Admin → Today refusal count goes up by 1.

## Signed in (nothing should change)
8. Student: tutor list, open a tutor, prices per level, free times, book a lesson, cancel it.
9. Student: chat with a tutor, report a conversation.
10. Tutor: set lesson link, mark delivered, request payout screen opens.
11. Admin dashboard: Today numbers, change a setting and change it back, verify a tutor screen opens.
12. Premium badges still show on tutor cards (if the premium switch is on).

## Quick server check (SQL editor, read-only)
13. `select count(*) from pg_proc p where p.pronamespace='public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'EXECUTE');` → **5**
14. Supabase → Advisors → Security: "Public Can Execute SECURITY DEFINER Function" lists only the 5 kept ones.
