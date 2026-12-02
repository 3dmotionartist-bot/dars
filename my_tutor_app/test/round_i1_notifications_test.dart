import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/live_privacy.dart';

void main() {
  const me = '00000000-0000-0000-0000-0000000000b1';
  const other = '00000000-0000-0000-0000-0000000000c1';

  group('Round I1 (1.1): a live notification shows only to its own person', () {
    test('my notification is shown', () {
      expect(notificationIsMine({'user_id': me, 'title': 'Lesson booked'}, me), isTrue);
    });
    test("someone else's notification is dropped (an admin account receives them all from old servers)", () {
      expect(notificationIsMine({'user_id': other, 'title': 'New booking'}, me), isFalse);
    });
    test('a row without a user, or while signed out, is dropped', () {
      expect(notificationIsMine({'title': 'x'}, me), isFalse);
      expect(notificationIsMine({'user_id': me}, null), isFalse);
      expect(notificationIsMine({'user_id': ''}, ''), isFalse);
    });
  });

  group('Round I1 (1.1): live events of an old account are dropped after sign-out / switch', () {
    test('same account, signed in: shown', () {
      expect(liveEventCurrent(subscribedFor: me, signedIn: me, loggedIn: true), isTrue);
    });
    test('after sign-out: dropped', () {
      expect(liveEventCurrent(subscribedFor: me, signedIn: null, loggedIn: false), isFalse);
      expect(liveEventCurrent(subscribedFor: me, signedIn: me, loggedIn: false), isFalse);
    });
    test('another account signed in on the same phone or browser: dropped', () {
      expect(liveEventCurrent(subscribedFor: me, signedIn: other, loggedIn: true), isFalse);
    });
    test('a channel opened before any sign-in never shows anything', () {
      expect(liveEventCurrent(subscribedFor: null, signedIn: me, loggedIn: true), isFalse);
      expect(liveEventCurrent(subscribedFor: '', signedIn: '', loggedIn: true), isFalse);
    });
  });

  test('Round I1 (1.1): the live connection asks the server only for my notifications', () {
    final src = File('lib/data/backend.dart').readAsStringSync();
    final i = src.indexOf("table: 'notifications'");
    expect(i, greaterThan(0));
    final block = src.substring(i, src.indexOf('callback:', i));
    expect(block, contains("column: 'user_id'"));
    expect(block, contains('PostgresChangeFilterType.eq'));
  });

  test('Round I1 (1.1): sign-out clears pop-ups and ringing, and live callbacks check the account', () {
    final src = File('lib/state/app_state.dart').readAsStringSync();
    expect(src, contains('notificationIsMine(r, me)'));
    expect(src, contains('liveEventCurrent(subscribedFor: me'));
    expect(src, contains('clearSnackBars()'));
  });
}
