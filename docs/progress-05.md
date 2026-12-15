# Dars batch 5: progress (16 Dec 2026)

Rating pop-up after the lesson (6.3), three new profile stats (9.1) and quality badges (9.2). One migration, one PR, not merged. Built on top of batch 4 (PR #56), so merge #56 first.

File 08 is already built and is not rebuilt: review replies, the lessons count and the lesson summary stay as they are. The tutor's prompt opens the existing summary screen.

## Built
- **6.3 Rating pop-up.** When the student opens Dars after a lesson that ended (up to 7 days back), a sheet asks «كيف كان الدرس؟». One tap on a star sends the rating at once. Then, if they like, they pick up to 3 badges and write a comment; «لاحقاً» closes it. Closing without a star asks again after 24 hours.
  - **Reminder after 24 hours:** if the lesson is still not rated 24 hours after it ended, the server sends one push «How was your lesson?» (once per lesson, only up to 3 days after).
  - **Add later:** in My lessons, tap «تم التقييم» on a rated lesson to add badges or a comment (it opens with what was given).
  - **Tutor:** 10 minutes after a lesson ends, the tutor's home asks «اكتب ملخص الدرس» and opens the existing summary screen. After 30 minutes without a summary, the server sends one push too.
- **9.1 Profile stats** (under the rating, hours and students):
  - «حضور 98٪ من الدروس»: lessons the tutor kept in the last 180 days (cancelled by the tutor or reported «Tutor did not show up» count as missed). Shown after 5 lessons.
  - «4.5 درس لكل طالب»: delivered lessons per student. Shown after 3 students.
  - «يرد خلال 20 دقيقة»: the middle reply time to students' messages in the last 90 days. Shown after 3 replies.
  - Worked out every hour by the server and kept in their own table, so a tutor cannot change them.
- **9.2 Quality badges.** Students give up to 3 badges with their rating. The profile shows «ما يقوله الطلاب» with each badge and how many gave it. The search card shows the tutor's top 2 badges (a badge shows on the card after 2 students gave it).

## Badge list (suggested: please confirm the words)
| code | Arabic | English |
|---|---|---|
| clear | يشرح بوضوح | Explains clearly |
| patient | صبور | Patient |
| prepared | محضّر جيداً | Well prepared |
| on_time | ملتزم بالوقت | On time |
| encouraging | مشجّع | Encouraging |
| fun | درسه ممتع | Fun lessons |
| exam_ready | يجهّز للامتحان | Exam ready |

To change a word, hide a badge or add one: Supabase > Table editor > `review_badges` (edit `name_ar`, `name_en`, set `active` to false, or add a row). The app picks it up on the next start. Keep the `code` of a badge already given.

## Choices made for now (change any in review)
- At most 3 badges per rating.
- Thresholds before a stat shows: 5 lessons (attendance), 3 students (lessons per student), 3 replies (reply time); a badge shows on the search card after 2 students.
- Attendance looks back 180 days; reply time 90 days; a message never answered counts as 2 days.
- Rating reminder: 24 to 72 hours after the end; tutor summary reminder: 30 minutes to 72 hours.
- Lessons that ended before this migration get no late reminders.

## Skipped
- Nothing in batch 5 needs payments.

## Before you merge
1. Merge batch 4 (PR #56) first, with its SQL.
2. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261216000041_batch5.sql` (copy in the project files: `dars-batch5/run-in-supabase-batch5.sql`). Safe to run twice, deletes nothing.
3. CI green on the PR.

## Older builds
- They keep their old rating box (stars and a comment, no badges); their ratings still count.
- They don't show the new stats or badges. The search list and the tutor profile they read are unchanged.

## Phone checklist
1. As a student, finish a short lesson (or use one that ended today). Open Dars: the rating sheet shows. Tap 4 stars: it says the rating is sent.
2. Pick 3 badges; a fourth says at most 3. Write a comment, send.
3. My lessons: tap «تم التقييم» on that lesson: the badges and comment are there; change one and send.
4. Another lesson: close the sheet without a star. Reopen Dars: it does not ask again today. After 24 hours a push «كيف كان درسك؟» arrives.
5. As the tutor, 10 minutes after a lesson: the home asks for the summary; «اكتبه الآن» opens the summary screen.
6. Open a tutor with enough lessons: the profile shows attendance, lessons per student, reply time and the badges with counts. The search list shows up to 2 badges on the card.
7. An older build: rating a lesson still works.
