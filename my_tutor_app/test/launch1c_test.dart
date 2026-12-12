import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/screens/shared/chat_logic.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart' show BookingTotals;
import 'package:my_tutor_app/screens/student/lessons_screen.dart' show CancelLessonDialog;
import 'package:my_tutor_app/screens/student/tutor_profile_screen.dart' show HourPriceRow;
import 'package:my_tutor_app/services/cancel_rule.dart';
import 'package:my_tutor_app/services/desktop_rules.dart';
import 'package:my_tutor_app/widgets/common.dart';
import 'package:my_tutor_app/widgets/screen_picker.dart';

// Launch fixes: findings of test round 1c (12 Dec 2026, build 68).
Widget _ar(Widget child, {double width = 400}) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(width: width, child: child))),
    );

/// Opens [dialog] from a button and returns what it closed with.
Future<T?> _open<T>(WidgetTester t, Widget dialog, Future<void> Function() act) async {
  T? got;
  await t.pumpWidget(MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
    home: Builder(builder: (c) => TextButton(onPressed: () async => got = await showDialog<T>(context: c, builder: (_) => dialog), child: const Text('open'))),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  await act();
  await t.pumpAndSettle();
  return got;
}

void main() {
  setUp(() {
    Money.sypPerUsd = 150;
    Money.showSyp = true;
    Money.arabic = true;
  });
  tearDown(() => Money.sypPerUsd = 0);

  group('1. the cancel box says what will really happen', () {
    test('late cancel: no refund, and why (it promised the money back)', () {
      final p = {'outcome': 'no_refund', 'refund': 0, 'paid': 12, 'notice_hours': 12, 'free_minutes': 10, 'late': true};
      final s = cancelPreviewText(p, ar: true, money: money);
      expect(s, contains('لن يُعاد المبلغ'));
      expect(s, contains('1,800'));
      expect(s, contains('12 ساعة'));
      expect(s, isNot(contains('سيُعاد')));
      expect(cancelLosesMoney(p), isTrue);
    });
    test('early cancel: the amount that comes back', () {
      final s = cancelPreviewText({'outcome': 'refund', 'refund': 12, 'paid': 12}, ar: true, money: money);
      expect(s, contains('سيُعاد'));
      expect(s, contains('1,800'));
      expect(cancelLosesMoney({'outcome': 'refund'}), isFalse);
    });
    test('just booked, package, not paid, tutor cancelling, unknown', () {
      expect(cancelPreviewText({'outcome': 'refund', 'refund': 12, 'free_after_booking': true, 'free_minutes': 10}, ar: false, money: money),
          contains('within 10 minutes of booking'));
      expect(cancelPreviewText({'outcome': 'package', 'package_minutes': 60}, ar: false, money: money), '60 minutes go back to your package.');
      expect(cancelPreviewText({'outcome': 'nothing_paid', 'waiting_transfer': 12}, ar: false, money: money), contains('transfer being checked'));
      expect(cancelPreviewText({'outcome': 'refund', 'refund': 12, 'by_tutor': true}, ar: false, money: money), contains('The student gets the full'));
      expect(cancelPreviewText(null, ar: true, money: money), contains('تعذّر التحقق'));
    });
    test('the message after cancelling is the real result', () {
      expect(cancelDoneText({'refunded': 0, 'late_cancellation': true}, ar: true, money: money), 'أُلغي الدرس دون استرداد.');
      expect(cancelDoneText({'refunded': 12, 'late_cancellation': false}, ar: false, money: money), contains('1,800'));
    });
    testWidgets('the box waits for the server, then shows "Cancel without refund"', (t) async {
      await t.pumpWidget(_ar(CancelLessonDialog(
        preview: Future.delayed(const Duration(milliseconds: 50), () => {'outcome': 'no_refund', 'paid': 12, 'notice_hours': 12, 'free_minutes': 10}),
        demoText: 'demo',
        onConfirm: () {},
      )));
      expect(t.widget<TextButton>(find.byKey(const Key('cancel-confirm'))).onPressed, isNull, reason: 'no confirming before the answer');
      await t.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('لن يُعاد المبلغ'), findsOneWidget);
      expect(find.text('إلغاء بدون استرداد'), findsOneWidget);
    });
  });

  group('2. Windows screen sharing: pick a screen or window', () {
    test('the chosen source goes into the capture request', () {
      final c = desktopShareConstraints('screen:0:0');
      expect((c['video'] as Map)['deviceId'], {'exact': 'screen:0:0'});
      expect(c['audio'], false);
    });
    test('the first whole screen is chosen first', () {
      const w = ScreenChoice(id: 'w1', name: 'Word', window: true);
      const s = ScreenChoice(id: 's1', name: 'Screen 1', window: false);
      expect(defaultScreenChoice([w, s])?.id, 's1');
      expect(defaultScreenChoice([w])?.id, 'w1');
      expect(defaultScreenChoice([]), isNull);
    });
    testWidgets('the picker lists screens and windows and returns the choice', (t) async {
      final got = await _open<String>(
        t,
        ScreenPickerDialog(load: () async => const [
          ScreenChoice(id: 's1', name: 'Screen 1', window: false),
          ScreenChoice(id: 'w1', name: 'Board.pdf', window: true),
        ]),
        () async {
          expect(find.text('الشاشة كاملة'), findsOneWidget);
          expect(find.text('نافذة'), findsOneWidget);
          await t.tap(find.byKey(const Key('screen-w1')));
          await t.pump();
          await t.tap(find.byKey(const Key('screen-share')));
        },
      );
      expect(got, 'w1');
    });
    testWidgets('nothing to share: says so, Share stays off', (t) async {
      await _open<String>(t, ScreenPickerDialog(load: () async => const []), () async {
        expect(find.byKey(const Key('screen-none')), findsOneWidget);
        expect(t.widget<FilledButton>(find.byKey(const Key('screen-share'))).onPressed, isNull);
      });
    });
  });

  group('3. Windows: closing the window during a lesson', () {
    test('outside a call X hides to the tray; during a call it asks', () {
      expect(closeAction(inCall: false), CloseAction.hideToTray);
      expect(closeAction(inCall: true), CloseAction.askAboutCall);
    });
    test('the tray shows a call in the background', () {
      expect(trayIconFor(0, inCall: true), 'assets/tray/tray_call.ico');
      expect(trayIconFor(5, inCall: true), 'assets/tray/tray_call.ico');
      expect(trayTip(0, ar: false, inCall: true), contains('call in progress'));
      expect(trayIconFor(0), 'assets/tray/tray.ico');
    });
    testWidgets('"Leave the lesson?" — Leave / Keep in the background / Back', (t) async {
      expect(await _open<CallCloseChoice>(t, const LeaveCallDialog(), () => t.tap(find.byKey(const Key('leave-call-leave')))), CallCloseChoice.leave);
      expect(await _open<CallCloseChoice>(t, const LeaveCallDialog(), () => t.tap(find.byKey(const Key('leave-call-keep')))),
          CallCloseChoice.keepInBackground);
      expect(await _open<CallCloseChoice>(t, const LeaveCallDialog(), () => t.tap(find.byKey(const Key('leave-call-cancel')))), CallCloseChoice.cancel);
    });
  });

  group('5. booking: price, from the balance, left to pay', () {
    testWidgets('the balance pays it all: total is the price, 0 left to pay (it showed total 0)', (t) async {
      await t.pumpWidget(_ar(BookingTotals(total: 12, fromBalance: 12)));
      expect(t.widget<Text>(find.byKey(const Key('booking-total'))).data, contains('1,800'));
      expect(t.widget<Text>(find.byKey(const Key('booking-from-balance'))).data, contains('1,800'));
      expect(t.widget<Text>(find.byKey(const Key('booking-left'))).data, startsWith('0'));
      expect(find.textContaining('يُدفع بالكامل من رصيدك'), findsOneWidget);
    });
    testWidgets('part from the balance: what is left', (t) async {
      await t.pumpWidget(_ar(BookingTotals(total: 24, fromBalance: 1 / 3)));
      expect(t.widget<Text>(find.byKey(const Key('booking-left'))).data, contains('3,550'));
    });
    testWidgets('no balance: just the total', (t) async {
      await t.pumpWidget(_ar(BookingTotals(total: 24, fromBalance: 0)));
      expect(find.byKey(const Key('booking-left')), findsNothing);
      expect(t.widget<Text>(find.byKey(const Key('booking-total'))).data, contains('3,600'));
    });
    test('left to pay never goes below 0', () {
      expect(BookingTotals.leftToPay(10, 12), 0);
      expect(BookingTotals.leftToPay(24, 1 / 3), 23.666667);
    });
  });

  group('6. the profile price stays in its card', () {
    testWidgets('at a narrow card the price wraps and nothing overflows', (t) async {
      await t.pumpWidget(_ar(const HourPriceRow(hourly: 16), width: 260));
      expect(t.takeException(), isNull);
      final card = t.getRect(find.byType(HourPriceRow));
      final price = t.getRect(find.byKey(const Key('hour-price')));
      expect(price.left >= card.left - 0.5 && price.right <= card.right + 0.5, isTrue);
    });
  });

  group('7. chat: a failed message sits where it belongs by time', () {
    final t0 = DateTime(2026, 12, 12, 11, 0);
    Message msg(String text, int min, {bool mine = true, int id = 0, bool failed = false, bool sending = false}) =>
        Message(mine: mine, text: text, time: t0.add(Duration(minutes: min)), remoteId: id, failed: failed, sending: sending);
    test('a call that failed offline goes before the newer messages (it stayed under them)', () {
      final list = [msg('a', 0, id: 1), msg('b', 5, id: 2, mine: false), msg('c', 6, id: 3), msg('call', 2, failed: true)];
      expect(placeFailedByTime(list).map((m) => m.text), ['a', 'call', 'b', 'c']);
    });
    test('messages still being sent stay at the end', () {
      final list = [msg('a', 0, id: 1), msg('sending', 9, sending: true), msg('failed', 10, failed: true)];
      expect(placeFailedByTime(list).map((m) => m.text), ['a', 'failed', 'sending']);
    });
    test('nothing failed: the same order', () {
      final list = [msg('a', 0, id: 1), msg('b', 1, id: 2)];
      expect(placeFailedByTime(list).map((m) => m.text), ['a', 'b']);
    });
  });
}
