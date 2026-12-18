// Session 2 (test session on build 82): one test group per finding, in the tester's order.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/room/room_state.dart';
import 'package:my_tutor_app/services/after_lesson.dart';
import 'package:my_tutor_app/services/bidi_text.dart';
import 'package:my_tutor_app/services/duty_hours.dart' as duty;
import 'package:my_tutor_app/services/push_open.dart';
import 'package:my_tutor_app/services/reminder_plan.dart';
import 'package:my_tutor_app/services/safe_picker.dart';
import 'package:my_tutor_app/services/tutor_counts.dart';
import 'package:my_tutor_app/teach/material_reader.dart';
import 'package:my_tutor_app/widgets/rate_lesson_sheet.dart';
import 'package:my_tutor_app/workspace/workspace_logic.dart';

Lesson _lesson(String id, DateTime start,
        {LessonStatus status = LessonStatus.upcoming, int minutes = 60, bool awaiting = false, String student = 's1'}) =>
    Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: true,
      status: status,
      price: 10,
      awaitingTutor: awaiting,
      studentId: student,
    );

String _src(String path) => File(path).readAsStringSync();

void main() {
  final now = DateTime(2026, 12, 17, 10, 0);

  group('Session 2 (J.8): Take photo in the lesson opens the camera', () {
    test('the call lends its camera to the photo and takes it back after', () {
      final room = _src('lib/room/lesson_room_screen.dart');
      expect(room, contains('LiveCallScreen.lendCamera(_callKey)'));
      expect(room, contains('await giveBack?.call()'), reason: 'the call gets its camera back even when the photo fails');
      expect(_src('lib/screens/shared/live_call_screen.dart'), contains('replaceTrack(null)'));
    });
    test('a camera that does not open says so, in both languages', () {
      expect(photoPickProblem('camera_access_denied', camera: true, ar: false), contains('camera'));
      expect(photoPickProblem('', camera: true, ar: false), contains('Could not open the camera'));
      expect(photoPickProblem('', camera: true, ar: true), contains('الكاميرا'));
      expect(photoPickProblem('', camera: false, ar: false), 'Could not open the photos');
    });
  });

  group('Session 2 (J.16): the video bubble follows the finger', () {
    test('several moves before the room is drawn again all count', () {
      const screen = Size(1000, 800);
      const shown = Offset(500, 300);
      var at = dragBubble(null, shown, const Offset(20, 10), screen);
      at = dragBubble(at, shown, const Offset(20, 10), screen);
      at = dragBubble(at, shown, const Offset(20, 10), screen);
      expect(at, const Offset(560, 330), reason: 'before the fix each move started again from the drawn spot');
    });
    test('it stays inside the screen', () {
      final at = dragBubble(null, const Offset(10, 10), const Offset(-500, -500), const Size(1000, 800), top: 40);
      expect(at.dx, 8);
      expect(at.dy, 48);
    });
    test('the drag starts at the first touch and does not redraw the whole room', () {
      final room = _src('lib/room/lesson_room_screen.dart');
      expect(room, contains('DragStartBehavior.down'));
      expect(room, contains('ValueNotifier<Offset?>'));
    });
  });

  group('Session 2 (I.6): the "lesson starts now" notice has a Join button', () {
    final l = _lesson('l1', now.add(const Duration(hours: 1)));
    test('the start ring carries a Join label', () {
      final a = planAlarms([l], const ReminderSettings(), now, ar: false).firstWhere((a) => a.kind == 'start');
      expect(a.join, 'Join');
      expect(a.toMap()['join'], 'Join');
      expect(a.body, contains('Tap Join'));
      expect(planAlarms([l], const ReminderSettings(), now, ar: true).firstWhere((a) => a.kind == 'start').join, 'انضم');
    });
    test('reminders before the lesson have no button', () {
      final r = planAlarms([l], const ReminderSettings(), now, ar: false).where((a) => a.kind != 'start');
      expect(r, isNotEmpty);
      expect(r.every((a) => !a.toMap().containsKey('join')), isTrue);
    });
    test('a tap on Join opens the lesson room', () {
      expect(pushOpenTarget({'open': 'join_lesson', 'lesson_id': 'l1'}, (_) => null), PushOpenTarget.joinLesson);
      expect(pushOpenTarget({'open': 'join_lesson'}, (_) => null), PushOpenTarget.notifications);
    });
    test('the phone code adds the button (also for the server push)', () {
      expect(_src('android_src/LessonAlarm.kt'), contains('"dars_open" to "join_lesson"'));
      expect(_src('android_src/DarsMessagingService.kt'), contains('"Join"'));
      expect(_src('android_src/MainActivity.kt'), contains('"lesson_id"'));
    });
  });

  group('Session 2 (N.10): the meeting link in a browser', () {
    test('an old browser gets a message, and a failed join says so', () {
      final page = _src('../my_tutor_call/index.html');
      expect(page, contains('__darsCallReady'));
      expect(page, contains('cannotCall()'));
    });
  });

  group('Session 2 (P.4): a material PDF opens inside Dars', () {
    test('PDFs are known by their name or their path', () {
      expect(isPdfFile('a/b/file.PDF', ''), isTrue);
      expect(isPdfFile('a/b/x', 'Exam 2024.pdf'), isTrue);
      expect(isPdfFile('a/b/x.pdf?token=1', ''), isTrue);
      expect(isPdfFile('a/b/photo.jpg', 'photo.jpg'), isFalse);
    });
    test('the library, the workspace and the lesson files use the reader', () {
      expect(_src('lib/teach/teach_screens.dart'), contains('openFileLink('));
      expect(_src('lib/workspace/workspace_screen.dart'), contains('openFileLink('));
    });
  });

  group('Session 2 (K.2): the 4th badge message shows in the sheet', () {
    testWidgets('picking a 4th badge shows the limit inside the sheet, with the lesson date', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RateLessonSheet(
            lesson: _lesson('x', now.subtract(const Duration(hours: 2))),
            onRate: (s) async => true,
            onDetails: (s, b, c) async => true,
          ),
        ),
      ));
      expect(find.byKey(const Key('rate-when')), findsOneWidget);
      await tester.tap(find.byKey(const Key('rate-star-5')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('badge-limit')), findsNothing);
      for (final c in ['clear', 'patient', 'fun', 'on_time']) {
        await tester.tap(find.byKey(Key('badge-$c')));
        await tester.pump();
      }
      expect(find.byKey(const Key('badge-limit')), findsOneWidget);
      expect(find.text('Pick at most 3 badges. Untick one to choose another.'), findsOneWidget);
    });
  });

  group('Session 2 (7): numbers and symbols keep their order', () {
    test('a question with no letters reads left to right', () {
      expect(readsRtl('3 × 4 = ?'), isFalse);
      expect(bidiSafe('3 × 4 = ?'), '\u20663 × 4 = ?\u2069');
    });
    test('inside Arabic, each bit of maths reads left to right', () {
      final s = bidiSafe('كم يساوي 3 × 4 = ؟');
      expect(s.startsWith('\u2067'), isTrue);
      expect(s, contains('\u20663 × 4 =\u2069'));
      expect(bidiSafe('10 أكبر من 9'), contains('\u206610\u2069'));
      expect(bidiPlain(bidiSafe('10 أكبر من 9')), '10 أكبر من 9');
    });
    test('English stays as it is, and the marks are added once', () {
      expect(bidiPlain(bidiSafe('10 is greater than 9')), '10 is greater than 9');
      expect(bidiSafe(bidiSafe('3 + 4')), bidiSafe('3 + 4'));
      expect(bidiSafe(''), '');
    });
  });

  group('Session 2 (O.3): do not disturb keeps "available now" as it was', () {
    test('the app sends the switch as it is, with the quiet time', () {
      expect(duty.dndArgs(available: false, minutes: 60), {'p_available': false, 'p_dnd_hours': 1});
      expect(duty.dndArgs(available: true, minutes: 30), {'p_available': true, 'p_dnd_minutes': 30});
      expect(duty.dndArgs(available: true, minutes: 0), {'p_available': true, 'p_dnd_hours': 0});
    });
    test('30 minutes is offered', () {
      expect(duty.dndChoices.first, 30);
      expect(duty.dndLabel(30, ar: false), '30m');
      expect(duty.dndLabel(120, ar: false), '2h');
    });
    test('do not disturb no longer turns the switch on', () {
      final app = _src('lib/state/app_state.dart');
      expect(app, isNot(contains('if (!tutorAvailable) await setAvailable(true)')));
      expect(app, contains('duty.dndArgs(available: tutorAvailable, minutes: minutes)'));
    });
  });

  group('Session 2 (9): a booking the tutor has not accepted is not counted yet', () {
    final ok = _lesson('a', now.add(const Duration(days: 1)));
    final req = _lesson('b', now.add(const Duration(days: 2)), awaiting: true);
    test('"This month" leaves the request out', () {
      expect(pendingEarnings([ok, req]), pendingEarnings([ok]));
    });
    test('"My students" shows it as a request, not as booked', () {
      final only = studentSummaries([req], now, (l) => l.studentId).single;
      expect(only.next, isNull);
      expect(only.upcoming, 0);
      expect(only.requests, 1);
      final both = studentSummaries([ok, req], now, (l) => l.studentId).single;
      expect(both.next!.id, 'a');
      expect(both.upcoming, 1);
    });
  });

  group('Session 2 (K.1): the rating prompt after leaving the lesson', () {
    final l = _lesson('r', now.subtract(const Duration(minutes: 20)));
    // Build 83: changed — the rating never opens before the lesson's end time, even after leaving its room.
    test('a lesson still running is not asked about, even once the student left its room', () {
      expect(lessonToRate([l], now), isNull);
      expect(lessonToRate([l], now, left: {'r'}), isNull);
      expect(lessonToRate([l], now.add(const Duration(minutes: 40)), left: {'r'})!.id, 'r');
    });
    test('not when the student left in the first 5 minutes', () {
      final early = _lesson('e', now.subtract(const Duration(minutes: 3)));
      expect(lessonToRate([early], now, left: {'e'}), isNull);
    });
    test('the prompt looks again every minute', () {
      expect(_src('lib/widgets/after_lesson_prompt.dart'), contains('Timer.periodic'));
    });
  });

  group('Session 2 (K.10, K.12): cards to review', () {
    test('a card due a minute from now counts (clocks a little apart)', () {
      final c = ReviewCard(id: '1', studentId: 's', createdBy: 't', front: 'a', back: 'b', due: now.add(const Duration(minutes: 1)));
      expect(c.dueAt(now), isTrue);
      final later = ReviewCard(id: '2', studentId: 's', createdBy: 't', front: 'a', back: 'b', due: now.add(const Duration(minutes: 10)));
      expect(later.dueAt(now), isFalse);
    });
    test('the tutor reads "for the student to review"', () {
      expect(cardsHeader(5, 2, ar: false, student: false), '5 cards · 2 for the student to review now');
      expect(cardsHeader(5, 2, ar: false, student: true), '5 cards · 2 to review now');
    });
    test('the Cards tab count is a small badge, so the label is not cut', () {
      expect(_src('lib/workspace/workspace_screen.dart'), contains("Key('ws-cards-due')"));
    });
  });

  group('Session 2 (O.1): the duty card says what is true', () {
    String clock(DateTime t) => '${t.hour}:00';
    test('on duty with the switch off, live requests still reach the tutor', () {
      final s = duty.availabilityLine(
          switchedOn: false, onDuty: true, dutyEnds: DateTime(2026, 12, 17, 14), now: now, ar: false, clock: clock);
      expect(s, 'On duty until 14:00: you receive live requests');
    });
    test('do not disturb wins, and off-duty with the switch off says no requests', () {
      expect(
          duty.availabilityLine(
              switchedOn: true, onDuty: true, dndUntil: DateTime(2026, 12, 17, 11), now: now, ar: false, clock: clock),
          startsWith('Do not disturb until 11:00'));
      expect(duty.availabilityLine(switchedOn: false, onDuty: false, now: now, ar: false, clock: clock),
          'You will not receive live requests');
    });
  });

  group('Session 2 (P.3, Q.4): notices open what they are about', () {
    test('a library answer opens the teaching tools for a tutor', () {
      expect(noticeOpens({'type': 'library', 'item_id': 'x'}, tutor: true), NoticeOpen.teachingTools);
      expect(noticeOpens({'type': 'library', 'item_id': 'x'}, tutor: false), NoticeOpen.other);
    });
    test('a notice about one lesson opens that lesson', () {
      expect(noticeOpens({'lesson_id': 'l1'}, tutor: false), NoticeOpen.lesson);
      expect(noticeOpens({'lesson_id': ''}, tutor: false), NoticeOpen.other);
      expect(_src('lib/state/app_state.dart'), contains('OneLessonScreen(lessonId: one.id'));
    });
    test('the refusal reason is in the English notice too', () {
      final sql = _src('../my_tutor_backend/supabase/migrations/20261217000044_session2.sql');
      expect(sql, contains("' — Reason: '"));
    });
  });

  group('Session 2 (P.5): a solved report no longer counts on the item', () {
    test('the admin page reloads the library lists after a report is solved', () {
      expect(_src('../my_tutor_admin/app.js'), contains('["reports"].concat(LIB_LISTS)'));
    });
  });
}
