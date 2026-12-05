import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/session_guard.dart';
import 'package:my_tutor_app/widgets/common.dart';

const me = 'student-1';
const admin = 'admin-1';

void main() {
  group('Round I1c: a sign-in pushed in from another tab is not taken', () {
    bool foreign({String? saved = me, String? incoming, bool out = false, int own = 0, bool restoring = false}) =>
        isForeignAuthEvent(savedUid: saved, newUid: incoming, signedOut: out, ownCalls: own, restoring: restoring);

    test('the admin dashboard signing in while the student app is open', () {
      expect(foreign(incoming: admin), isTrue);
    });
    test('a sign-in while this app is signed out that the app did not ask for', () {
      expect(foreign(saved: null, incoming: admin), isTrue);
    });
    test('the other tab signing out while this app is signed in', () {
      expect(foreign(out: true), isTrue);
    });
    test('our own token refresh is fine', () {
      expect(foreign(incoming: me), isFalse);
    });
    test('the app\'s own sign-in, sign-out and restore are never foreign', () {
      expect(foreign(saved: null, incoming: me, own: 1), isFalse);
      expect(foreign(incoming: admin, own: 1), isFalse);
      expect(foreign(out: true, own: 1), isFalse);
      expect(foreign(incoming: admin, restoring: true), isFalse);
    });
    test('a sign-out while signed out changes nothing', () {
      expect(foreign(saved: null, out: true), isFalse);
    });
  });

  group('Round I1c: a pushed call rings only on the account it is for', () {
    test('not for our own call', () {
      expect(pushedCallIsForMe({'sender_id': me, 'for_user': 'tutor-1'}, me), isFalse);
    });
    test('not for a call meant for another account on this phone', () {
      expect(pushedCallIsForMe({'sender_id': 'tutor-1', 'for_user': 'someone-else'}, me), isFalse);
    });
    test('yes for a call to us', () {
      expect(pushedCallIsForMe({'sender_id': 'tutor-1', 'for_user': me}, me), isTrue);
    });
    test('older servers (no fields) still ring', () {
      expect(pushedCallIsForMe({'room': 'x'}, me), isTrue);
    });
  });

  group('Round I1c: exact pounds', () {
    setUp(() {
      Money.sypPerUsd = 150;
      Money.showSyp = true;
      Money.arabic = false;
    });
    tearDown(() => Money.sypPerUsd = 0);

    test('3,650 + 500 pounds shows 4,150 (was 4,149)', () {
      final plus500 = double.parse((500 / 150).toStringAsFixed(6));
      expect(sypOf(24.33 + plus500), 4150);
      expect(sypOf(27.663333), 4150);
      expect(sypOf(plus500), 500);
    });
    test('the earlier cases still hold', () {
      expect(sypOf(24.33), 3650);
      expect(sypOf(24.330000000000002), 3650);
      expect(sypOf(-24.33), -3650);
      expect(sypOf(16), 2400);
    });
  });

  group('Round I1c: wiring', () {
    test('the backend checks every sign-in event and puts its own back', () {
      final s = File('lib/data/backend.dart').readAsStringSync();
      expect(s.contains('isForeignAuthEvent('), isTrue);
      expect(s.contains('unawaited(_putBackOwnSession());'), isTrue);
      expect(s.contains("_own(() => db.auth.signInWithPassword("), isTrue);
      final st = File('lib/state/app_state.dart').readAsStringSync();
      expect(st.contains('_b.onSessionPutBack = () => unawaited(_onSessionPutBack());'), isTrue);
    });
    test('a refused booking keeps its reason on screen', () {
      final s = File('lib/screens/student/booking_screen.dart').readAsStringSync();
      expect(s.contains("key: const Key('bookError')"), isTrue);
      expect(s.contains('_bookError = why;'), isTrue);
    });
    test('pushed calls are checked in Dart and on Android', () {
      expect(File('lib/state/app_state.dart').readAsStringSync().contains('if (!pushedCallIsForMe(call, _b.uid))'), isTrue);
      final k = File('android_src/DarsMessagingService.kt').readAsStringSync();
      expect(k.contains('val forUser = d["for_user"]'), isTrue);
      expect(k.contains('type == "call" && sender.isNotEmpty() && sender == me'), isTrue);
    });
  });
}
