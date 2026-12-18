// Tester findings 18 Dec (build 84/85): the Android lesson alarm rang while the person was already in the
// lesson (item 3), and the public Realtime fallback is off unless the server says otherwise (item 2).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/services/reminder_plan.dart';

String _src(String path) => File(path).readAsStringSync();

Lesson _lesson(String id, DateTime start, {int minutes = 60}) => Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: true,
      status: LessonStatus.upcoming,
      price: 10,
    );

void main() {
  group('item 3: no lesson alarm inside the lesson', () {
    final now = DateTime(2026, 12, 18, 10, 0);
    final a = _lesson('A', now.add(const Duration(minutes: 5)));
    final b = _lesson('B', now.add(const Duration(hours: 3)));

    test('the joined lesson gets no alarms; other lessons keep theirs', () {
      final all = planAlarms([a, b], const ReminderSettings(minutes: [60, 2]), now, ar: false);
      expect(all.where((p) => p.lessonId == 'A').map((p) => p.kind), contains('start'));
      final inA = planAlarms([a, b], const ReminderSettings(minutes: [60, 2]), now, ar: false, inLessonId: 'A');
      expect(inA.where((p) => p.lessonId == 'A'), isEmpty);
      expect(inA.where((p) => p.lessonId == 'B').length, all.where((p) => p.lessonId == 'B').length);
    });

    test('a lesson room is known from its name; chat calls and meeting rooms are not lessons', () {
      expect(lessonIdOfRoom('lesson-A'), 'A');
      expect(lessonIdOfRoom('room-1234'), '');
      expect(lessonIdOfRoom(''), '');
    });

    test('quiet until the lesson ends plus 15 minutes', () {
      expect(inLessonUntil(a, now), a.start.add(const Duration(minutes: 75)));
      expect(inLessonUntil(null, now), now.add(const Duration(hours: 3)));
      final over = _lesson('C', now.subtract(const Duration(hours: 2)));
      expect(inLessonUntil(over, now), now.add(const Duration(minutes: 15)));
    });

    test('joining a lesson tells the phone; leaving ends it', () {
      final app = _src('lib/state/app_state.dart');
      final join = app.substring(app.indexOf('Future<void> joinCall('), app.indexOf('/// Batch 7: lesson rooms open the new room'));
      expect(join, contains('LocalAlarms.enteredLesson(joinedLesson'));
      expect(join, contains('LocalAlarms.leftLesson()'));
      final la = _src('lib/services/local_alarms.dart');
      expect(la, contains("invokeMethod('inLesson'"));
      expect(la, contains("invokeMethod('leftLesson')"));
      expect(la, contains('inLessonId: _inLessonId'));
    });

    test('Android: the alarm, the reminder push and the start push skip a lesson open on the phone', () {
      final main = _src('android_src/MainActivity.kt');
      expect(main, contains('"inLesson" -> {'));
      expect(main, contains('LessonAlarm.enterLesson('));
      expect(main, contains('"leftLesson" -> {'));
      final alarm = _src('android_src/LessonAlarm.kt');
      expect(alarm, contains('fun enterLesson(c: Context, lessonId: String, untilMs: Long)'));
      // the receiver checks before it rings
      final rx = alarm.substring(alarm.indexOf('class LessonAlarmReceiver'));
      expect(rx.indexOf('LessonAlarm.inLesson('), lessThan(rx.indexOf('LessonAlarm.alert(')));
      final push = _src('android_src/DarsMessagingService.kt');
      expect(push, contains('!LessonAlarm.inLesson(this, d["lesson_id"] ?: "")'));
      expect(push, contains('d["event"] == "lesson_start" && LessonAlarm.inLesson('));
    });
  });

  test('item 2: the public Realtime fallback is off unless the server turns it on', () {
    final b = _src('lib/data/backend.dart');
    expect(b, contains('bool realtimePublic = false;'));
  });
}
