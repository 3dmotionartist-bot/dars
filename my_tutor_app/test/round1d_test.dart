import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/config.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart' show BookingBarAmount;

Widget _ar(Widget child) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('Test 1d: booking bottom bar', () {
    testWidgets('label is «المتبقي للدفع», not «الإجمالي»', (t) async {
      await t.pumpWidget(_ar(const BookingBarAmount(total: 24, fromBalance: 4)));
      expect(find.text('المتبقي للدفع'), findsOneWidget);
      expect(find.text('الإجمالي'), findsNothing);
    });
    testWidgets('amount is what is left after the balance, never below 0', (t) async {
      await t.pumpWidget(_ar(const BookingBarAmount(total: 24, fromBalance: 4)));
      final left = t.widget<Text>(find.byKey(const Key('bar-left'))).data!;
      await t.pumpWidget(_ar(const BookingBarAmount(total: 20, fromBalance: 0)));
      expect(t.widget<Text>(find.byKey(const Key('bar-left'))).data, left);
      await t.pumpWidget(_ar(const BookingBarAmount(total: 12, fromBalance: 12)));
      final zero = t.widget<Text>(find.byKey(const Key('bar-left'))).data!;
      await t.pumpWidget(_ar(const BookingBarAmount(total: 0, fromBalance: 0)));
      expect(t.widget<Text>(find.byKey(const Key('bar-left'))).data, zero);
    });
  });

  group('Test 1d: version with build number', () {
    test('shows "1.0.0 (69)" for build 69', () => expect(DarsConfig.versionText(69), '1.0.0 (69)'));
    test('local build (0) shows just 1.0.0', () => expect(DarsConfig.versionText(0), '1.0.0'));
  });
}
