import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/screens/shared/transfer_screens.dart' show PayFromBalanceCard;
import 'package:my_tutor_app/services/pay_from_balance.dart';
import 'package:my_tutor_app/widgets/common.dart' show money, moneyApprox;

void main() {
  group('Round I1b: splitting a waiting payment between the balance and a transfer', () {
    test('enough balance: all of it from the balance', () {
      final s = splitWithBalance(50, 30);
      expect(s.full, isTrue);
      expect(s.fromBalance, 30);
      expect(s.byTransfer, 0);
    });
    test('not enough: the whole balance, the rest by transfer', () {
      final s = splitWithBalance(10, 30);
      expect(s.full, isFalse);
      expect(s.none, isFalse);
      expect(s.fromBalance, 10);
      expect(s.byTransfer, 20);
    });
    test('empty or negative balance: nothing from the balance', () {
      expect(splitWithBalance(0, 30).none, isTrue);
      expect(splitWithBalance(-5, 30).none, isTrue);
      expect(splitWithBalance(-5, 30).byTransfer, 30);
    });
    test('cents never leave a tiny amount to transfer', () {
      final s = splitWithBalance(0.3, 0.1 + 0.2);
      expect(s.full, isTrue);
      expect(s.byTransfer, 0);
    });
  });

  group('Round I1b: the "Pay from my balance" card shows both amounts before the press', () {
    Future<void> pump(WidgetTester t, double bal, double amount, VoidCallback onPay) => t.pumpWidget(MaterialApp(
        home: Scaffold(body: PayFromBalanceCard(balance: bal, split: splitWithBalance(bal, amount), busy: false, onPay: onPay))));

    testWidgets('enough balance: one amount and "Pay from my balance"', (t) async {
      var pressed = 0;
      await pump(t, 50, 30, () => pressed++);
      expect(find.text('Paid from your balance'), findsOneWidget);
      expect(find.text('The rest by transfer'), findsNothing);
      await t.tap(find.byKey(const Key('payFromBalance')));
      expect(pressed, 1);
    });

    testWidgets('not enough: the balance part and the transfer part', (t) async {
      await pump(t, 10, 30, () {});
      expect(find.text('From your balance'), findsOneWidget);
      expect(find.text('The rest by transfer'), findsOneWidget);
      expect(find.text(money(20)), findsOneWidget);
      expect(find.text('Use my balance: ${moneyApprox(10)}'), findsOneWidget); // Build 83: no brackets inside brackets
    });
  });

  group('Round I1b finding 2: the booking uses the switch, not a stale local balance', () {
    test('the server is asked to use the balance whenever the switch is on', () {
      final state = File('lib/state/app_state.dart').readAsStringSync();
      expect(state.contains("'p_use_wallet': balanceUsed > 0"), isFalse);
      expect(state.contains("'p_use_wallet': useWallet"), isTrue);
      expect(state.contains('final useWallet = useBalance ?? balanceUsed > 0;'), isTrue);
      final booking = File('lib/screens/student/booking_screen.dart').readAsStringSync();
      expect(booking.contains('useBalance: _useBalance'), isTrue);
      expect(booking.contains('bool _useBalance = true;'), isTrue, reason: 'the switch starts ON');
      expect(booking.contains('app.refreshWallet()'), isTrue, reason: 'the balance is reloaded when booking opens');
    });
    test('the Complete payment screen offers the balance', () {
      final s = File('lib/screens/shared/transfer_screens.dart').readAsStringSync();
      expect(s.contains('PayFromBalanceCard(balance: app.walletBalance'), isTrue);
      final state = File('lib/state/app_state.dart').readAsStringSync();
      expect(state.contains("_b.rpc('pay_pending_from_wallet', {'p_payment': paymentId})"), isTrue);
    });
  });
}
