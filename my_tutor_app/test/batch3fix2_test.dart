import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/screens/shared/chat_logic.dart';
import 'package:my_tutor_app/screens/shared/incoming_call_screen.dart';
import 'package:my_tutor_app/screens/student/home_screen.dart' show AdvisorCard;
import 'package:my_tutor_app/services/app_font.dart';
import 'package:my_tutor_app/services/call_logic.dart';
import 'package:my_tutor_app/services/calls.dart';
import 'package:my_tutor_app/services/price_rule.dart';
import 'package:my_tutor_app/widgets/common.dart';

// Batch 3-fix2: findings of test round 1b (11 Dec 2026, build 67).
Widget _ar(Widget child, {double width = 360}) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(width: width, child: child))),
    );

void main() {
  group('1. money: a change typed in pounds comes back exactly', () {
    setUp(() {
      Money.sypPerUsd = 150;
      Money.showSyp = true;
      Money.arabic = true;
    });
    tearDown(() => Money.sypPerUsd = 0);

    test('10,000 SYP stays 10,000 (was 10,001 / -10,001)', () {
      final usd = usdExact(toUsd(10000));
      expect(usd, 66.666667);
      expect(sypOf(usd), 10000);
      expect(sypOf(-usd), -10000);
      expect(moneyMain(usd), '10,000 ل.س');
    });
    test('the wallet history line is the exact amount (it was cut to cents first: \$66.67 = 10,001)', () {
      expect(sypOf(66.666667), 10000);
      expect(sypOf(66.67), 10001, reason: 'what cents did');
    });
    test('booking total: 3,600 minus a 50 SYP balance is 3,550 (was 3,551)', () {
      final total = 24 - usdExact(toUsd(50));
      expect(sypOf((total * 1e6).round() / 1e6), 3550);
    });
    test('a top-up of 10,000 SYP is asked as 10,000 SYP', () {
      expect(sypOf(usdExact(toUsd(10000))), 10000);
      expect(sypOf(usdExact(toUsd(2500))), 2500);
    });
  });

  group('3. a call that could not be sent never rings later', () {
    final now = DateTime(2026, 12, 11, 21, 44);
    test('a call invite goes out only within a minute of the tap', () {
      expect(callInviteSendable(now.subtract(const Duration(seconds: 5)), now), isTrue);
      expect(callInviteSendable(now.subtract(const Duration(seconds: 61)), now), isFalse);
      expect(callInviteSendable(now.subtract(const Duration(minutes: 3)), now), isFalse, reason: 'test 1b: sent when the internet came back');
    });
    test('failed call invites are never retried; other messages and meeting links are', () {
      final call = Message(mine: true, text: Calls.invite('abcde-fghjk-mnpqr-stuvw', video: false), time: now, type: MsgType.call, failed: true);
      final meet = Message(mine: true, text: Calls.meeting('abcde-fghjk-mnpqr-stuvw'), time: now, type: MsgType.call, failed: true);
      final text = Message(mine: true, text: 'hi', time: now, failed: true);
      expect(messageRetryable(call), isFalse);
      expect(messageRetryable(meet), isTrue);
      expect(messageRetryable(text), isTrue);
    });
  });

  group('4. the green «رد» always does something', () {
    test('Answer on a ringing screen the app lost track of still opens the call, unless it ended', () {
      expect(answerOrphanedRing(inCall: false, ended: false), isTrue);
      expect(answerOrphanedRing(inCall: true, ended: false), isFalse);
      expect(answerOrphanedRing(inCall: false, ended: true), isFalse);
    });
    testWidgets('a tap on «رد» (circle or label) answers, and the screen closes even if nothing else does', (t) async {
      var answered = 0;
      await t.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
              builder: (_) => IncomingCallScreen(name: 'Motionaro Pro', video: false, onAccept: () => answered++, onDecline: () {}),
            )),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600)); // the ringing screen pulses forever: no pumpAndSettle
      expect(find.byType(IncomingCallScreen), findsOneWidget);
      await t.tap(find.byKey(const Key('call-answer')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(answered, 1);
      expect(find.byType(IncomingCallScreen), findsNothing, reason: 'test 1b: the screen stayed with dead buttons');
    });
  });

  group('5. one price rule everywhere', () {
    test('the server table wins; my level uses the booking quote; the old estimate only when offline', () {
      final table = {'middle': 16.0, 'high': 20.0};
      expect(hourlyPriceFor(level: 'middle', table: table, ownLevel: 'middle', quote: 16, listPrice: 16, base: 20, factor: 0.9), 16);
      expect(hourlyPriceFor(level: 'middle', ownLevel: 'middle', quote: 16, base: 20, factor: 0.9), 16,
          reason: 'test 1b: the profile showed 2,700 (20 × 0.9) while booking charged 2,400');
      expect(hourlyPriceFor(level: 'middle', ownLevel: 'middle', listPrice: 16, base: 20, factor: 0.9), 16);
      expect(hourlyPriceFor(level: 'high', base: 20, factor: 1), 20);
      expect(levelPricesDiffer(table), isTrue);
      expect(levelPricesDiffer({'middle': 20, 'high': 20}), isFalse);
      expect(levelPricesDiffer(null), isFalse);
    });
    test('lists and cards show my level\'s price (what booking charges), not the base', () {
      final base = MockData.tutors.first;
      final mine = Tutor(
        id: base.id, name: base.name, headline: base.headline, about: base.about, subjectIds: base.subjectIds, tags: base.tags,
        rating: base.rating, reviewCount: base.reviewCount, hoursTaught: base.hoursTaught, students: base.students,
        pricePerHour: 20, maxDiscount: base.maxDiscount, available: base.available, instantBooking: base.instantBooking,
        isNew: base.isNew, gender: base.gender, country: base.country, languages: base.languages, years: base.years,
        matchScore: base.matchScore, color: base.color, levelPrice: 16,
      );
      expect(mine.priceForMe, 16);
      expect(base.priceForMe, base.pricePerHour.toDouble(), reason: 'older server: the base price');
    });
  });

  group('6. account page at 360 px', () {
    testWidgets('balance: the label stays on one line above the amount; nothing overflows', (t) async {
      await t.pumpWidget(_ar(BalanceCard(label: 'رصيدك الحالي', amount: '10,000 ل.س (\$66.67)'), width: 328));
      expect(t.takeException(), isNull);
      final label = t.widget<Text>(find.byKey(const Key('balance-label')));
      expect(label.maxLines, 1);
      expect(t.getRect(find.byKey(const Key('balance-label'))).bottom <= t.getRect(find.byKey(const Key('balance-amount'))).top + 0.5, isTrue);
    });
    testWidgets('a long e-mail stays on one line', (t) async {
      await t.pumpWidget(_ar(const AccountContactLine('mrmoaazrihani16@gmail.com'), width: 180));
      expect(t.takeException(), isNull);
      expect(t.widget<Text>(find.byKey(const Key('account-contact'))).maxLines, 1);
    });
    testWidgets('"Need help booking?": the button goes under the text on a phone, beside it on a wide screen', (t) async {
      await t.pumpWidget(_ar(AdvisorCard(onContact: () {}), width: 328));
      expect(t.takeException(), isNull);
      final narrowButton = t.getRect(find.byKey(const Key('advisor-contact')));
      final title = t.getRect(find.text('تحتاج مساعدة في الحجز؟'));
      expect(narrowButton.top, greaterThanOrEqualTo(title.bottom));
      await t.pumpWidget(_ar(AdvisorCard(onContact: () {}), width: 700));
      final wideButton = t.getRect(find.byKey(const Key('advisor-contact')));
      // Right to left: the button sits to the left of the text, on the same row (not under it).
      expect(wideButton.right, lessThanOrEqualTo(t.getRect(find.text('تحتاج مساعدة في الحجز؟')).left));
    });
  });

  group('7. Windows app: Enter sends, Shift+Enter is a new line', () {
    test('desktop', () {
      expect(enterSendsMessage(desktop: true, key: LogicalKeyboardKey.enter, shift: false), isTrue);
      expect(enterSendsMessage(desktop: true, key: LogicalKeyboardKey.numpadEnter, shift: false), isTrue);
      expect(enterSendsMessage(desktop: true, key: LogicalKeyboardKey.enter, shift: true), isFalse);
      expect(enterSendsMessage(desktop: true, key: LogicalKeyboardKey.keyA, shift: false), isFalse);
    });
    test('phones keep Enter as a new line', () {
      expect(enterSendsMessage(desktop: false, key: LogicalKeyboardKey.enter, shift: false), isFalse);
    });
  });

  group('8. ended calls do not offer "Join call"', () {
    final now = DateTime(2026, 12, 11, 21, 48);
    test('a fresh call can be joined', () {
      expect(callJoinable(sentAt: now.subtract(const Duration(seconds: 20)), now: now), isTrue);
    });
    test('not after it ended here, and not once it is over (test 1b: old bubbles from 30/11 still had it)', () {
      expect(callJoinable(sentAt: now.subtract(const Duration(seconds: 20)), now: now, endedHere: true), isFalse);
      expect(callJoinable(sentAt: now.subtract(const Duration(minutes: 3)), now: now), isFalse);
      expect(callJoinable(sentAt: DateTime(2026, 11, 30), now: now), isFalse);
    });
  });

  group('9. web: text shows at once while IBM Plex loads', () {
    test('Tajawal first, IBM Plex when it has loaded', () async {
      AppFont.family = 'IBMPlexSansArabic';
      final plex = Completer<void>();
      final loaded = <String>[];
      final before = AppFont.changes.value;
      await AppFont.startWeb(loadFamily: (f, files) {
        loaded.add(f);
        return f == 'Tajawal' ? Future<void>.value() : plex.future;
      });
      expect(AppFont.family, 'Tajawal', reason: 'the text shows straight away in the small font');
      expect(loaded, ['Tajawal', 'IBMPlexSansArabic']);
      plex.complete();
      await Future<void>.delayed(Duration.zero);
      expect(AppFont.family, 'IBMPlexSansArabic');
      expect(AppFont.changes.value, before + 1);
    });
    test('IBM Plex fails to load: Tajawal stays', () async {
      AppFont.family = 'IBMPlexSansArabic';
      await AppFont.startWeb(loadFamily: (f, files) => f == 'Tajawal' ? Future<void>.value() : Future<void>.error(Exception('offline')));
      await Future<void>.delayed(Duration.zero);
      expect(AppFont.family, 'Tajawal');
    });
    test('Tajawal chosen: IBM Plex is not downloaded at all', () async {
      AppFont.family = 'Tajawal';
      final loaded = <String>[];
      await AppFont.startWeb(loadFamily: (f, files) async => loaded.add(f));
      expect(loaded, ['Tajawal']);
    });
    test('a slow line does not hold the start longer than the wait', () async {
      AppFont.family = 'Tajawal';
      await AppFont.startWeb(loadFamily: (f, files) => Completer<void>().future, wait: const Duration(milliseconds: 20));
      expect(AppFont.family, 'Tajawal');
    });
  });
}
