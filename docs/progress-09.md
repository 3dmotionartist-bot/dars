# Dars batch 9: progress (15 Dec 2026)

Lesson room part B (file 13 part B, 14.3, 14.4). Branch `claude/project-thread-ewo8ww`, one PR, not merged. Built on batch 7 (PR #50).

The detailed item files for batch 9 were not in the repo, so each item was built from its line in the feature list; every choice is listed below so you can change it in review.

## Built
- **21 (13.4) Shared notes.** A new «ملاحظات» tab in the lesson room. Both people type in it; each sees the other's text within a moment. A maths symbol bar (² ³ √ π ÷ × ≤ ≥ ≠ ∞ θ ± ° …) puts a symbol where the cursor is. The notes are saved to the lesson every few seconds and when leaving, and come back when the room opens again.
- **Board saved too.** The board of each lesson is saved (every 20 s when it changed, and on leaving) so it can be seen after the lesson and put in the PDF.
- **22 (13.5) Correction and short clips in chat.** Long-press (or the message menu) on the other person's message > «تصحيح»: edit the text and send. It shows as a correction: the original crossed out, the corrected text in bold. Attach > «سجّل مقطعاً قصيراً (دقيقة)» records a video up to 60 s (phones).
- **23 (13.6) Review cards.** Tutor or student adds cards (front / back) for a student. The student reviews: the card shows the front, «أظهر الجواب», then Again / Hard / Good / Easy. Each answer sets when the card comes back (10 min up to a year), the same rule on the server and in the app.
- **24 (13.7) The student's workspace.** «مساحتي» on the Lessons screen (student), «مساحة الطالب» in My students (tutor), «مساحة الدراسة» in Family (parent). Three tabs: Homework, Cards, Lessons. Lessons lists past lessons with their saved notes, board and files.
- **24 (13.7) Homework.** The tutor gives homework with a title, details and a due date («واجب جديد» in My students or in the workspace). The student answers with text and up to 6 photos or PDFs; the tutor reviews with a comment. The student gets a notification when homework is given or reviewed; the tutor when it is answered. The parent sees all of it (read only).
- **25 (13.7) «جرّب الغرفة».** A card on the tutor's dashboard opens the lesson room alone, with no call and no saving, to try the board, notes, timer and tabs before a real lesson.
- **26 (14.3) PDF.** In the workspace > Lessons > a lesson > «تنزيل PDF»: one PDF with the notes pages and the board pages.
- **27 (14.4) Task before the lesson.** On an upcoming lesson the tutor taps «مهمة قبل الدرس» to give a short task (due when the lesson starts). The student sees it on that lesson's card and answers it like homework.

## Before you merge
1. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261215000035_batch9.sql` (safe to run twice, deletes nothing). It adds the tables `lesson_notes`, `lesson_boards`, `review_cards`, `homework`, the private `homework` storage bucket and its rules, the functions for saving and reading them, and Arabic texts 1401 to 1427.
2. CI green on the PR (checks and the Windows build).

## Laptop + phone checklist (one round: tutor on the laptop, student on the phone)
1. Laptop (tutor): dashboard > «جرّب الغرفة». The room opens with a note in place of the call. Draw, open «ملاحظات», type, use the symbol bar, then «إنهاء التجربة».
2. Both: Join a test lesson. Laptop: «ملاحظات» tab, type `x² + 3 = 12`. The phone shows the text. Phone: add a line. The laptop shows it.
3. Laptop: draw on the board. Leave the lesson on both, wait 10 s, join again: the notes and the board are still there.
4. Phone (student): Lessons > «مساحتي» > Lessons tab > that lesson: the notes and the board show. «تنزيل PDF»: a PDF opens with the notes and the board.
5. Phone: in chat with the tutor send `I goed to school`. Laptop: the message menu > «تصحيح» > change to `I went to school` > send. Both see the correction with the old text crossed out.
6. Phone: chat > attach > «سجّل مقطعاً قصيراً». Record a few seconds and send. The laptop plays it.
7. Laptop: My students > the student > «واجب جديد»: title, details, due tomorrow. The phone gets a notification and sees it in «مساحتي» > Homework.
8. Phone: open the homework, write an answer, add a photo of a notebook page, send. The laptop: «مساحة الطالب» > Homework shows the answer and photo; add a comment and mark it reviewed. The phone gets a notification and sees the comment.
9. Laptop: in «مساحة الطالب» > Cards > «أضف بطاقة»: `كتاب` / `book`. Phone: «مساحتي» > Cards > start review: answer Good; the card leaves the list until tomorrow.
10. Laptop: Lessons > an upcoming lesson > «مهمة قبل الدرس»: `Read page 4`. The phone shows it on that lesson's card and can answer it.
11. Parent account linked to the student: Family > the student > «مساحة الدراسة». The homework, cards count and lessons show, read only.
12. An older build (batch 7) on the phone in a lesson with the laptop: the board works as before; the notes do not show on the old phone, nothing breaks. A correction sent to an old build shows as a reply that starts with ✏️.

## Choices made for now (change any in review)
1. Correction is a reply that starts with ✏️ (no new database column), so older builds show it as a normal reply. Either person can correct the other's text message.
2. Short clips: phones only, 60 seconds, sent as a video message.
3. Notes: the whole text is shared each time; if both type at the same moment, the one still typing keeps their text. Saved by whoever typed last. 20,000 characters at most.
4. Board saved by both sides every 20 s when it changed and on leaving; restored only when the room opens empty with nobody else there.
5. Practice room: no call, no chat, nothing saved, no files or photos.
6. Review rule: the common SM-2 rule (Again 10 min; Good 1 day, 3 days, then × ease; Easy longer; up to 365 days). At most 20 new cards in one review.
7. Homework answer: text and up to 6 photos or PDFs (10 MB each), can be changed until the tutor reviews it. The tutor can cancel homework that is not answered yet.
8. Task before a lesson: one per lesson, due when the lesson starts; the tutor can change it.
9. Parents see the workspace through an approved parent link (accounts of their own). Child profiles without an account are the parent's own already.
10. PDF: the notes, then each board page as a picture. Drawings on PDF file pages are not included.
11. Notifications use the existing push messages (tapping opens the app, not a specific screen).

## Tests
- App: `test/batch9_test.dart` (21 tests: notes syncing, ties and typing, saved notes, the symbol bar, correction, the review rule and queue, homework states and order, the workspace reader, PDF page breaks, the notes tab between two rooms, the practice room). Full app suite passes; `flutter analyze` no errors or warnings.
- Server: `tests/batch9.sql` (who can read and save notes, boards, cards and homework; parents linked and not linked; refusals; homework files; runs twice). Full backend suite passes.

## Time
Started 15 Dec 07:06 Damascus; PR opened about 07:30.
