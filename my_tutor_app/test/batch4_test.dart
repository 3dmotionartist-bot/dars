import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/shared/device_check_screen.dart';
import 'package:my_tutor_app/screens/shared/reminder_settings_screen.dart';
import 'package:my_tutor_app/services/media_choice.dart';
import 'package:my_tutor_app/services/reminder_plan.dart';
import 'package:my_tutor_app/widgets/get_ready_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

Lesson _lesson(String id, DateTime start, {bool online = true, LessonStatus status = LessonStatus.upcoming, int minutes = 60}) => Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: online,
      status: status,
      price: 8,
    );

void main() {
  final now = DateTime(2026, 12, 16, 9, 0);

  group('Batch 4 (6.2): reminder settings', () {
    test('reads the server settings, largest time first, and sends back only what can change', () {
      final s = ReminderSettings.fromJson({
        'minutes': [10, 1440, 30],
        'start_ring': false,
        'alarm_sound': 'ringtone',
        'email_weekly': false,
        'has_email': true,
        'choices': [5, 10, 15, 30, 60, 120, 1440],
        'sounds': ['alarm', 'ringtone', 'notification'],
      });
      expect(s.minutes, [1440, 30, 10]);
      expect(s.startRing, isFalse);
      expect(s.alarmOn, isTrue); // missing → default
      expect(s.alarmSound, 'ringtone');
      expect(s.emailWeekly, isFalse);
      expect(s.hasEmail, isTrue);
      expect(s.choices.first, 5);
      final j = s.copyWith(minutes: [60]).toJson();
      expect(j['minutes'], [60]);
      expect(j.containsKey('choices'), isFalse);
      expect(j.containsKey('has_email'), isFalse);
    });

    test('server names and labels of the reminder times', () {
      expect(reminderKind(1440), '24h');
      expect(reminderKind(60), '1h');
      expect(reminderKind(10), '10m');
      expect(reminderKind(30), '30m');
      expect(reminderLabel(1440, false), '24 hours');
      expect(reminderLabel(60, false), '1 hour');
      expect(reminderLabel(15, false), '15 minutes');
      expect(reminderLabel(120, true), 'ساعتين');
      expect(soundLabel('ringtone', false), 'Ringtone');
      expect(soundLabel('anything', false), 'Alarm sound');
    });
  });

  group('Batch 4 (6.2): the alarms the phone rings by itself', () {
    test('one alarm per time per upcoming lesson in the next 8 days, only those still ahead', () {
      final lessons = [
        _lesson('a', now.add(const Duration(hours: 30))), // 24h, 1h, 10m all ahead
        _lesson('b', now.add(const Duration(minutes: 30))), // only 10m ahead
        _lesson('c', now.add(const Duration(days: 10))), // too far
        _lesson('d', now.add(const Duration(hours: 5)), status: LessonStatus.cancelled),
        _lesson('e', now.subtract(const Duration(hours: 1))), // past
      ];
      final plan = planAlarms(lessons, const ReminderSettings(), now, ar: false);
      // Session 1 (6): plus the start ring of each lesson, at its start time.
      expect(plan.map((p) => '${p.lessonId}:${p.kind}').toList(), ['b:10m', 'b:start', 'a:24h', 'a:1h', 'a:10m', 'a:start']);
      expect(plan.first.body, 'Your Math lesson starts in 10 minutes');
      expect(plan.first.at, now.add(const Duration(minutes: 20)));
      expect(plan.first.toMap()['at'], now.add(const Duration(minutes: 20)).millisecondsSinceEpoch);
    });

    test('none when the alarm or the reminders are off, and the person\'s own times are used', () {
      final lessons = [_lesson('a', now.add(const Duration(hours: 3)))];
      expect(planAlarms(lessons, const ReminderSettings(alarmOn: false, startRing: false), now, ar: false), isEmpty);
      expect(planAlarms(lessons, const ReminderSettings(reminders: false), now, ar: false), isEmpty);
      final mine = planAlarms(lessons, const ReminderSettings(minutes: [120, 15], startRing: false), now, ar: true);
      expect(mine.map((p) => p.kind).toList(), ['120m', '15m']);
      expect(mine.first.title, 'تذكير بالدرس');
    });

    test('at most 40 alarms', () {
      final many = [for (var i = 0; i < 30; i++) _lesson('l$i', now.add(Duration(hours: 30 + i)))];
      expect(planAlarms(many, const ReminderSettings(), now, ar: false).length, 40);
    });
  });

  group('Batch 4 (6.1, 12.4): countdown, calendar link and the get-ready lesson', () {
    test('countdown words', () {
      expect(countdown(const Duration(seconds: 10), false), 'now');
      expect(countdown(const Duration(minutes: 45), false), 'in 45 min');
      expect(countdown(const Duration(hours: 2, minutes: 5), false), 'in 2 h 5 min');
      expect(countdown(const Duration(days: 2, hours: 3), false), 'in 2 days 3 h');
      expect(countdown(const Duration(days: 1), true), 'بعد 1 يوم');
    });

    test('Google Calendar link with the lesson time in UTC', () {
      final u = calendarLink(title: 'Math lesson', start: DateTime.utc(2026, 12, 20, 15, 0), minutes: 60, details: 'Dars');
      expect(u.host, 'calendar.google.com');
      expect(u.queryParameters['action'], 'TEMPLATE');
      expect(u.queryParameters['dates'], '20261220T150000Z/20261220T160000Z');
      expect(u.queryParameters['details'], 'Dars');
    });

    test('the get-ready lesson: online, from 10 minutes before until its end', () {
      final soon = _lesson('soon', now.add(const Duration(minutes: 8)));
      final later = _lesson('later', now.add(const Duration(minutes: 30)));
      final away = _lesson('away', now.add(const Duration(minutes: 5)), online: false);
      expect(getReadyLesson([later, away, soon], now)?.id, 'soon');
      expect(getReadyLesson([later], now), isNull);
      expect(getReadyLesson([soon], now.add(const Duration(minutes: 40)))?.id, 'soon'); // under way
      expect(getReadyLesson([soon], now.add(const Duration(minutes: 70))), isNull); // ended
    });
  });

  group('Batch 4 (12.5): the camera and microphone choice', () {
    test('the chosen devices replace the defaults; nothing chosen keeps them', () {
      const none = MediaChoice();
      expect(none.video({'facingMode': 'user'}), {'facingMode': 'user'});
      expect(none.audio({'echoCancellation': true}), {'echoCancellation': true});
      const c = MediaChoice(cameraId: 'cam2', micId: 'mic9', startCameraOff: true);
      expect(c.video({'facingMode': 'user', 'width': 640}), {'width': 640, 'deviceId': 'cam2'});
      expect(c.audio({'echoCancellation': true}), {'echoCancellation': true, 'deviceId': 'mic9'});
    });

    test('kept on this device', () async {
      SharedPreferences.setMockInitialValues({});
      await const MediaChoice(cameraId: 'x', startCameraOff: true).save();
      final back = await MediaChoice.load();
      expect(back.cameraId, 'x');
      expect(back.micId, '');
      expect(back.startCameraOff, isTrue);
    });
  });

  group('Batch 4: screens', () {
    testWidgets('reminder settings: picks times, at most 4', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ReminderSettingsScreen(initial: ReminderSettings())));
      await tester.pump();
      FilterChip chip(int m) => tester.widget<FilterChip>(find.byKey(Key('remind-$m')));
      expect(chip(1440).selected, isTrue);
      expect(chip(30).selected, isFalse);
      await tester.tap(find.byKey(const Key('remind-30')));
      await tester.pump();
      expect(chip(30).selected, isTrue);
      await tester.tap(find.byKey(const Key('remind-5')));
      await tester.pump();
      expect(chip(5).selected, isFalse); // a fifth time is refused
      expect(find.text('Pick at most 4 reminder times'), findsOneWidget);
      await tester.tap(find.byKey(const Key('remind-1440')));
      await tester.pump();
      expect(chip(1440).selected, isFalse);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('device check opens without the camera in tests and shows the switch', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: DeviceCheckScreen(openMedia: false)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mic-level')), findsOneWidget);
      expect(find.byKey(const Key('start-camera-off')), findsOneWidget);
    });

    testWidgets('get-ready card shows only near an online lesson and joins it', (tester) async {
      final l = _lesson('soon', now.add(const Duration(minutes: 6)));
      Lesson? joined;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ListView(children: [GetReadyCard(lessons: [l], onJoin: (x) => joined = x, now: () => now)])),
      ));
      expect(find.byKey(const Key('get-ready-card')), findsOneWidget);
      expect(find.textContaining('in 6 min'), findsOneWidget);
      await tester.tap(find.byKey(const Key('get-ready-join')));
      expect(joined?.id, 'soon');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: GetReadyCard(lessons: [l], onJoin: (_) {}, now: () => now.subtract(const Duration(hours: 1)))),
      ));
      expect(find.byKey(const Key('get-ready-card')), findsNothing);
    });
  });
}
