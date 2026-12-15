import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/room/lesson_room_screen.dart';
import 'package:my_tutor_app/room/participation.dart';
import 'package:my_tutor_app/room/room_link.dart';
import 'package:my_tutor_app/screens/tutor/lesson_report_screen.dart';
import 'package:my_tutor_app/services/duty_hours.dart';

/// A pretend realtime channel (as in batch9_test.dart).
class FakeHub {
  final List<FakeTransport> ends = [];
  FakeTransport join() {
    final t = FakeTransport(this);
    ends.add(t);
    return t;
  }
}

class FakeTransport implements RoomTransport {
  FakeTransport(this.hub);
  final FakeHub hub;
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

Lesson _lesson({String summary = ''}) => Lesson(
      id: 'L10',
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: DateTime(2026, 12, 15, 10),
      minutes: 60,
      online: true,
      status: LessonStatus.delivered,
      price: 8,
      summary: summary,
    );

void main() {
  group('Batch 10 (14.6): participation meter', () {
    test('only sound above the level counts as talking, and long gaps are capped', () {
      final m = ParticipationMeter();
      m.tick(tutor: 0.3, student: 0.001, ms: 1000);
      m.tick(tutor: 0.0, student: 0.2, ms: 1000);
      m.tick(tutor: null, student: null, ms: 60000); // the app was asleep: only 3 s count
      expect(m.tutorTalkMs, 1000);
      expect(m.studentTalkMs, 1000);
      expect(m.roomMs, 1000 + 1000 + maxTickMs);
      expect(m.studentTalkPercent, 50);
    });

    test('no talking yet means no percent and an unknown level', () {
      final m = ParticipationMeter();
      expect(m.isEmpty, isTrue);
      expect(m.studentTalkPercent, isNull);
      expect(ParticipationMeter.levelOf(null), ParticipationLevel.unknown);
      expect(ParticipationMeter.levelOf(19), ParticipationLevel.low);
      expect(ParticipationMeter.levelOf(20), ParticipationLevel.good);
    });

    test('board: only new items count; notes: only added letters count', () {
      final m = ParticipationMeter();
      m.boardOps([
        {'o': 'add'},
        {'o': 'move'},
        {'o': 'add'},
      ], student: true);
      m.boardOps([
        {'o': 'add'},
        {'o': 'del'},
      ], student: false);
      m.notesChange('abc', 'abcdef', student: true);
      m.notesChange('abcdef', 'ab', student: true); // deleting counts nothing
      m.notesChange('', 'hi', student: false);
      expect(m.studentBoard, 2);
      expect(m.tutorBoard, 1);
      expect(m.studentChars, 3);
      expect(m.tutorChars, 2);
    });

    test('totals go to the server in seconds and come back the same', () {
      final m = ParticipationMeter()
        ..tick(tutor: 0.5, student: 0.5, ms: 2500)
        ..boardOps([
          {'o': 'add'}
        ], student: true);
      final j = m.toJson();
      expect(j['tutor_talk_sec'], 2);
      expect(j['student_board'], 1);
      final back = ParticipationMeter.fromTotals(j);
      expect(back.tutorTalkMs, 2000);
      expect(back.studentBoard, 1);
      expect(ParticipationMeter.fromTotals(null).isEmpty, isTrue);
    });

    test('the report line, in both languages', () {
      final m = ParticipationMeter.fromTotals({'tutor_talk_sec': 65, 'student_talk_sec': 35, 'room_sec': 100, 'student_board': 7, 'student_chars': 90});
      expect(m.line(ar: true), 'مشاركة الطالب: تحدّث 35% من وقت الحديث، أضاف 7 على اللوح، كتب 90 حرفاً في الملاحظات.');
      expect(m.line(ar: false), 'Student participation: talked 35% of the talking time, added 7 to the board, wrote 90 letters in the notes.');
      expect(ParticipationMeter().line(ar: false), '');
      expect(mmss(125000), '2:05');
    });

    test('sound levels: audioLevel when given, otherwise worked out from the energy', () {
      final r = AudioLevelReader();
      var x = r.read([
        ('media-source', {'kind': 'audio', 'audioLevel': 0.4}),
        ('inbound-rtp', {'kind': 'audio', 'audioLevel': 0.1}),
        ('inbound-rtp', {'kind': 'video', 'audioLevel': 0.9}),
        ('outbound-rtp', {'kind': 'audio', 'audioLevel': 0.9}),
      ]);
      expect(x.mine, 0.4);
      expect(x.peer, 0.1);

      final r2 = AudioLevelReader();
      x = r2.read([
        ('inbound-rtp', {'mediaType': 'audio', 'totalAudioEnergy': 1.0, 'totalSamplesDuration': 10.0}),
      ]);
      expect(x.peer, isNull); // the first reading only sets the start
      x = r2.read([
        ('inbound-rtp', {'mediaType': 'audio', 'totalAudioEnergy': 1.25, 'totalSamplesDuration': 11.0}),
      ]);
      expect(x.peer, closeTo(0.5, 1e-9)); // sqrt(0.25 / 1)
    });
  });

  group('Batch 10 (14.7): duty hours', () {
    const periods = [WorkPeriod(1, 9 * 60, 12 * 60), WorkPeriod(3, 20 * 60, 1440)];
    // 2026-12-14 is a Monday (1), 2026-12-16 a Wednesday (3)
    test('on duty inside a period, off outside it', () {
      expect(onDutyAt(periods, DateTime(2026, 12, 14, 9)), isTrue);
      expect(onDutyAt(periods, DateTime(2026, 12, 14, 11, 59)), isTrue);
      expect(onDutyAt(periods, DateTime(2026, 12, 14, 12)), isFalse);
      expect(onDutyAt(periods, DateTime(2026, 12, 15, 10)), isFalse);
      expect(onDutyAt(periods, DateTime(2026, 12, 16, 23, 30)), isTrue);
      expect(onDutyAt(const [], DateTime(2026, 12, 14, 10)), isFalse);
      expect(dutyEndsAt(periods, DateTime(2026, 12, 14, 10)), DateTime(2026, 12, 14, 12));
      expect(dutyEndsAt(periods, DateTime(2026, 12, 16, 21)), DateTime(2026, 12, 17));
      expect(dutyEndsAt(periods, DateTime(2026, 12, 15, 10)), isNull);
    });

    test('requests reach the tutor when switched on or on duty, and never during do-not-disturb', () {
      final now = DateTime(2026, 12, 14, 10);
      expect(liveHelpOn(switchedOn: false, onDuty: false, now: now), isFalse);
      expect(liveHelpOn(switchedOn: true, onDuty: false, now: now), isTrue);
      expect(liveHelpOn(switchedOn: false, onDuty: true, now: now), isTrue);
      expect(liveHelpOn(switchedOn: false, onDuty: true, dndUntil: now.add(const Duration(minutes: 30)), now: now), isFalse);
      expect(liveHelpOn(switchedOn: true, onDuty: true, dndUntil: now.subtract(const Duration(minutes: 1)), now: now), isTrue);
    });
  });

  group('Batch 10: screens', () {
    tearDown(() {
      final v = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      v.resetPhysicalSize();
      v.resetDevicePixelRatio();
    });

    testWidgets('the tutor sees the participation chip in the room; the student does not', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      Widget room(FakeHub hub, bool tutor) => LessonRoomScreen(
            room: 'lesson-test',
            video: true,
            iAmTutor: tutor,
            transport: hub.join(),
            callBuilder: (k) => Container(key: k, color: Colors.black),
          );
      final hub = FakeHub();
      await tester.pumpWidget(MaterialApp(home: room(hub, true)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-meter')), findsOneWidget);
      expect(find.text('Participation'), findsOneWidget);

      final state = tester.state(find.byType(LessonRoomScreen)) as dynamic;
      state.onAudioLevels(0.3, 0.0);
      state.onAudioLevels(0.3, 0.0);
      state.onAudioLevels(0.3, 0.0);
      state.onAudioLevels(0.0, 0.3);
      await tester.pump();
      expect(find.textContaining('Student '), findsOneWidget); // a low share shows as a percent
      await tester.ensureVisible(find.byKey(const Key('room-meter'))); // the top bar scrolls; the chip is last
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-meter')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meter-student-talk')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      await tester.pumpWidget(MaterialApp(home: room(FakeHub(), false)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-meter')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    // no AppState: the screen reads the server only through [load] (sending is not pressed here)
    Widget report(Lesson l, Map<String, dynamic>? info) => MaterialApp(home: LessonReportScreen(lesson: l, load: (_) async => info));

    testWidgets('the report screen adds the participation line and hides AI while it is off', (tester) async {
      await tester.pumpWidget(report(_lesson(summary: 'Fractions.'), {
        'participation': {'tutor_talk_sec': 60, 'student_talk_sec': 40, 'room_sec': 100, 'student_board': 3},
        'ai_enabled': false,
      }));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-participation')), findsOneWidget);
      expect(find.byKey(const Key('report-ai')), findsNothing);
      await tester.tap(find.byKey(const Key('report-add-participation')));
      await tester.pump();
      final field = tester.widget<TextField>(find.byKey(const Key('report-text')));
      expect(field.controller!.text, 'Fractions.\nStudent participation: talked 40% of the talking time, added 3 to the board.');
    });

    testWidgets('when AI is on, the draft shows only if both agreed, and is copied for editing', (tester) async {
      await tester.pumpWidget(report(_lesson(), {'participation': null, 'ai_enabled': true, 'ai_both_ok': false}));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-ai-needs-ok')), findsOneWidget);
      expect(find.byKey(const Key('report-participation')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(report(_lesson(), {'participation': null, 'ai_enabled': true, 'ai_both_ok': true, 'ai_draft': 'We practised fractions.'}));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-ai-draft')), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('report-send'))).onPressed, isNull); // nothing to send yet
      await tester.tap(find.byKey(const Key('report-use-draft')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('report-text'))).controller!.text, 'We practised fractions.');
      expect(tester.widget<FilledButton>(find.byKey(const Key('report-send'))).onPressed, isNotNull);
    });

    testWidgets('a server without batch 10 still shows the summary box', (tester) async {
      await tester.pumpWidget(report(_lesson(summary: 'Old'), null));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-text')), findsOneWidget);
      expect(find.byKey(const Key('report-participation')), findsNothing);
      expect(find.byKey(const Key('report-ai')), findsNothing);
    });
  });
}
