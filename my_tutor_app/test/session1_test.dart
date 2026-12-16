// Session 1 (test session on build 81): one test group per finding, in the tester's order.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show GlobalKey;

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/backend.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/shared/live_call_screen.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart';
import 'package:my_tutor_app/screens/student/lessons_screen.dart';
import 'package:my_tutor_app/services/live_channel.dart';
import 'package:my_tutor_app/services/reminder_plan.dart';

Lesson _lesson(String id, DateTime start,
        {bool online = true, LessonStatus status = LessonStatus.upcoming, int minutes = 60, bool awaiting = false}) =>
    Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: online,
      status: status,
      price: 8,
      awaitingTutor: awaiting,
    );

String _src(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 16, 9, 0);

  group('Session 1 (1): from the lesson room to the normal call', () {
    test('a new call waits until the last one has freed the camera, and never for ever', () async {
      final free = Completer<void>();
      LiveCallScreen.debugHoldMedia(free.future);
      var done = false;
      unawaited(LiveCallScreen.waitMediaFree(max: const Duration(seconds: 5)).then((_) => done = true));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(done, isFalse, reason: 'the camera is still held');
      free.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(done, isTrue);
      // a call that never lets go: the next one goes on after the wait
      LiveCallScreen.debugHoldMedia(Completer<void>().future);
      final t = Stopwatch()..start();
      await LiveCallScreen.waitMediaFree(max: const Duration(milliseconds: 100));
      expect(t.elapsedMilliseconds, lessThan(2000));
      LiveCallScreen.debugHoldMedia(Future<void>.value());
      await LiveCallScreen.endIn(GlobalKey()); // nothing open: returns at once
    });

    test('the room ends its call first, the camera has a time limit, and swiping Dars away ends the call', () {
      final room = _src('lib/room/lesson_room_screen.dart');
      expect(room, contains('await LiveCallScreen.endIn(_callKey);\n    if (mounted) Navigator.of(context).pop(RoomExit.normalCall);'));
      final call = _src('lib/screens/shared/live_call_screen.dart');
      expect(call, contains('await LiveCallScreen.waitMediaFree();'));
      expect('.timeout(cameraWait)'.allMatches(call).length, 3);
      expect(cameraWait, const Duration(seconds: 12));
      expect(_src('lib/state/app_state.dart'), contains('await LiveCallScreen.waitMediaFree(); // Session 1 (1)'));
      expect(_src('android_src/CallService.kt'), contains('override fun onTaskRemoved(rootIntent: Intent?)'));
      expect(_src('tool/prepare_android.sh'), contains('android:name=".CallService" android:exported="false" android:stopWithTask="true"'));
    });
  });

  group('Session 1 (2): a tutor who approves first', () {
    test('the server row says the booking waits; a cancelled or older row does not', () {
      final t = MockData.tutors.first;
      Lesson row(Map<String, dynamic> extra) => Backend.lessonFromRow({
            'id': 'x',
            'status': 'confirmed',
            'starts_at': '2026-12-20T15:00:00Z',
            'duration_min': 60,
            'price': 8,
            ...extra,
          }, tutor: t, studentName: const L('سارة', 'Sara'));
      final w = row({'awaiting_tutor': true, 'approval_deadline': '2026-12-17T15:00:00Z'});
      expect(w.awaitingTutor, isTrue);
      expect(w.approvalDeadline, DateTime.parse('2026-12-17T15:00:00Z').toLocal());
      expect(row({}).awaitingTutor, isFalse); // an older server sends nothing
      expect(row({'status': 'cancelled', 'awaiting_tutor': true}).awaitingTutor, isFalse);
    });

    test('no alarms, no start ring, no get-ready card and not «your next lesson» while it waits', () {
      final w = _lesson('w', now.add(const Duration(hours: 3)), awaiting: true);
      expect(planAlarms([w], const ReminderSettings(), now, ar: false), isEmpty);
      expect(getReadyLesson([w], now.add(const Duration(hours: 3))), isNull);
      expect(nextUpcomingLesson([w], now), isNull);
    });

    test('the booking screen does not promise "confirmed right away" for such a tutor', () {
      expect(bookingPaidText(false, instant: true), contains('confirmed right away'));
      expect(bookingPaidText(false, instant: false), isNot(contains('right away')));
      expect(bookingPaidText(true, instant: false), contains('يقبله المعلّم'));
      expect(bookingTopUpText(false, instant: false), contains('when the tutor accepts'));
      expect(awaitingLabel(false, tutorView: true), 'Booking request: waiting for you');
      expect(awaitingLabel(true, tutorView: false), 'بانتظار موافقة المعلّم');
    });

    test('the tutor gets Accept and Decline; the student cannot join or move it yet', () {
      final s = _src('lib/screens/student/lessons_screen.dart');
      expect(s, contains('case LessonStatus.upcoming when l.awaitingTutor:'));
      expect(s, contains('app.answerBookingRequest(l, accept: true)'));
      expect(s, contains('app.answerBookingRequest(lesson, accept: false, reason: reason.text)'));
      final a = _src('lib/state/app_state.dart');
      expect(a, contains("_b.rpc('answer_booking_request', {'p_lesson': l.id, 'p_accept': accept, 'p_reason': reason.trim()})"));
      expect(_src('lib/screens/tutor/tutor_lessons_screen.dart'), contains('if (!l.awaitingTutor) ...['));
    });
  });

  group('Session 1 (3): the private channel has its own name', () {
    test('private and public never share a name (the server closed the first of two same-named joins)', () {
      expect(channelName('dars-room-lesson-1', 'private'), 'priv:dars-room-lesson-1');
      expect(channelName('dars-room-lesson-1', 'public'), 'dars-room-lesson-1'); // older builds keep working
      expect(channelName('dars-call-abc', 'private'), isNot(channelName('dars-call-abc', 'public')));
      expect(_src('lib/services/live_channel.dart'), contains('_db.channel(channelName(topic, which)'));
      // the server reads the same rules from "priv:<topic>"
      expect(_src('../my_tutor_backend/supabase/migrations/20261216000043_session1.sql'),
          contains("if t like 'priv:%' then t := substring(t from 6); end if;"));
    });
  });

  group('Session 1 (6): the lesson start rings', () {
    test('a start ring at the start time, with the ring sound, for an online lesson', () {
      final l = _lesson('a', now.add(const Duration(hours: 2)));
      final plan = planAlarms([l], const ReminderSettings(ringSound: 'ringtone'), now, ar: false);
      final start = plan.singleWhere((p) => p.kind == 'start');
      expect(start.at, l.start);
      expect(start.toMap()['sound'], 'ringtone');
      expect(start.title, 'Your lesson starts now');
      expect(plan.where((p) => p.kind != 'start').every((p) => !p.toMap().containsKey('sound')), isTrue);
      // start ring off, or an in-person lesson: none
      expect(planAlarms([l], const ReminderSettings(startRing: false), now, ar: false).where((p) => p.kind == 'start'), isEmpty);
      expect(planAlarms([_lesson('b', l.start, online: false)], const ReminderSettings(), now, ar: false).where((p) => p.kind == 'start'),
          isEmpty);
      // the reminders off but the start ring on: only the start ring
      expect(planAlarms([l], const ReminderSettings(alarmOn: false), now, ar: false).map((p) => p.kind).toList(), ['start']);
    });

    test('the open app shows a Join box and does not ring twice on a phone that rings by itself', () {
      final a = _src('lib/state/app_state.dart');
      expect(a, contains("if (data['type'] == 'lesson_start') offerLessonStart(lessonId);"));
      expect(a, contains("LocalAlarms.plannedHere(lessonId, 'start')"));
      expect(a, contains('LocalAlarms.onStart = offerLessonStart;'));
      final k = _src('android_src/LessonAlarm.kt');
      expect(k, contains('"sound" to (a["sound"]?.toString()?.takeIf { it.isNotEmpty() } ?: sound)'));
      final m = _src('android_src/DarsMessagingService.kt');
      expect(m, contains('d["event"] == "lesson_start" && LessonAlarm.planned(this, d["lesson_id"] ?: "", "start")'));
    });
  });

  group('Session 1 (11): «درسك القادم»', () {
    test('a lesson that already ended is skipped; the next one shows', () {
      final done = _lesson('done', now.subtract(const Duration(hours: 2))); // still "confirmed", ended an hour ago
      final next = _lesson('next', now.add(const Duration(days: 1)));
      final now2 = _lesson('now', now.subtract(const Duration(minutes: 20))); // under way
      expect(nextUpcomingLesson([done, next], now)?.id, 'next');
      expect(nextUpcomingLesson([done, next, now2], now)?.id, 'now');
      expect(nextUpcomingLesson([done], now), isNull);
      expect(nextUpcomingLesson([_lesson('c', now.add(const Duration(hours: 1)), status: LessonStatus.cancelled), next], now)?.id, 'next');
    });
  });
}
