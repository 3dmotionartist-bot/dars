# Dars — every feature and where it stands (18 Dec 2026)

Updated version of the 14 Dec list (the 14 Dec file was on Moaaz's PC, not in the repo). Same numbers 1–41 as then, plus the parts built before 14 Dec, the fix rounds and the launch steps.

**Status words**
- **Done and tested:** built, and a tester session or the full app test passed it on a real device.
- **Done, retest:** built, a tester found a problem, it was fixed; the fix still needs a device check.
- **Done, not tested:** built and covered by automated tests, but no tester result on record.
- **Off:** built, switched off on purpose.
- **Not built.**
- **Waiting for decision:** Moaaz decides first.

Where the test result came from: tester session 1 (build 81, 16 Dec), session 2 (build 82, 17 Dec), the build 83 full app test and the 18 Dec tester rounds (builds 84, 85). The detailed session reports are on Moaaz's PC, so a few "not tested" items may already have passed there. Every test still to run is in `TEST-round-next.md`.

## Step 1 — Before the lesson (batch 4, PR #56)
| # | Feature | Status |
|---|---|---|
| 1 | Emails (booking, move / cancel, reminder, weekly parent summary, settings, unsubscribe) | Off (built; needs a Resend key and a verified domain). Payment and payout emails not built (payments postponed) |
| 2 | «تم الحجز» pop-up with tick, countdown, add to calendar | Done and tested |
| 3 | Reminder times, offline alarm, ring at the start, sounds | Done and tested. Ring at the start (I.6): done, retest. Alarm stopping inside the lesson (PR #64): done, not tested on a phone |
| 4 | «نكز» nudge | Done and tested |
| 5 | Detailed booking notification | Done and tested |
| 6 | Get-ready card 10 minutes before | Done and tested |
| 7 | Camera and mic check | Done and tested |

## Step 2 — Rating and profile stats (batch 5, PR #57)
| # | Feature | Status |
|---|---|---|
| 8 | Rating after the lesson (one tap, badges, comment, tutor summary prompt) | Done and tested. Badges limit (K.2): done, retest. "Later" now asks 24 h after the lesson end, with matching text (this PR): done, not tested |
| 9 | Profile stats (attendance, lessons per student, reply time) | Done, not tested (H.13 never ran: test tutor had too few lessons) |
| 10 | Quality badges on profile and search card | Done, not tested (same). Badge words were my suggestion; Moaaz can change them in `review_badges` |

## Step 3 — Tutor page and booking (batch 6, PR #49)
| # | Feature | Status |
|---|---|---|
| 11 | "What happens in the first lesson" text | Done and tested |
| 12 | «تم التحقق من السجل» badge | Done and tested |
| 13 | Starts every 15 / 30 / 60 minutes | Done and tested |

## Step 4 — Lesson room A (batch 7, PR #50)
| # | Feature | Status |
|---|---|---|
| 14 | Room layout, phone layout, «فتح المكالمة العادية» | Done and tested (tablet freeze fixed in PR #59) |
| 15 | Camera + screen share together | Done, not tested (J.12 not confirmed run) |
| 16 | Board: undo, eraser, text, zoom, colours | Done and tested |
| 17 | Board for every subject (shapes, paper, maths symbols, pages, reactions) | Done and tested. Photo from the phone (J.8): done, retest |
| 18 | Countdown timer | Done and tested |
| 19 | YouTube in sync | Done and tested (devices without WebView get "Open on YouTube", PR #62: not tested) |
| 20 | PDF / pictures together, write on top | Done and tested (PDFs fixed in PR #59) |
| — | Board text masked before it reaches the other side (this PR) | Done, not tested |

## Step 5 — Lesson room B (batch 9, PR #51)
| # | Feature | Status |
|---|---|---|
| 21 | Shared notes | Done and tested. Contact details masked live before sending (this PR): done, not tested |
| 22 | «تصحيح» correction + short clips | Done and tested |
| 23 | Review cards | Done and tested |
| 24 | «مساحتي», homework, parent view | Done and tested. Slow first load (K.6) and parent view on the tablet (K.12): done, retest. Error instead of an empty «مساحتي» when it can't load (this PR): done, not tested |
| 25 | «جرّب الغرفة» practice room | Done and tested |
| 26 | Download boards and notes as PDF | Done and tested |
| 27 | Task before the lesson | Done and tested |

## Step 6 — After the lesson and live help (batch 10 + Gemini, PR #53, #55)
| # | Feature | Status |
|---|---|---|
| 28 | AI draft of the lesson report (Gemini) | Waiting for decision: on for test accounts only. Gemini doesn't serve Syria even on the paid tier; my suggestion is off at launch |
| 29 | Participation meter | Done and tested |
| 30 | Duty hours for live help | Done, not tested (no group O result on record) |

## Step 7 — Teaching tools (batch 11, PR #54)
| # | Feature | Status |
|---|---|---|
| 31 | Games (4 kinds), live or as homework | Done and tested. Game in the room (J.16): done, retest. Delete a whole game (this PR): done, not tested |
| 32 | Timed lesson plan, carry-over, templates | Done and tested |
| 33 | Materials library | Done, retest (P.4 fixed in PR #60). Library is empty: waiting for Moaaz's files and the final copyright rule. Delete a whole material (this PR): done, not tested |
| 34 | Level test | Done and tested |

## Step 8 — Speed and safety for many users (batch 8, PR #52)
| # | Feature | Status |
|---|---|---|
| 35 | One private live channel per user | Done and tested |
| 36 | Private call and lesson rooms | Done and tested. Public channels still open for older builds until Moaaz runs the close step (SQL + Supabase switch + probe). Non-member refused (PR #64): done, not tested on a device |

## Fixes and safety (PR #58–#64 and this PR)
| Item | Status |
|---|---|
| Reviewer fixes: public_tutors view, function search_path (PR #58) | Done and tested (Supabase advisor clean) |
| Session 1 fixes, 13 items (PR #59) | Done and tested (session 2) |
| Session 2 fixes (PR #60) | Done, retest: J.8, J.16, I.6, N.10, P.4, K.2, K.6, K.12 |
| Build 83 full test fixes (PR #62): spinners, offline start, packages subject, price filter, DND calls, corner window, reconnect, file names, admin refunds and settings history | Done, not tested (69 tests in part 2 of `TEST-round-next.md`). DND quiet missed call needs the push-notifications redeploy |
| Contact filter on every shared text, server side (PR #64) | Done, not tested on devices |
| Refund notices in SYP (PR #64) | Done, not tested |
| Program files can't be sent or opened as files or voice notes (this PR) | Done, not tested |
| Only 2+ minutes inside the lesson time counts as attendance for the no-show rule (this PR) | Done, not tested |
| Server refuses a tutor's cancel after the start (this PR) | Done (automated tests only, no app button) |
| Closed-package refund capped at what the student paid (this PR) | Done (automated tests only) |
| Settings history hides secrets by a fixed list (this PR) | Done, not tested |
| Hidden right-to-left marks removed from file names, real type shown (this PR) | Done, not tested |
| Failed load shows "could not load, try again" and keeps the saved list (this PR) | Done, not tested |

## Built before 14 Dec (all done and tested in earlier rounds)
- Booking, wallet top-up by receipt, cancel and refund rules, packages, trial lesson, first-lesson-not-right refund.
- Chat with voice notes, files, photos, calls, chat calls, contact filter, block and report.
- Tutor replies to reviews, lesson count on reviews, lesson summary for student and parent.
- Favourites, fixed booking bar, «متاح الآن», working hours, verified tick, level and curriculum filters.
- Live help, saving the board to the chat, teaching from the computer, Windows tray, laptop ringing.
- Password eye, forgot / change password, year of birth with parent approval, parent accounts.
- Admin dashboard: tutors, students, payments, reports, library, settings.

## Launch (batch L) — see `LAUNCH-PLAN-18dec.md`
| Step | Status |
|---|---|
| Push-notifications redeploy (DND calls) | Not done: Moaaz approved, waiting on his click or his word for me to deploy |
| Close public Realtime + raise minimum app build | Prepared (SQL set to build 87), not run |
| Cloudflare relay O1–O3 and two-network tests | Not built |
| Load test on dars-test | Not run (needs the dars-test key as a CI secret) |
| Full test round on the final build | Not run |
| Remove the APK from Pages | Not done |
| Supabase Pro, sign-in limits | Not done (Moaaz) |
| Terms and Privacy pages | Not built |
| First tutors | Not started (Moaaz) |
| Rotate the TURN password (shown once in a tester log) | Not done (Moaaz) |

## Postponed or waiting for decision
| # | Feature | Status |
|---|---|---|
| — | Online payments and payouts (anything needing a bank account) | Not built: postponed on 15 Dec |
| 37 | Group lessons | Waiting for decision |
| 38 | Full lesson video recording | Waiting for decision (suggested: no) |
| 39 | AI teaching assistant | Waiting for decision (no AI provider serves Syria today) |
| 40 | Chat during the current call (7.2) | Waiting for decision (the room already has a chat) |
| 41 | Premium tutor account | Waiting for decision (business model) |
