# Security review of PR #62 (build 83 fixes), 18 Dec 2026

Read-only review: nothing was changed in the code or in the live database. Checked: both migrations (`20261218000045_build83.sql`, `20261218000046_build83_admin.sql`), the `push-notifications` changes, the Android notification code, the admin page (`app.js`), the call page and the app changes, plus the live project (grants, row security, storage buckets, Supabase security advisors).

## Summary
| # | Severity | Finding |
|---|---|---|
| 1 | High | Windows app can open a dangerous file sent as a voice note (or chat file) |
| 2 | Medium | A student can block "No-show" by reporting a room join that the app sends itself |
| 3 | Medium | Cancel and decline reasons skip the contact-details filter and have no length limit |
| 4 | Low | The server lets a tutor cancel after the lesson started (only the app hides the button) |
| 5 | Low | The closed-package refund trigger has no cap of its own |
| 6 | Low | Secret settings are hidden from the history by their key name only |
| 7 | Low | A kept file name can use right-to-left characters to look like another type |
| – | OK | Everything else listed under "Checked and fine" |

## 1. High: Windows app can open a dangerous file sent as a voice note
- **Where:** `lib/widgets/media.dart` `openInComputerPlayer` (new in PR #62), `lib/screens/shared/chat_logic.dart` `mediaFileName`, `lib/services/doc_open_io.dart` `openDocument`; server `filter_message`; storage buckets `voice-notes` and `chat-files`.
- **What:** On Windows, a voice note is now downloaded and opened with the computer's default program. The saved name keeps the extension of the stored file. The server only checks that the stored path ends in 2–5 letters or digits (`\.[a-z0-9]{2,5}$`), and the buckets only check the content type the uploader declares. So a chat partner using a modified client can upload `…/1734500000000.exe` (or `.bat`, `.cmd`, `.vbs`, `.js`, `.hta`, `.scr`, `.msi`, `.ps1`) as "audio/mpeg" and send it as a voice note. When the Windows user presses play, the app saves `Dars-voice-123.exe` and asks Windows to open it, which runs it. The file comes from the app, not a browser, so Windows does not add the "downloaded from the internet" warning.
- **Same issue, older code:** chat documents (`ChatFile._open`, Round G2) do the same with any stored extension, falling back to `application/octet-stream`.
- **Who can do it:** anyone who can message the person (students can message tutors).
- **Fix (one small PR):**
  1. Server, in `filter_message`: allow only known extensions per kind. Voice: m4a, aac, mp3, ogg, oga, opus, wav, webm, mp4. Image: jpg, jpeg, png, webp, gif, heic. File: pdf, doc, docx, xls, xlsx, ppt, pptx, txt, plus video mp4, mov, m4v, webm, 3gp, mkv.
  2. App: `openInComputerPlayer` and `ChatFile._open` open a file only if its extension is on the same list; otherwise show "This file type can't be opened" and never open with `application/octet-stream`.
  3. Optional: a storage policy that checks the extension in `name` for these two buckets.

## 2. Medium: a student can block "No-show" with a self-reported join
- **Where:** `report_student_no_show` now refuses if `lesson_attendance` has a `join` row for the student. Those rows come from `log_lesson_attendance`, which the student's own app calls, from 1 hour before the start until 6 hours after the end.
- **What:** A student who never came can call `log_lesson_attendance(lesson, 'join', …)` (or just open the room for a second, even an hour early) and the tutor can no longer report a no-show. The tutor then has to mark it delivered, which the student can dispute.
- **Fix:** count only a join inside the lesson time (from start − 10 min to the end), and better, a join the relay or the other side confirms (both in the room at the same time, or a minimum stay). If a join is refused for that reason, let the tutor send it to the admin as a dispute instead of a dead end.

## 3. Medium: cancel and decline reasons skip the contact filter
- **Where:** `cancel_lesson(p_reason)` and `answer_booking_request(p_reason)`.
- **What:** The tutor's free text goes into the student's notice and onto the lesson card. Chat messages are checked for phone numbers and other contact details, but these reasons are not, so a tutor can pass a phone number to move the student off Dars. There is also no length limit (a very long reason goes into the push).
- **Fix:** trim to about 300 characters and run the same `contact_hidden` / `contact_hits` check; if it finds contact details, keep the reason for the admin but send "Reason hidden: it held contact details" to the student.

## 4. Low: tutor cancel after the start is allowed on the server
- `cancel_lesson` lets the tutor cancel any confirmed lesson, even after it started or ended; only the app hides the button (T.9). It gives the student a full refund, so it doesn't hurt the student, but it lets a tutor cancel instead of facing a no-show report or a dispute, and `tutor_cancelled` then counts it. Fix: refuse a tutor cancel after `starts_at` on the server.

## 5. Low: closed-package refund trigger has no cap
- `packages_closed_lesson_refund` refunds the share of any minutes that come back to a closed package, without checking it against what was paid minus what was already refunded (as `package_refund_due` does). Today only server functions change `used_minutes` (row security blocks clients), so it is not reachable from the app. Fix: cap it with the same "paid − already back" rule.

## 6. Low: secrets hidden by key name
- `admin_settings_last_changes` hides values whose key contains credential, secret, password or api_key. `turn_credential` matches, so the TURN password is hidden. A future secret named differently (for example `gemini_key`, `relay_token`) would show its value in the admin page. Fix: also match `key|token`, or mark secret settings in a column.

## 7. Low: right-to-left characters in kept file names
- `filter_message` removes control characters but not Unicode direction marks (U+202E and similar). The name must end with the real extension, so this can't hide an .exe, but a PDF can be named so that it reads as "photo…jpg" on screen. Display only. Fix: strip U+200E, U+200F, U+202A–U+202E, U+2066–U+2069 from the name.

## Checked and fine
- Every new or changed function is `security definer` with `search_path = public`.
- All `admin_*` functions call `require_admin()` first; `package_refund_due`, `refresh_tutor_stats` and the trigger function are not callable by clients.
- `report_student_no_show`, `cancel_lesson`, `answer_booking_request`, `buy_package`, `book_from_package` check the caller (`me()` refuses signed-out users) and lock the row.
- `buy_package` checks the subject belongs to the tutor.
- New columns (`lessons.tutor_cancelled`, `packages.subject_id/closed_at/closed_refund`): clients can only read their own rows (row security has no client insert/update on `lessons` or `packages`).
- `tutor_price` trial cap only lowers prices.
- Admin page: new tables escape names and numbers with `esc()`; the TURN password value is never sent.
- `push-notifications`: still refuses calls without the webhook secret; the DND change only lowers urgency. Not redeployed yet (live version 5, 16 Dec).
- Android: the quiet channel has no sound or vibration.

## Supabase advisors (live, 18 Dec)
Nothing new from PR #62. Standing items: 67 `security definer` functions callable without sign-in and 185 by signed-in users (expected for this app's RPC design; each checks the caller), "Leaked password protection" off in Auth settings (worth turning on), and 12 tables with row security on and no policy (server-only tables; fine).
