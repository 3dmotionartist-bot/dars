// Session 2 leftovers: what PR #60 did not cover from the tester's second round on build 82.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/room/lesson_room_screen.dart';
import 'package:my_tutor_app/room/room_link.dart';
import 'package:my_tutor_app/services/ai_draft.dart';
import 'package:my_tutor_app/services/lesson_status.dart';
import 'package:my_tutor_app/services/push_open.dart';
import 'package:my_tutor_app/services/tutor_counts.dart';
import 'package:my_tutor_app/state/poll_policy.dart';
import 'package:my_tutor_app/workspace/workspace_screen.dart' show workspaceRefreshEvery;

Lesson _lesson(String id, DateTime start,
        {LessonStatus status = LessonStatus.upcoming, int minutes = 60, bool awaiting = false, String studentId = 's1'}) =>
    Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: true,
      status: status,
      price: 8,
      studentId: studentId,
      awaitingTutor: awaiting,
    );

String _src(String path) => File(path).readAsStringSync();

/// A pretend realtime channel for the lesson room (as in batch10_test.dart).
class _Hub {
  final List<_End> ends = [];
  _End join() {
    final t = _End(this);
    ends.add(t);
    return t;
  }
}

class _End implements RoomTransport {
  _End(this.hub);
  final _Hub hub;
  void Function(Map<String, dynamic>)? _on;
  bool closed = false;

  @override
  void open(void Function(Map<String, dynamic>) onMessage, void Function(bool) onStatus) {
    _on = onMessage;
    scheduleMicrotask(() => onStatus(true));
  }

  @override
  Future<bool> send(Map<String, dynamic> payload) async {
    if (closed) return false;
    final copy = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
    for (final t in hub.ends) {
      if (t != this && !t.closed) t._on?.call(copy);
    }
    return true;
  }

  @override
  Future<void> close() async => closed = true;
}

