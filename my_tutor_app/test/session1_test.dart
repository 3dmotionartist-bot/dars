// Session 1 (test session on build 81): one test group per finding, in the tester's order.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show GlobalKey, Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/backend.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/room/board_doc.dart';
import 'package:my_tutor_app/room/room_files.dart';
import 'package:my_tutor_app/room/room_state.dart';
import 'package:my_tutor_app/room/room_video.dart';
import 'package:my_tutor_app/screens/shared/device_check_screen.dart';
import 'package:my_tutor_app/services/call_logic.dart';
import 'package:my_tutor_app/services/media_choice.dart';
import 'package:my_tutor_app/teach/teach_logic.dart';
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
      expect('.timeout(cameraWait)'.allMatches(call).length, 4); // Session 2 (J.8): taking the camera back after a photo waits too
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

  group('Session 1 (4): lesson room files', () {
    test('the web gets its own copy of the PDF bytes (pdfrx moved them away and the file read as empty)', () {
      expect(_src('lib/room/lesson_room_screen.dart'), contains('PdfDocument.openData(Uint8List.fromList(bytes)'));
    });

    test('a new file tells the other side, which lists it at once; the board ignores the message', () {
      expect(roomFilesChanged, {'o': 'files'});
      final room = _src('lib/room/lesson_room_screen.dart');
      expect(room, contains('_send([roomFilesChanged]);'));
      expect(room, contains("case 'files':"));
      final doc = BoardDoc();
      expect(doc.apply(roomFilesChanged), isFalse);
      expect(doc.itemCount, 0);
    });
  });

  group('Session 1 (5): the board after both leave and come back', () {
    final add = <String, dynamic>{'o': 'add', 'id': 'x'};
    test('an empty board gets the saved drawings back; a drawn one is left alone', () {
      final blank = BoardDoc().snapshot(); // always holds the page list, so "not empty" never meant drawings
      expect(shouldRestoreBoard(itemsHere: 0, saved: blank), isFalse);
      expect(shouldRestoreBoard(itemsHere: 0, saved: [...blank, add]), isTrue);
      expect(shouldRestoreBoard(itemsHere: 3, saved: [add]), isFalse);
    });

    test('a fresh empty board never saves over the saved one before it was checked', () {
      expect(canSaveBoard(items: 0, checked: false), isFalse);
      expect(canSaveBoard(items: 0, checked: true), isTrue); // cleared on purpose
      expect(canSaveBoard(items: 2, checked: false), isTrue);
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

  group('Session 1 (8): camera and microphone check', () {
    test('the camera facing comes from its name, so "Facing back" opens the back camera', () {
      expect(cameraFacingOf('Camera 0, Facing back, Orientation 90'), 'environment');
      expect(cameraFacingOf('camera2 1, facing front'), 'user');
      expect(cameraFacingOf('Logitech C920'), '');
      final back = const MediaChoice(cameraId: '0', cameraFacing: 'environment').video({'facingMode': 'user', 'width': 640});
      expect(back['facingMode'], 'environment');
      expect(back['deviceId'], '0');
      expect(back['width'], 640);
      final unknown = const MediaChoice(cameraId: 'abc').video({'facingMode': 'user'});
      expect(unknown.containsKey('facingMode'), isFalse);
      expect(const MediaChoice().video({'facingMode': 'user'}), {'facingMode': 'user'});
    });

    test('names people understand instead of the raw camera names', () {
      expect(friendlyDeviceName('Camera 0, Facing back, Orientation 90', 0, ar: false, camera: true), 'Back camera');
      expect(friendlyDeviceName('Camera 1, Facing front, Orientation 270', 1, ar: true, camera: true), 'الكاميرا الأمامية');
      expect(friendlyDeviceName('', 2, ar: false, camera: true), 'Camera 3');
      expect(friendlyDeviceName('Logitech C920', 0, ar: false, camera: true), 'Logitech C920');
    });

    test('the level bar reads the sound sent, or heard back on the loopback', () {
      expect(micLevel(), isNull);
      expect(micLevel(sent: 0.4), 0.4);
      expect(micLevel(sent: 0, heard: 0.3), 0.3);
      expect(micLevel(sent: 0.5, heard: 0.2), 0.5);
      final d = _src('lib/screens/shared/device_check_screen.dart');
      expect(d, contains('_echo'));
      expect(d, contains('micLevel(sent: sent, heard: heard)'));
    });

    test('my own picture is not mirrored for the back camera', () {
      expect(_src('lib/screens/shared/live_call_screen.dart'), contains('RTCVideoView(_local, mirror: !_backCam,'));
    });
  });

  group('Session 1 (9): the movable video bubble', () {
    const screen = Size(800, 1280);
    test('its usual place is the top corner on the reading end, under the top bar', () {
      expect(bubbleSpot(null, screen, top: 24, rtl: true), const Offset(8, 128));
      expect(bubbleSpot(null, screen, top: 24, rtl: false), Offset(800 - bubbleSize.width - 8, 128));
    });

    test('dragged anywhere, it stays inside the screen', () {
      expect(bubbleSpot(const Offset(300, 600), screen, rtl: false), const Offset(300, 600));
      expect(bubbleSpot(const Offset(-50, -50), screen, top: 24, rtl: false), const Offset(8, 32));
      final far = bubbleSpot(const Offset(5000, 5000), screen, bottom: 40, rtl: false);
      expect(far, Offset(800 - bubbleSize.width - 8, 1280 - bubbleSize.height - 40 - 8));
      expect(_src('lib/room/lesson_room_screen.dart'), contains('onPanUpdate'));
    });
  });

  group('Session 1 (10): the school stage after an offline start', () {
    test('the profile is loaded again when back online, and a booking never sends a default level', () {
      final a = _src('lib/state/app_state.dart');
      expect(a, contains("String? get bookingLevel => profileLoaded ? levelId : null;"));
      expect(a, contains('    if (!profileLoaded) {\n      try {\n        if (await _loadProfile()) await _saveProfileCache();'));
      expect(a, contains("'p_level': bookingLevel,"));
      expect(a, isNot(contains("'p_hours': hours, 'p_level': levelId,")));
      expect(a, contains("'level': levelId, 'curriculum': curriculumId"));
      expect(a, contains('profileLoaded = false; // Session 1 (10)'));
    });

    test('the server books at the student\'s own level when the app sends none', () {
      final m = File('../my_tutor_backend/supabase/migrations/20261113000013_week2_retest.sql').readAsStringSync();
      expect(m, contains("lvl   := coalesce(p_level, (select level_id from profiles where id = u), 'high');"));
    });
  });

  group('Session 1 (13): small things', () {
    test('a matching answer reads "left ← right", also when the server sends pairs', () {
      expect(matchAnswerText(['1+1', '2+2'], ['2', '4']), '1+1 ← 2\n2+2 ← 4');
      expect(matchAnswerText(['1+1'], [['1+1', '2']]), '1+1 ← 2');
      expect(matchAnswerText(['a'], null), '');
      expect(matchAnswerText(['a', 'b'], ['x']), 'a ← x');
    });

    test('the waiting texts sit above the call buttons, also in the narrow side panel', () {
      expect(callButtonsHeight(1200, 8), 28 + 58);
      expect(callButtonsHeight(320, 8), 28 + 2 * 58 + 12); // 4 a row
      expect(callButtonsHeight(150, 8), 28 + 4 * 58 + 3 * 12); // 2 a row
      expect(callButtonsHeight(40, 3), 28 + 3 * 58 + 2 * 12);
      expect(_src('lib/screens/shared/live_call_screen.dart'), contains('callButtonsHeight(MediaQuery.of(context).size.width, buttons.length)'));
    });

    test('a device with no WebView gets a message instead of a blank video tab', () async {
      expect(await androidHasWebView(), isTrue); // no answer from the native side: try the player as before
      expect(noPlayerText(ar: false, noWebView: true), contains('Android System WebView'));
      expect(noPlayerText(ar: true, noWebView: true), contains('Android System WebView'));
      expect(noPlayerText(ar: false, noWebView: false), contains('computer'));
      expect(_src('android_src/MainActivity.kt'), contains('"hasWebView" ->'));
    });

    test('the tutor can open their own PDF from My materials', () {
      final t = _src('lib/teach/teach_screens.dart');
      expect(t, contains("PopupMenuItem(key: const Key('teach-do-open'), value: 'open'"));
      expect(t, contains("case 'open':"));
      expect(t, contains("key: const Key('material-open')"));
    });
  });
}
