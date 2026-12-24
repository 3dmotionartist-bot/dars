import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/backend.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/screens/shared/wallet_screen.dart' show WalletTxRow;
import 'package:my_tutor_app/premium/premium_logic.dart';
import 'package:my_tutor_app/premium/premium_screen.dart';
import 'package:my_tutor_app/widgets/common.dart';

// Feature 9 (22 Dec 2026): the premium tutor plan, built switched off.
void main() {
  final now = DateTime(2027, 1, 10, 12);

  Map<String, dynamic> server({String status = 'none', bool premium = false, bool autoRenew = false, double balance = 42,
          bool chargesOn = true, bool canJoin = true, String? end, String? grace, Map<String, dynamic>? stats}) =>
      {
        'enabled': true,
        'charges_on': chargesOn,
        'can_join': canJoin,
        'price_usd': 5,
        'period_days': 30,
        'grace_days': 3,
        'balance_usd': balance,
        'extras': {'badge': true, 'search_lift': true, 'lift_min_rating': 4.5, 'lift_min_reviews': 3, 'item_limit': 1000, 'ai_access': true, 'ai_extra_daily': 10, 'commission': null},
        'premium': premium,
        'status': status,
        'auto_renew': autoRenew,
        'period_end': end,
        'grace_until': grace,
        'granted': false,
        'stats': stats,
        'charges': [
          {'id': 1, 'amount': 5, 'at': '2027-01-01T09:00:00Z', 'period_end': '2027-01-31T09:00:00Z', 'refunded': false},
        ],
      };

  group('Feature 9: the plain logic', () {
    test('off, an old server, or an error: nothing shown', () {
      expect(const PremiumInfo().enabled, isFalse);
      expect(PremiumInfo.fromJson({'enabled': false}).enabled, isFalse);
      expect(PremiumInfo.fromJson(null).enabled, isFalse);
      expect(PremiumInfo.fromJson('oops').action, PremiumAction.none);
    });

    test('the server\'s answer is read in full', () {
      final i = PremiumInfo.fromJson(server(status: 'active', premium: true, autoRenew: true, end: '2027-02-09T09:00:00Z',
          stats: {'views_30d': 12, 'bookings_30d': 4, 'students_30d': 3}));
      expect([i.enabled, i.chargesOn, i.canJoin, i.priceUsd, i.periodDays, i.graceDays, i.balanceUsd], [true, true, true, 5.0, 30, 3, 42.0]);
      expect([i.premium, i.status, i.autoRenew, i.views30d, i.bookings30d, i.students30d], [true, 'active', true, 12, 4, 3]);
      expect(i.periodEnd, DateTime.utc(2027, 2, 9, 9).toLocal());
      expect([i.extras.searchLift, i.extras.itemLimit, i.extras.aiAccess, i.extras.aiExtraDaily, i.extras.commission], [true, 1000, true, 10, null]);
      expect(i.charges.single.amount, 5);
      expect(PremiumExtras.fromJson({'commission': 0}).commission, isNull, reason: '0 = no change');
      expect(PremiumExtras.fromJson({'commission': 0.1}).commission, 0.1);
    });

    test('one main action for each state', () {
      expect(PremiumInfo.fromJson(server()).action, PremiumAction.join);
      expect(PremiumInfo.fromJson(server(status: 'expired')).action, PremiumAction.join);
      expect(PremiumInfo.fromJson(server(status: 'active', premium: true, autoRenew: true)).action, PremiumAction.stop);
      expect(PremiumInfo.fromJson(server(status: 'active', premium: true)).action, PremiumAction.resume);
      expect(PremiumInfo.fromJson(server(status: 'grace', premium: true, autoRenew: true)).action, PremiumAction.renewNow);
      expect(PremiumInfo.fromJson(server()).chargesNow, isTrue);
      expect(PremiumInfo.fromJson(server(status: 'active', premium: true)).chargesNow, isFalse, reason: 'switching renewal back on takes nothing now');
    });

    test('why the main action can\'t be done now', () {
      expect(PremiumInfo.fromJson(server()).blocked(ar: false), isNull);
      expect(PremiumInfo.fromJson(server(balance: 4.99)).blocked(ar: false), contains('not enough'));
      expect(PremiumInfo.fromJson(server(chargesOn: false)).blocked(ar: false), contains('paused'), reason: 'Admin paused wallet charges');
      expect(PremiumInfo.fromJson(server(canJoin: false)).blocked(ar: true), contains('المقبولين'));
      expect(PremiumInfo.fromJson(server(status: 'active', premium: true, balance: 0)).blocked(ar: false), isNull,
          reason: 'resuming renewal needs no balance now');
      expect(PremiumInfo.fromJson(server(status: 'active', premium: true, autoRenew: true, chargesOn: false)).blocked(ar: false), isNull,
          reason: 'stopping renewal always works');
    });

    test('the renewal date the tutor sees before saying yes', () {
      expect(PremiumInfo.fromJson(server()).nextRenewal(now), now.add(const Duration(days: 30)));
      final r = PremiumInfo.fromJson(server(status: 'active', premium: true, end: '2027-01-20T12:00:00Z'));
      expect(r.nextRenewal(now), DateTime.utc(2027, 1, 20, 12).toLocal());
      final g = PremiumInfo.fromJson(server(status: 'grace', premium: true, autoRenew: true, end: now.subtract(const Duration(days: 1)).toUtc().toIso8601String()));
      expect(g.nextRenewal(now), now.subtract(const Duration(days: 1)).add(const Duration(days: 30)), reason: 'grace: the month goes on from where it ended');
    });

    test('the badge list', () {
      expect(PremiumBadges.parse(['a', 'b', null, 3]), ['a', 'b', '3']);
      expect(PremiumBadges.parse('x'), isEmpty);
      expect(PremiumBadges.set(['a', 'b']), isTrue);
      expect(PremiumBadges.set(['b', 'a']), isFalse, reason: 'same tutors: no rebuild');
      expect(PremiumBadges.has('a'), isTrue);
      expect(PremiumBadges.set(const []), isTrue);
      expect(PremiumBadges.has('a'), isFalse);
    });

    test('the wallet names a charge and a refund', () {
      expect(Backend.txFromRow({'kind': 'premium', 'amount': -5, 'created_at': '2027-01-01T00:00:00Z'}).title.en, 'Premium plan');
      expect(Backend.txFromRow({'kind': 'premium', 'amount': 5, 'created_at': '2027-01-01T00:00:00Z'}).title.ar, 'استرداد الاشتراك المميز');
    });
  });

  group('Feature 9: the screens', () {
    setUp(() => PremiumBadges.set(const []));

    testWidgets('the badge shows on the search card only for a premium tutor', (tester) async {
      final t = MockData.tutors.first;
      Widget card() => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: TutorCard(tutor: t, onTap: () {}))));
      await tester.pumpWidget(card());
      expect(find.byKey(const Key('premium-badge')), findsNothing);
      PremiumBadges.set([t.id]);
      await tester.pumpWidget(card());
      await tester.pump();
      expect(find.byKey(const Key('premium-badge')), findsOneWidget);
      expect(find.text('Premium'), findsOneWidget);
    });

    testWidgets('the plan off: the screen says it is not available', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: PremiumPlanScreen(initial: PremiumInfo())));
      expect(find.byKey(const Key('premium-off')), findsOneWidget);
    });

    testWidgets('join: the price and renewal date are shown before anything is taken', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: PremiumPlanScreen(initial: PremiumInfo.fromJson(server()))));
      expect(find.textContaining('every 30 days'), findsOneWidget);
      expect(find.text('A small lift in search'), findsOneWidget);
      expect(find.textContaining('Up to 1000'), findsOneWidget);
      await tester.tap(find.byKey(const Key('premium-main')));
      await tester.pumpAndSettle();
      expect(find.textContaining('taken from your Dars balance now'), findsOneWidget);
      expect(find.byKey(const Key('premium-confirm-date')), findsOneWidget);
      expect(find.textContaining('stop renewal any time'), findsOneWidget);
      await tester.tap(find.byKey(const Key('premium-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Your premium plan is on'), findsOneWidget);
      expect(find.text('Stop renewal'), findsOneWidget);
      expect(find.byKey(const Key('premium-views')), findsOneWidget, reason: 'the numbers of the last 30 days');
    });

    testWidgets('a short balance: no button to pay, a way to top up', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: PremiumPlanScreen(initial: PremiumInfo.fromJson(server(balance: 2)))));
      expect(find.byKey(const Key('premium-blocked')), findsOneWidget);
      expect(find.byKey(const Key('premium-top-up')), findsOneWidget);
      await tester.tap(find.byKey(const Key('premium-main')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('premium-confirm')), findsNothing);
    });

    testWidgets('charges paused by Dars: the tutor is told, nothing can be paid', (tester) async {
      await tester.pumpWidget(MaterialApp(home: PremiumPlanScreen(initial: PremiumInfo.fromJson(server(chargesOn: false)))));
      expect(find.textContaining('paused'), findsOneWidget);
      expect(find.byKey(const Key('premium-top-up')), findsNothing);
    });

    testWidgets('stop renewal: asked first, the paid days stay', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final end = DateTime.now().add(const Duration(days: 12));
      await tester.pumpWidget(MaterialApp(
          home: PremiumPlanScreen(
              initial: PremiumInfo.fromJson(server(status: 'active', premium: true, autoRenew: true, end: end.toUtc().toIso8601String(),
                  stats: {'views_30d': 3, 'bookings_30d': 1, 'students_30d': 1})))));
      expect(find.textContaining('Renews on ${premiumDate(end)}'), findsOneWidget);
      await tester.tap(find.byKey(const Key('premium-main')));
      await tester.pumpAndSettle();
      expect(find.textContaining('stays until ${premiumDate(end)}'), findsOneWidget);
      await tester.tap(find.byKey(const Key('premium-stop-confirm')));
      await tester.pumpAndSettle();
      expect(find.textContaining('won\'t renew'), findsOneWidget);
      expect(find.text('Switch renewal on'), findsOneWidget);
    });

    testWidgets('grace days: top up or end the plan', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final until = DateTime.now().add(const Duration(days: 2));
      await tester.pumpWidget(MaterialApp(
          home: PremiumPlanScreen(
              initial: PremiumInfo.fromJson(server(status: 'grace', premium: true, autoRenew: true, balance: 1,
                  end: DateTime.now().subtract(const Duration(days: 1)).toUtc().toIso8601String(), grace: until.toUtc().toIso8601String())))));
      expect(find.text('Top up to keep your plan'), findsOneWidget);
      expect(find.textContaining(premiumDate(until)), findsOneWidget);
      expect(find.byKey(const Key('premium-top-up')), findsOneWidget);
      expect(find.byKey(const Key('premium-grace-stop')), findsOneWidget);
    });

    testWidgets('Arabic', (tester) async {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          home: PremiumPlanScreen(initial: PremiumInfo.fromJson(server()))));
      expect(find.text('الاشتراك المميز'), findsOneWidget);
      expect(find.text('شغّل الاشتراك المميز'), findsOneWidget);
    });
  });

  group('24 Dec: notes from the premium plan test', () {
    test('note 5: a card takes the fresher rating and numbers, keeping my level\'s price', () {
      final old = MockData.tutors.first;
      final listed = Backend.tutorFromRow({'id': old.id, 'full_name': 'A', 'hourly_price': 10, 'rating_avg': 3.3, 'rating_count': 3, 'students': 0, 'level_price': 12.5});
      final fresh = Backend.tutorFromRow({'id': old.id, 'full_name': 'A', 'hourly_price': 10, 'rating_avg': 3.4, 'rating_count': 4, 'students': 3});
      final t = listed.withNumbersFrom(fresh);
      expect([t.rating, t.reviewCount, t.students], [3.4, 4, 3]);
      expect(t.levelPrice, 12.5, reason: 'the price at my level stays');
      expect(t.priceForMe, listed.priceForMe);
    });

    testWidgets('note 2: wallet charges off: the plan screen says renewal is paused, not "Renews on"', (tester) async {
      final end = DateTime.now().add(const Duration(days: 20));
      await tester.pumpWidget(MaterialApp(
          home: PremiumPlanScreen(initial: PremiumInfo.fromJson(server(status: 'active', premium: true, autoRenew: true, chargesOn: false, end: end.toUtc().toIso8601String())))));
      expect(find.textContaining('Renewal is paused by Dars'), findsOneWidget);
      expect(find.textContaining('Renews on'), findsNothing);
    });

    testWidgets('note 1: a premium charge and its refund read as such in the balance history', (tester) async {
      final charge = Backend.txFromRow({'kind': 'premium', 'amount': -5, 'created_at': '2027-01-02T09:00:00Z'});
      final refund = Backend.txFromRow({'kind': 'premium', 'amount': 5, 'created_at': '2027-01-03T09:00:00Z'});
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [WalletTxRow(charge), WalletTxRow(refund)]))));
      expect(find.text('Premium plan'), findsOneWidget);
      expect(find.text('Premium plan refund'), findsOneWidget);
      expect(find.text('-\$5'), findsOneWidget);
      expect(find.text('+\$5'), findsOneWidget);
    });

    test('wiring: Earnings lists the balance history; search pulls to refresh and freshens a card; own profile loads its numbers', () {
      final earn = File('lib/screens/tutor/tutor_dashboard_screen.dart').readAsStringSync();
      expect(earn, contains("SectionTitle(context.isAr ? 'سجل الرصيد' : 'Balance history')"));
      expect(earn, contains('for (final tx in app.transactions) WalletTxRow(tx)'));
      final list = File('lib/screens/student/tutor_list_screen.dart').readAsStringSync();
      expect(list, contains('onRefresh: _pullRefresh'));
      expect(list, contains('await app.loadPremium();'));
      expect(list, contains('_freshen(t.id);'));
      final prof = File('lib/screens/student/tutor_profile_screen.dart').readAsStringSync();
      expect(prof, contains('_full = widget.tutor.withNumbersFrom(t)'));
    });
  });
}
