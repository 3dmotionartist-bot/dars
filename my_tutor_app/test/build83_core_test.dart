// Build 83 full app test: lost actions, offline start, "lesson starts now" / rating during a call,
// Do not disturb also stops calls, the Windows corner window, and reconnecting after the internet returns.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/services/after_lesson.dart';
import 'package:my_tutor_app/services/call_logic.dart';
import 'package:my_tutor_app/services/desktop_rules.dart';
import 'package:my_tutor_app/services/duty_hours.dart' as duty;
import 'package:my_tutor_app/services/net_retry.dart';
import 'package:my_tutor_app/widgets/busy_button.dart';
import 'package:supabase/supabase.dart' show PostgrestException, AuthException;

String _src(String path) => File(path).readAsStringSync();

Lesson _lesson(String id, DateTime start, {int minutes = 60, LessonStatus status = LessonStatus.upcoming}) => Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: true,
      status: status,
      price: 10,
    );

/// The body of one method in app_state.dart (from its signature to the next blank line + two-space member).
String _method(String src, String signature) {
  final i = src.indexOf(signature);
  expect(i, greaterThanOrEqualTo(0), reason: 'missing: $signature');
  final end = src.indexOf('\n  }\n', i);
  return src.substring(i, end);
}

void main() {
  group('1. lost actions: time limit, one retry for a dead connection only', () {
    test('connection failures are told apart from server refusals', () {
      expect(isConnectionError(TimeoutException('x')), isTrue);
      expect(isConnectionError(const SocketException('Connection reset by peer')), isTrue);
      expect(isConnectionError(Exception('ClientException: Connection closed before full header was received')), isTrue);
      expect(isConnectionError(Exception('Failed host lookup: abc.supabase.co')), isTrue);
      expect(isConnectionError(const PostgrestException(message: 'Connection closed? no: Slot not free', code: 'P0001')), isFalse);
      expect(isConnectionError(const AuthException('Invalid login credentials')), isFalse);
      expect(isConnectionError(Exception('Slot is not free')), isFalse);
    });

    test('retried once, and only for a connection failure', () {
      expect(shouldRetry(TimeoutException('x'), attempt: 0), isTrue);
      expect(shouldRetry(TimeoutException('x'), attempt: 1), isFalse);
      expect(shouldRetry(const PostgrestException(message: 'no'), attempt: 0), isFalse);
      expect(shouldRetry(TimeoutException('x'), attempt: 0, retries: 0), isFalse);
    });

    test('a dead connection is sent again once and then succeeds', () async {
      var n = 0;
      final r = await withNetRetry(() async {
        n++;
        if (n == 1) throw const SocketException('Connection closed');
        return 'ok';
      }, pause: Duration.zero);
      expect(r, 'ok');
      expect(n, 2);
    });

    test('a server refusal is never sent twice', () async {
      var n = 0;
      await expectLater(
          withNetRetry(() async {
            n++;
            throw const PostgrestException(message: 'Reason required');
          }, pause: Duration.zero),
          throwsA(isA<PostgrestException>()));
      expect(n, 1);
    });

    test('a call that never answers stops at the time limit (twice) and fails', () async {
      var n = 0;
      await expectLater(
          withNetRetry(() {
            n++;
            return Completer<void>().future; // the idle Windows app: no answer at all
          }, limit: const Duration(milliseconds: 30), pause: Duration.zero),
          throwsA(isA<TimeoutException>()));
      expect(n, 2);
    });

    test('the failure text says nothing was saved', () {
      expect(netFailText(ar: false), contains('nothing was saved'));
      expect(netFailText(ar: true), contains('لم يُحفظ'));
    });

    test('_run has the time limit, and the screens change only after the server answered', () {
      final s = _src('lib/state/app_state.dart');
      expect(_method(s, 'Future<bool> _run('), contains('withNetRetry(call)'));
      for (final (sig, apply) in [
        ('Future<bool> setAvailable(bool v)', 'tutorAvailable = v;'),
        ('Future<bool> setDnd(int minutes)', 'dndMinutes = minutes;'),
        ('Future<bool> updateTutorSettings(', 'if (startStep != null) myStartStep'),
        ('Future<bool> declineRequest(LiveRequest r)', 'liveRequests.remove(r);'),
      ]) {
        final m = _method(s, sig);
        expect(m.indexOf('await _run('), greaterThanOrEqualTo(0), reason: sig);
        expect(m.indexOf('await _run('), lessThan(m.indexOf(apply)), reason: '$sig shows the value before the server answered');
      }
      expect(_method(s, 'Future<bool> answerBookingRequest('), contains("busy: 'booking:"));
    });
  });

  group('1. BusyButton: a spinner from the first press until the server answers', () {
    testWidgets('one press, spinner, no second send', (tester) async {
      final done = Completer<bool>();
      var presses = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BusyButton(
            key: const Key('decline'),
            onPressed: () {
              presses++;
              return done.future;
            },
            child: const Text('Decline'),
          ),
        ),
      ));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.tap(find.byKey(const Key('decline')));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byKey(const Key('decline')));
      await tester.pump();
      expect(presses, 1);
      done.complete(true);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('BusySwitch keeps the saved value and ignores presses while saving', (tester) async {
      var changed = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: BusySwitch(value: false, busy: true, onChanged: (_) => changed++)),
      ));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(changed, 0);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });
  });

  group('2. offline start', () {
    test('the start reads the saved profile and chats before any network, and has time limits', () {
      final s = _src('lib/state/app_state.dart');
      final boot = _method(s, 'Future<void> _boot() async {');
      expect(boot, contains('_b.init().timeout(bootNetLimit)'));
      expect(boot, isNot(contains('await _loadTutors();')));
      final cache = boot.indexOf('await _readProfileCache()');
      final chats = boot.indexOf('await _loadChatCache()');
      final ready = boot.indexOf('booting = false;');
      expect(cache, greaterThan(0));
      expect(chats, greaterThan(cache));
      expect(ready, greaterThan(chats));
      expect(boot.substring(0, ready), isNot(contains('await refresh()')));
      expect(_method(s, 'Future<void> _loadTutorsLimited()'), contains('.timeout('));
    });
  });

  group('3. "Your lesson starts now" and the rating', () {
    final now = DateTime(2026, 12, 18, 18, 30);
    test('no "starts now" box inside that same lesson', () {
      expect(shouldOfferLessonStart(lessonId: 'L1', callRoom: ''), isTrue);
      expect(shouldOfferLessonStart(lessonId: 'L1', callRoom: 'lesson-L1'), isFalse);
      expect(shouldOfferLessonStart(lessonId: 'L1', callRoom: 'lesson-L2'), isTrue);
      expect(shouldOfferLessonStart(lessonId: '', callRoom: ''), isFalse);
    });

    test('the rating never opens during a call or before the end time', () {
      final running = _lesson('r', now.subtract(const Duration(minutes: 20)));
      final ended = _lesson('e', now.subtract(const Duration(minutes: 70)), status: LessonStatus.delivered);
      expect(mayAskRating(running, now, inCall: false), isFalse);
      expect(mayAskRating(ended, now, inCall: true), isFalse);
      expect(mayAskRating(ended, now, inCall: false), isTrue);
      expect(lessonToRate([running], now, left: {'r'}), isNull);
      expect(lessonToRate([running, ended], now, left: {'r'})!.id, 'e');
    });

    test('the sheet waits for the call to end and checks the end time', () {
      final s = _src('lib/widgets/rate_lesson_sheet.dart');
      expect(s, contains('while (rateSheetInCall())'));
      expect(s, contains('mayAskRating(lesson, now(), inCall: false)'));
      expect(_src('lib/state/app_state.dart'), contains('rateSheetInCall = () => inCallNow;'));
    });
  });

  group('4. Do not disturb also stops calls', () {
    final now = DateTime(2026, 12, 18, 18, 0);
    test('calls are silenced only while DND runs', () {
      expect(dndSilencesCalls(dndUntil: null, now: now), isFalse);
      expect(dndSilencesCalls(dndUntil: now.add(const Duration(minutes: 30)), now: now), isTrue);
      expect(dndSilencesCalls(dndUntil: now.subtract(const Duration(minutes: 1)), now: now), isFalse);
    });

    test('the missed-call notice says why', () {
      expect(dndMissedCallText('Sara', ar: false).body, 'Missed call from Sara (Do not disturb)');
      expect(dndMissedCallText('سارة', ar: true).body, 'مكالمة فائتة من سارة (عدم الإزعاج)');
    });

    test('the ringing path checks DND before it rings or opens the corner window', () {
      final s = _src('lib/state/app_state.dart');
      final m = _method(s, 'void _incomingCall(');
      final dnd = m.indexOf('dndSilencesCalls(');
      expect(dnd, greaterThan(0));
      expect(dnd, lessThan(m.indexOf('Ringer.ring(')));
      expect(dnd, lessThan(m.indexOf('DesktopShell.I.callCorner(')));
    });

    test('Android: the missed-call push of a DND call is silent', () {
      expect(_src('android_src/DarsMessagingService.kt'), contains('d["dnd"] == "true"'));
      final n = _src('android_src/DarsNotify.kt');
      expect(n, contains('MISSED_QUIET'));
      expect(n, contains('IMPORTANCE_LOW'));
    });

    test("the dashboard line says calls are silenced", () {
      final line = duty.availabilityLine(
          switchedOn: true, onDuty: false, dndUntil: now.add(const Duration(hours: 1)), now: now, ar: false, clock: (_) => '19:00');
      expect(line, startsWith('Do not disturb until 19:00'));
      expect(line, contains('calls are silenced'));
    });
  });

  group('5. Windows corner window', () {
    test('after Decline (or a missed call) Dars stays in the tray when it was there', () {
      expect(cornerEndsInTray(answered: false, wasVisible: false), isTrue);
      expect(cornerEndsInTray(answered: false, wasVisible: true), isFalse);
      expect(cornerEndsInTray(answered: true, wasVisible: false), isFalse);
    });

    test('the buttons act on the press itself on the computer only', () {
      expect(actOnPointerDown(desktop: true), isTrue);
      expect(actOnPointerDown(desktop: false), isFalse);
      final s = _src('lib/screens/shared/incoming_call_screen.dart');
      expect(s, contains('onPointerDown'));
    });

    test('the corner window steps run in order and a hidden window is not maximized', () {
      final s = _src('lib/services/desktop_shell.dart');
      expect(s, contains('_inOrder('));
      expect(s, contains('_maximizeOnShow = true'));
      expect(s, contains('await windowManager.focus();'));
    });
  });

  group('6. reconnecting after the internet returns', () {
    test('retries are at most 8 seconds apart', () {
      expect([for (var n = 0; n < 7; n++) quickRetryDelay(n).inSeconds], [0, 2, 4, 6, 8, 8, 8]);
      expect(netWatchEvery, lessThanOrEqualTo(const Duration(seconds: 3)));
    });

    test('the relay is blamed only when this device is online', () {
      expect(reconnectReason(deviceOnline: false, relayWarn: true), ReconnectReason.internetOff);
      expect(reconnectReason(deviceOnline: true, relayWarn: true), ReconnectReason.relayNotAnswering);
      expect(reconnectReason(deviceOnline: null, relayWarn: true), ReconnectReason.relayNotAnswering);
      expect(reconnectReason(deviceOnline: true, relayWarn: false), ReconnectReason.plain);
    });

    test('the call screen says the internet is off and retries when it is back', () {
      final s = _src('lib/screens/shared/live_call_screen.dart');
      expect(s, contains('Your internet seems to be off'));
      expect(s, contains('يبدو أن الإنترنت عندك مقطوع'));
      expect(s, contains('_watchNetwork()'));
      expect(s, contains('quickRetryDelay(_retryN++)'));
    });
  });
}
