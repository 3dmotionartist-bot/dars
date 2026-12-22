# Tester list — lesson recording, board and voice (feature 7, 21 Dec)

Before testing: the owner ran `20261221000055_lesson_recording.sql` in the Supabase SQL editor, the PR is merged, the
new build is installed on every test phone, and in Admin → Settings:
- **Lesson recording** = on (keep days 30, longest recording 120 minutes — the defaults),
- for part F (deleting files): the `recording-cleanup` function is deployed and its database webhook is set up (see the end).
No change to the minimum app build is needed: an older app can't agree, so its lessons are never recorded.

Accounts: tutor T, adult student S (born 18+ years ago), teen student K (13-17, own account) linked to parent P.
One-to-one lessons booked for now (or starting within 15 minutes) with T: one with S, one with K.

| # | Item | Steps | Expected | Device |
|---|---|---|---|---|
| A.1 | Off | Admin switch off; T opens S's lesson room | No "Record" chip; no "Lesson recordings" row in the account menu | Tutor laptop (web) |
| A.2 | On | Switch on; both reopen the room | T and S see a "Record" chip in the room's top bar | Laptop + Redmi |
| B.1 | Agree | T → Record → reads the text (board and voice only, no video, kept 30 days, who can play) → "I agree to record this lesson" | Tutor ✓, Student not yet; "The student was asked to agree" | Tutor laptop |
| B.2 | | S's phone | A question "The tutor asks to record the lesson" with the same text | Redmi |
| B.3 | | S → "No, thanks" | Nothing records; T's sheet still shows Student not yet; "Ask the student again" works | Redmi + laptop |
| B.4 | | T asks again, S → "I agree" | Both ✓; T sees "Start recording" | Both |
| C.1 | Record | T → Start recording | A red "Recording 0:05…" chip on BOTH sides | Both |
| C.2 | | Talk 6+ minutes, draw on the board, add a page, open a PDF page and write on it | Nothing slows down; the chip's clock runs | Both |
| C.3 | | S mutes the microphone in the call for ~30 s, then unmutes | (Checked in E.3: silence there) | Redmi |
| C.4 | | S → the chip → Stop recording | Chip goes away on both sides; "The last pieces are uploading" | Redmi |
| C.5 | | Admin → Lesson recordings | One row, status Ready, about 1-2 MB, deleted on (stop + 30 days), no play button | Admin |
| D.1 | Take back | Start again, then T → chip → "Take back my yes" | Recording stops on both sides; Start needs T's yes again | Laptop |
| D.2 | Leave and come back | Start again, S closes the room and opens it again within a minute | S's chip shows Recording again; S's voice continues in the recording | Redmi |
| E.1 | Play | S → Account → Lesson recordings → the recording | The board appears as it was; play | Redmi |
| E.2 | | Listen | Both voices, in time with each other and with the board (strokes appear when they were drawn) | Redmi |
| E.3 | | Jump to the muted part (C.3) | S's voice is silent there; T's voice plays | Redmi |
| E.4 | | Drag the slider back and forward; change speed 1× → 1.5× → 2× | Board and voices follow; no double voices | Redmi |
| E.5 | | Same recording on the tutor's web app | Plays the same | Tutor laptop |
| E.6 | | A file page in the replay | Shows the writing on a blank page with the note "A file's page (the writing only…)" | Redmi |
| F.1 | Delete | S → Lesson recordings → delete icon → Delete | Gone from S's and T's lists; Admin shows Deleted | Redmi + laptop |
| F.2 | | Admin → Lesson recordings (after the cleanup function is set up) | "files waiting to be removed" goes to 0 within a minute | Admin |
| G.1 | Teen | T and K agree in K's lesson room | Sheet shows "Student's parent: Not yet"; Start is not offered; K is told the parent must allow it in Family | Laptop + 2nd phone |
| G.2 | | P → Account → My children → K → ⋮ → Lesson recording → switch on | Saved | Parent phone |
| G.3 | | T starts recording, then P switches it off again | The recording stops on both sides | All |
| G.4 | | P → Lesson recordings | Sees K's recording and can play and delete it | Parent phone |
| H.1 | Windows tutor | T in the Windows app, S on the phone, both agree, record 2 minutes | Windows shows "This device can't record your voice; the other device records it"; the replay has both voices (T's from S's phone) | Windows + Redmi |
| H.2 | Older app | S on an older build in the room | S can't agree, so T can't start | Old phone |
| I.1 | Phone closes | Record, then swipe Dars away on S's phone mid-piece, open it again | Pieces already finished go up; at most the last 5 minutes of S's voice are missing | Redmi |
| I.2 | No internet | Record with S's Wi-Fi off for a few minutes, then on | The pieces go up when the internet is back | Redmi |
| J.1 | Group | Open a group lesson room | No Record chip (group lessons can't be recorded yet) | Any |

After a test round, the owner can delete test recordings in Admin → Lesson recordings.

## Setting up the file removal (owner, in the dashboards; never in chat)
1. `DARS_HOOK_SECRET` is already in Supabase → Edge Functions → Secrets.
2. Deploy: `supabase functions deploy recording-cleanup --no-verify-jwt`
3. Supabase → Database → Webhooks → new webhook `dars_recording_cleanup` on table `recording_purge_queue`, event Insert,
   type Supabase Edge Functions → `recording-cleanup`, POST, header `x-dars-hook: <DARS_HOOK_SECRET>`.
Until then, expired and deleted recordings can't be played or read by anyone; their files just take space.
