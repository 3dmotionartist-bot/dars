import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart';
import 'package:my_tutor_app/services/app_font.dart';
import 'package:my_tutor_app/services/debounce.dart';
import 'package:my_tutor_app/services/push_open.dart';
import 'package:my_tutor_app/state/app_state.dart' show walletReloadDelay;
import 'package:my_tutor_app/widgets/adaptive_shell.dart';
import 'package:my_tutor_app/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Batch 3-fix: findings of test round 1 (11 Dec 2026, build 66).
Widget _ar(Widget child) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('B.3 every wallet change reaches the open app', () {
    testWidgets('a burst of wallet rows reloads the balance once, shortly after the last', (t) async {
      var runs = 0;
      final d = Debounced(walletReloadDelay, () => runs++);
      d(); // admin deduction
      await t.pump(const Duration(milliseconds: 200));
      d(); // second deduction a moment later
      await t.pump(const Duration(milliseconds: 200));
      expect(runs, 0);
      await t.pump(walletReloadDelay);
      expect(runs, 1);
      d();
      await t.pump(walletReloadDelay);
      expect(runs, 2, reason: 'a later change (add, deduct or refund) reloads again');
      d();
      d.cancel(); // signed out: nothing runs
      await t.pump(walletReloadDelay * 2);
      expect(runs, 2);
    });
    test('the reload waits well under a second', () {
      expect(walletReloadDelay < const Duration(seconds: 1), isTrue);
    });
  });

  group('E.6 tapping "age change to approve" on the phone', () {
    String? types(String id) => {'41': 'age_change', '42': 'lesson'}[id];
    test('opens the approval sheet', () {
      expect(pushOpenTarget({'open': 'notifications', 'notification_id': '41'}, types), PushOpenTarget.ageApprovals);
    });
    test('other notices still open the notifications list; chats open the chat', () {
      expect(pushOpenTarget({'open': 'notifications', 'notification_id': '42'}, types), PushOpenTarget.notifications);
      expect(pushOpenTarget({'open': 'notifications', 'notification_id': '99'}, types), PushOpenTarget.notifications);
      expect(pushOpenTarget({'open': 'notifications'}, types), PushOpenTarget.notifications, reason: 'older phone code sends no id');
      expect(pushOpenTarget({'open': 'chat', 'conversation_id': 'c1'}, types), PushOpenTarget.chat);
    });
  });

  group('E.11 a new font shows at the next opening', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'dars_app_font': 'tajawal'});
      AppFont.family = 'Tajawal';
      AppFont.previewing = false;
    });
    test('the setting read at start is used for this opening (was: only saved for the one after)', () async {
      await AppFont.fetchNow(() async => 'plex');
      expect(AppFont.family, 'IBMPlexSansArabic');
      expect((await SharedPreferences.getInstance()).getString('dars_app_font'), 'plex');
    });
    test('no answer in time: the saved font now, the late answer kept for next time', () async {
      final late = Completer<Object?>();
      await AppFont.fetchNow(() => late.future, wait: const Duration(milliseconds: 20));
      expect(AppFont.family, 'Tajawal');
      late.complete('plex');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await SharedPreferences.getInstance()).getString('dars_app_font'), 'plex');
      expect(AppFont.family, 'Tajawal', reason: 'the font never changes in the middle of an opening');
    });
    test('no internet: the saved font, no error', () async {
      await AppFont.fetchNow(() async => throw Exception('offline'));
      expect(AppFont.family, 'Tajawal');
    });
    test('a web "?font=" preview is not replaced', () async {
      await AppFont.load(query: {'font': 'plex'});
      await AppFont.fetchNow(() async => 'tajawal');
      expect(AppFont.family, 'IBMPlexSansArabic');
      AppFont.previewing = false;
    });
    test('the start waits at most 1.5 seconds', () {
      expect(AppFont.startWait, const Duration(milliseconds: 1500));
    });
  });

  group('E.12 no cut-offs at 360 px', () {
    test('bottom-bar labels: 11 with 5 tabs on a 360 px phone, 12 on wider screens', () {
      expect(navLabelSize(360, 5), 11);
      expect(navLabelSize(412, 5), 12);
      expect(navLabelSize(360, 4), 12);
    });
    testWidgets('a long subject name takes two lines in a 360 px tile, nothing overflows', (t) async {
      final english = MockData.subjects.firstWhere((s) => s.id == 'english');
      const w = (360 - 40 - 3 * 8) / 4; // page padding 20 + 20, three gaps of 8
      await t.pumpWidget(_ar(SizedBox(width: w, height: w / subjectTileAspect, child: SubjectTile(english, onTap: () {}))));
      final text = t.widget<Text>(find.byKey(const Key('subject-name')));
      expect(text.maxLines, 2);
      expect(t.takeException(), isNull);
    });
    testWidgets('the 30-minute price fits its box (shrinks, never touches the edge)', (t) async {
      await t.pumpWidget(_ar(SizedBox(width: 90, child: bookingOption(selected: true, onTap: () {}, top: '30 د', bottom: '12,500 ل.س'))));
      expect(t.takeException(), isNull);
      final box = t.getRect(find.descendant(of: find.byType(InkWell), matching: find.byType(Container)).first);
      final price = t.getRect(find.byKey(const Key('option-price')));
      expect(price.left >= box.left + 6 && price.right <= box.right - 6, isTrue);
    });
  });
}
