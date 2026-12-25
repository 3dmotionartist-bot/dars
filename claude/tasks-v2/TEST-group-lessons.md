# Tester list — group lessons (feature 6, 21 Dec)

Before testing: the owner ran `20261221000054_group_lessons.sql` in the Supabase SQL editor, PR A and PR B are merged,
the new build is installed on every test phone, and in Admin → Settings:
- **Minimum app build** = the first build with group lessons (older builds can't open the group room),
- **Group lessons** = on (fewest 2, most 6, check time 6 hours — the defaults),
- for parts G (video): the Cloudflare SFU app is set up and the `group-call` function is deployed (see the end).

Accounts: 1 approved tutor (T) who teaches maths, 3 students (S1, S2, S3) at the same study level, S1 and S2 with
some Dars balance, S3 with none. A 4th student at another level (S4) for A.6.

| # | Item | Steps | Expected | Device |
|---|---|---|---|---|
| A.1 | Publish | T → Home → "My group lessons" → New group lesson: maths, tomorrow 17:00, 60 min, 3 seats, fewest 2, price | Published; the card shows "0 of 3 seats taken", "Needs 2 more students" | Tutor laptop |
| A.2 | | Try a time 3 hours from now | Refused: "at least 7 hours from now" | Tutor laptop |
| A.3 | | Try a second group at the same time | Refused: "already has a lesson at this time" | Tutor laptop |
| A.4 | | Book a one-to-one lesson with T at that time (as S4) | Refused: the tutor already has a lesson | Browser |
| A.5 | Find | S1 → Home → "Group lessons" | The group shows with tutor, time, seats, price | Redmi |
| A.6 | | S4 (other level) opens it and books | Refused: "for another study level" | Browser |
| B.1 | Book | S1 → the group → Book a seat → use balance (enough) | Seat booked; "1 of 3"; the lesson shows in S1's lessons with a "Group lesson" pill | Redmi |
| B.2 | | T's notifications | "New student in a group lesson" | Tutor laptop |
| B.3 | | S3 (no balance) → Book → pick a transfer method | Goes to the transfer screen; the seat waits for payment; "2 of 3" | 2nd phone |
| B.4 | | S2 books | "3 of 3"; nobody else can book ("full") | Browser |
| B.5 | | S1 → the lesson card | No "Reschedule" button; "Group lesson" and "Cancel" are there | Redmi |
| B.6 | | T → Lessons → one student's seat → Cancel (if a button shows) | Refused: cancel the whole group instead | Tutor laptop |
| C.1 | Check time | Set "check time" to 0 hours in Admin, publish a group starting in ~1 hour, only S1 pays | At the start minus 0 h (≤5 min later) the group is cancelled; S1 gets the full amount back; S1 and T are told | Redmi + laptop |
| C.2 | | Same with S1 and S2 paid | "Goes ahead" notice to T; the card shows "Going ahead" | Tutor laptop |
| C.3 | | After C.1/C.2, put "check time" back to 6 | — | Admin |
| D.1 | Cancel rules | S2 cancels their seat a day ahead | Full refund; the group still goes ahead if it had enough | Browser |
| D.2 | | T → the group → "Cancel the group lesson" (before the start) | Every student refunded in full; each told; the group shows "Cancelled" | Tutor laptop |
| E.1 | Room | 15 minutes before the start: S1 → lesson → Join; T → group → Open the lesson room | Both enter the group room (tabs Video, Board, Chat on the phone; side by side on the laptop) | Redmi + laptop |
| E.2 | | S3 (seat not paid yet) tries to open the room | Not allowed | 2nd phone |
| E.3 | Chat | Each writes in Chat; S1 writes a phone number | Everyone sees each message with the sender's first name; the number is hidden | All |
| E.4 | Board | T draws on the Board; S1 and S2 watch, then S1 draws | Strokes show on every device within a second | All |
| E.5 | | S2 leaves and joins again | The board comes back as it was | Browser |
| E.6 | | T taps "Clear" | Cleared on every device (students have no Clear) | All |
| F.1 | After | T → the group → "Summary for the group", then "Mark delivered" (build 107: shows once 75% of the lesson time has passed; only students who joined the room are delivered) | Each student (and linked parent) gets the summary; each seat delivered; T's earnings = price minus commission per student | Laptop + phones |
| F.2 | | Right after the lesson ends (build 107 rule) | Each student gets the rating box at once (in the app, after the end); T gets ONE alarm before the lesson and ONE summary prompt per group, not one per student | All |
| F.2b | | Next day, a student who did NOT rate | One reminder «كيف كان درسك؟» about 24 hours after the end; a student who already rated gets none | Phones |
| F.3 | Admin | Admin → Group lessons | The list with seats, paid, check time, status; "Chat" shows the messages; "Cancel group lesson" refunds everyone | Admin |
| G.1 | Video (after the Cloudflare setup) | T + 2 students in the room, camera on | Each sees the others' video and hears them | Laptop + 2 phones |
| G.2 | | A student on mobile data (not Wi-Fi) | Still sees and hears the others (small picture, 15 frames a second) | Redmi on data |
| G.3 | | One student leaves | Their tile goes within ~6 seconds | All |
| G.4 | | Mic / camera buttons | Others stop hearing / seeing that person | All |
| G.5 | Before the setup | Enter the room before Cloudflare is set up | Video tab says "Group video is not set up yet"; board and chat still work | Any |

## Cloudflare setup for the group video (the owner, never in chat)
1. Cloudflare dashboard → Realtime → SFU → Create application → copy the **App ID** and the **App token**.
2. Supabase → Edge Functions → Secrets: add `CF_REALTIME_APP_ID` and `CF_REALTIME_APP_TOKEN`.
3. Deploy the function: `supabase functions deploy group-call` (or ask in the thread and I deploy it after your OK).
Price (Cloudflare's page, 20 Dec): $0.05 per GB sent to users, the first 1,000 GB a month free (shared with the TURN relay).
