# Dars batch 7: progress (15 Dec 2026)

Lesson room part A (file 13 part A, 14.1, 14.2). Branch `claude/project-thread-2afmkv`, one PR, not merged.

## Built
- **13.1 The lesson room.** "Join lesson" on a booked lesson now opens the lesson room. Today's call (the same screen, unchanged) sits inside it:
  - Computer (Windows app, web on a computer): work area in the middle, the call and the lesson chat on the right.
  - Phone: the work area fills the screen, the call is a small video bubble at the top right. Tap the bubble to see the call big; "Back to the board" returns. The chat opens from the chat button.
  - Tabs: Board, File, Video, and Screen on computers.
  - «فتح المكالمة العادية» at the top leaves the room for the normal call of the same lesson (asks once first). The other side stays in the lesson and reconnects.
  - The Dars team can switch the room off for everyone: Supabase > app_settings, key `lesson_room`, value `false` (back on with `true`). With it off, Join lesson opens the normal call as before.
- **13.1 / 7.3 Camera and screen together** (computers): Screen tab > "Share the screen". The camera stays on in the call; the other side sees the screen in its Screen tab (it switches there by itself).
- **13.2 / 7.1 Board basics:** pen, eraser (touch a mark to remove it), undo (your own last mark), typed text in three sizes, 7 colours, 3 widths, zoom and move with the hand tool or two fingers, turn my view (only my screen turns), fit page, clear page (asks first; both sides).
- **13.2 Board for every subject:** line, arrow, rectangle, circle, highlighter, laser pointer (fades after a second on both screens), paper: plain / squared / lined / axes, a maths symbol bar in the text box, photo from the phone camera or gallery (a picture file on the computer) placed on the page, up to 20 pages per lesson, reactions 👍 ❤️ 👏 ❓ ✅ for two seconds.
- **14.1 Timer:** the tutor picks 1, 3, 5, 10, 15 or 20 minutes; both screens count down together, with pause, resume, +1 minute and remove. A sound and a note when time is up.
- **14.2 YouTube together:** the tutor pastes a link in the Video tab; the student's player follows play, pause and position (it jumps when more than 2 seconds apart). Inside the Android app and the web app. The Windows app has no YouTube player inside it: it shows play/pause/±10 s buttons that drive the student's player, and "Open on YouTube".
- **13.3 PDF and pictures:** File tab > "Add a PDF or picture". Both sides see it; the tutor turns the pages for both; both can write on each page (each page keeps its own writing).
- A person who joins late or reconnects gets the whole board, the open tab, page, file, timer and video.

## Before you merge
1. Supabase > SQL editor: run `my_tutor_backend/supabase/migrations/20261215000034_batch7.sql` (safe to run twice, deletes nothing). It adds the private `lesson-files` storage bucket and its rules, the `lesson_files` table, the `lesson_room` setting (on) and `lessons.room_opened_at`.
2. CI green on the PR (checks and the Windows build).

## Laptop + phone checklist (one round, a test lesson between a tutor on the laptop and a student on the phone)
1. Laptop (Windows app, tutor): Join lesson. The room opens: board in the middle, video and chat on the right.
2. Phone (student): Join lesson. The board fills the screen with a small video bubble. You hear and see each other. Tap the bubble: the call is big; "Back to the board" returns.
3. Laptop: draw with the pen, a line, an arrow, a box and a circle; highlight something. The phone shows each one as it is drawn.
4. Phone: draw a few strokes; the laptop shows them. Undo on the phone removes only the phone's last stroke.
5. Laptop: text tool > tap the board > type `x² + √9 = ?` using the symbol bar > Add. The phone shows it.
6. Laptop: laser pointer: move over the board; a red dot shows on the phone and fades.
7. Laptop: New page > Squared; then change the paper to Axes. The phone follows to page 2 with axes. Back to page 1 on the laptop; the phone follows.
8. Phone: photo button > Take a photo of a page in a notebook. It appears on the board on both screens.
9. Laptop: File tab > Add a PDF (a few pages). The phone switches to it. Turn pages on the laptop; the phone follows. Write on page 2 on both sides; go to page 3 and back: page 2's writing is still there.
10. Laptop: Timer > 1 min. Both count down; at 00:00 both hear a sound and see "Time is up".
11. Laptop: Video tab > paste a YouTube link > Show. (Windows app: use the play button there; on the web app the video plays on both.) The phone plays it; pause on the laptop pauses the phone.
12. Laptop: Screen tab > Share the screen > pick a window. The phone shows the window in its Screen tab while the camera still shows the tutor.
13. Both: send a reaction; it shows big on both screens for two seconds.
14. Phone: turn on airplane mode for 10 s and back. The call reconnects and the board is all still there.
15. Phone: «فتح المكالمة العادية» > confirm. The phone opens the normal call; the laptop reconnects to it.
16. Leave the lesson on both. Open a chat call between the two: it is the normal call, no room.
17. An older build (69 or 70) on another phone joins a lesson with the laptop: it gets the normal call and talks; after 20 s the laptop shows a note that the other side has not opened the room. No crash on either side.
18. (Optional) app_settings `lesson_room` = `false`: Join lesson opens the normal call. Set it back to `true`.

## Choices made for now (change any in review)
1. The room opens only from Join on a booked lesson. Chat calls, phone to phone, outside lessons and live help keep the normal call. A server switch (`lesson_room`) turns it off for everyone.
2. Old build on the other side: the room keeps today's call inside it, so the two still talk with the normal call and its board; a note says the other side has not opened the room. (The plan said "switch to the normal call"; this keeps the new side's board and still works.)
3. The tutor leads the tab, pages, file pages, timer and YouTube. Both can draw, add pages, add files and photos and react.
4. Camera and screen together on computers only (Windows app and web on a computer). Phones keep the normal call's share.
5. Limits: PDF 20 MB and 60 pages, pictures 10 MB, 20 board pages, 40 files per lesson.
6. Lesson files are kept 30 days after the lesson ends, then hidden. Removing them from storage is not done yet (a later cleanup job).
7. YouTube package: yes (`youtube_player_iframe` 5.2.1), inside the Android app and web; the Windows app opens YouTube instead.
8. PDF package: yes (`pdfrx`). On the web it loads the PDF reader from cdn.jsdelivr.net.
9. Reactions 👍 ❤️ 👏 ❓ ✅ for 2 seconds.
10. Symbol bar √ π ² ³ ∫ ≤ ≥ ≠ ÷ × ∞ θ, plus ± ° α β Δ ∑.
11. Weak internet: the room's button pauses YouTube for that person; board, files and timer keep working. The call's own weak-network button still turns video off, as today.
12. The room is in the app (Android, Windows, web build of the app). my_tutor_call is unchanged.

## Worth knowing
- `live_call_screen.dart` is unchanged. The room shows it inside itself and sends its own things (board, files, timer, video, screen) on a separate channel, so older builds never see them.
- Screen share in the room is a second connection; when the relay is needed it uses relay minutes like the call.
- The admin dashboard does not show `room_opened_at` yet.