void main() {
  final now = DateTime(2026, 12, 17, 12, 0);

  group('Session 2 leftovers (9): an ended lesson is not "Confirmed" with Join', () {
    test('a confirmed lesson is ended 10 minutes after its end, and leaves the lessons ahead', () {
      final l = _lesson('a', DateTime(2026, 12, 17, 10, 0)); // 10:00 to 11:00
      expect(lessonEnded(l, DateTime(2026, 12, 17, 11, 5)), isFalse); // the call stays open a little
      expect(lessonAhead(l, DateTime(2026, 12, 17, 11, 5)), isTrue);
      expect(lessonEnded(l, DateTime(2026, 12, 17, 11, 11)), isTrue);
      expect(lessonAhead(l, DateTime(2026, 12, 17, 11, 11)), isFalse);
    });

    test('a lesson on now, one later, a request, a delivered and a cancelled one are not "ended"', () {
      expect(lessonEnded(_lesson('now', DateTime(2026, 12, 17, 11, 30)), now), isFalse);
      expect(lessonEnded(_lesson('later', DateTime(2026, 12, 18, 9, 0)), now), isFalse);
      expect(lessonEnded(_lesson('req', DateTime(2026, 12, 16, 9, 0), awaiting: true), now), isFalse);
      expect(lessonAhead(_lesson('req', DateTime(2026, 12, 16, 9, 0), awaiting: true), now), isTrue);
      expect(lessonEnded(_lesson('d', DateTime(2026, 12, 16, 9, 0), status: LessonStatus.delivered), now), isFalse);
      expect(lessonEnded(_lesson('c', DateTime(2026, 12, 16, 9, 0), status: LessonStatus.cancelled), now), isFalse);
      expect(lessonAhead(_lesson('d', DateTime(2026, 12, 16, 9, 0), status: LessonStatus.delivered), now), isFalse);
    });

    test('the label says it ended', () {
      expect(endedLabel(true), 'انتهى');
      expect(endedLabel(false), 'Ended');
    });

    test('the student and tutor lists and the dashboard use it', () {
      final student = _src('lib/screens/student/lessons_screen.dart');
      expect(student, contains('lessonAhead(l, now)'));
      expect(student, contains('lessonEnded(l, now)'));
      expect(student, contains('case LessonStatus.upcoming when lessonEnded(l, DateTime.now()):'));
      final tutor = _src('lib/screens/tutor/tutor_lessons_screen.dart');
      expect(tutor, contains('lessonAhead(l, now)'));
      expect(tutor, contains('_afterButtons(context, app, l)'), reason: 'an ended lesson keeps Mark delivered / No-show');
      expect(_src('lib/screens/tutor/tutor_dashboard_screen.dart'), contains('lessonAhead(l, DateTime.now())'));
    });
  });

  group('Session 2 leftovers (10): students and homework', () {
    test('homework only for a student with a lesson that was not cancelled (the server refused the rest)', () {
      final list = studentSummaries([
        _lesson('x1', DateTime(2026, 12, 10, 9), status: LessonStatus.cancelled, studentId: 'only-cancelled'),
        _lesson('y1', DateTime(2026, 12, 10, 9), status: LessonStatus.cancelled, studentId: 'both'),
        _lesson('y2', DateTime(2026, 12, 18, 9), studentId: 'both'),
        _lesson('z1', DateTime(2026, 12, 18, 9), awaiting: true, studentId: 'request'),
      ], now, (l) => l.studentId);
      StudentSummary s(String id) => list.firstWhere((x) => x.id == id);
      expect(canTeachStudent(s('only-cancelled')), isFalse);
      expect(canTeachStudent(s('both')), isTrue);
      expect(canTeachStudent(s('request')), isTrue); // the server counts any lesson that was not cancelled
      expect(_src('lib/screens/tutor/my_students_screen.dart'), contains('canTeachStudent(s)'));
    });

    test('the dashboard tile says "Students taught" (My students lists everyone who booked) and opens My students', () {
      expect(_src('lib/l10n.dart'), contains("'stat_students_taught': ['طلاب درّستهم', 'Students taught']"));
      final dash = _src('lib/screens/tutor/tutor_dashboard_screen.dart');
      expect(dash, contains("context.tr('stat_students_taught')"));
      expect(dash, isNot(contains("context.tr('stat_students')")));
    });
  });

  group('Session 2 leftovers (11): lists refresh by themselves', () {
    test('the safety-net reload also loads lessons, about every 90 seconds', () {
      expect(lessonsReloadDue(realtimeConnected: true, fullReload: false), isTrue);
      expect(lessonsReloadDue(realtimeConnected: false, fullReload: false), isFalse); // not every 20 s
      expect(lessonsReloadDue(realtimeConnected: false, fullReload: true), isTrue);
    });

    test('a notice about a lesson reloads the lessons; money and bookings reload everything as before', () {
      expect(noticeReload('New booking', null), NoticeReload.everything);
      expect(noticeReload('Payout sent', {}), NoticeReload.everything);
      expect(noticeReload('Lesson summary', {'lesson_id': 'l1'}), NoticeReload.lessons);
      expect(noticeReload('A task before your lesson', {'type': 'homework', 'homework_id': 'h1'}), NoticeReload.lessons);
      expect(noticeReload('Tutor accepted', {'lesson_id': 'l1'}), NoticeReload.lessons);
      expect(noticeReload('New homework', {'type': 'homework', 'homework_id': 'h1'}), NoticeReload.nothing);
    });

    test('an open workspace reloads every minute and on each new notice', () {
      expect(workspaceRefreshEvery, const Duration(seconds: 60));
      final ws = _src('lib/workspace/workspace_screen.dart');
      expect(ws, contains('Timer.periodic(workspaceRefreshEvery'));
      expect(ws, contains('_refresh?.cancel()'));
      expect(ws, contains('a.noticeTick'));
      expect(_src('lib/state/app_state.dart'), contains('noticeTick++'));
    });
  });

  group('Session 2 leftovers (13): a homework notice opens the homework', () {
    test('homework notices open the homework; library and lesson notices as before', () {
      expect(noticeOpens({'type': 'homework', 'homework_id': 'h1'}, tutor: false), NoticeOpen.homework);
      expect(noticeOpens({'type': 'homework', 'homework_id': 'h1'}, tutor: true), NoticeOpen.homework);
      expect(noticeOpens({'type': 'homework', 'homework_id': ''}, tutor: true), NoticeOpen.other);
      expect(noticeOpens({'type': 'library', 'item_id': 'x'}, tutor: true), NoticeOpen.teachingTools);
      expect(noticeOpens({'lesson_id': 'l1'}, tutor: false), NoticeOpen.lesson);
      final app = _src('lib/state/app_state.dart');
      expect(app, contains('openHomeworkId: hw.id'));
      expect(app, contains('homeworkById('));
    });
  });

  group('Session 2 leftovers (14): the AI switch says what really goes out', () {
    test('no "audio only": the lesson content goes to Google without names, numbers or e-mails', () {
      for (final ar in [true, false]) {
        final t = aiReportSwitchText(ar: ar);
        expect(t, contains('Google'));
        expect(t, isNot(contains('audio only')));
        expect(t, isNot(contains('صوت الدرس فقط')));
      }
      expect(aiReportSwitchText(ar: false), contains('No lesson audio is recorded'));
      expect(aiReportSwitchText(ar: false), contains('without names, numbers, e-mails or links'));
      final account = _src('lib/screens/shared/account_screen.dart');
      expect(account, contains('aiReportSwitchText(ar: ar)'));
      expect(account, isNot(contains('Uses the lesson audio only')));
    });
  });

  group('Session 2 leftovers (J.16): the small call keeps its buttons', () {
    testWidgets('a call button in the bubble does its job; a tap elsewhere opens the call big; a drag moves it', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      var muted = 0;
      final hub = _Hub();
      await tester.pumpWidget(MaterialApp(
        home: LessonRoomScreen(
          room: 'lesson-test',
          video: true,
          iAmTutor: false,
          transport: hub.join(),
          callBuilder: (k) => Container(
            key: k,
            color: Colors.black,
            alignment: Alignment.center,
            child: SizedBox(
              width: 300,
              height: 400,
              child: ElevatedButton(key: const Key('fake-mic'), onPressed: () => muted++, child: const Text('mic')),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final bubble = find.byKey(const Key('room-video-bubble'));
      expect(bubble, findsOneWidget);

      // the call's own button (mic) works in the small call, and the call stays small
      await tester.tap(find.byKey(const Key('fake-mic')));
      await tester.pumpAndSettle();
      expect(muted, 1);
      expect(find.byKey(const Key('room-back-to-board')), findsNothing);

      // a drag moves the bubble (no button pressed)
      final before = tester.getTopLeft(bubble);
      final g = await tester.startGesture(tester.getTopLeft(bubble) + const Offset(3, 3));
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(-10, 20));
        await tester.pump();
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(bubble), isNot(before));
      expect(muted, 1);

      // a tap on the bubble outside the buttons opens the call big
      await tester.tapAt(tester.getTopLeft(bubble) + const Offset(3, 3));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-back-to-board')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
