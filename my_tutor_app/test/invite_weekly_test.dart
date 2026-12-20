// Features 4 (invite code) and 5 (weekly parent report), 20 Dec 2026.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/screens/shared/weekly_report_screen.dart';
import 'package:my_tutor_app/services/invite_rules.dart';
import 'package:my_tutor_app/services/push_open.dart';

String _src(String path) => File(path).readAsStringSync();

void main() {
  group('4. invite code rules', () {
    test('a typed code is cleaned the same way as on the server', () {
      expect(normalizeInviteCode(' k7m p2-q '), 'K7MP2Q');
      expect(looksLikeInviteCode('k7mp2q'), isTrue);
      expect(looksLikeInviteCode('K7MP2'), isFalse, reason: 'too short');
      expect(looksLikeInviteCode('K7MP0Q'), isFalse, reason: '0 is never in a code (looks like O)');
      expect(looksLikeInviteCode('K7MP1Q'), isFalse, reason: '1 is never in a code (looks like I)');
    });

    test('the discount: 20% of the price, at most the maximum, never more than the price', () {
      expect(inviteDiscount(price: 10, pct: 0.2, capUsd: 2.5), 2);
      expect(inviteDiscount(price: 20, pct: 0.2, capUsd: 2.5), 2.5, reason: 'capped by the admin maximum');
      expect(inviteDiscount(price: 10, pct: 0.2, capUsd: 0), 0, reason: 'no pound rate on the server = no discount');
      expect(inviteDiscount(price: 0, pct: 0.2, capUsd: 5), 0);
      expect(inviteDiscount(price: 1, pct: 0.9, capUsd: 50), 0.9);
      expect(inviteDiscount(price: 7.33, pct: 0.2, capUsd: 50), 1.466);
    });

    test('share text and the answer after typing a code, in both languages', () {
      expect(inviteShareText(code: 'K7MP2Q', ar: false, pct: 0.2), contains('K7MP2Q'));
      expect(inviteShareText(code: 'K7MP2Q', ar: false, pct: 0.2), contains('20% off your first lesson'));
      expect(inviteShareText(code: 'K7MP2Q', ar: true, pct: 0.2, link: 'https://x/app/'), contains('https://x/app/'));
      expect(pctText(0.2), '20%');
      expect(pctText(0.125), '12.5%');
      expect(redeemResultText({'discount': true, 'pct': 0.2}, ar: false), 'Done! You get 20% off your first lesson.');
      expect(redeemResultText({'discount': false, 'reason': 'phone'}, ar: false), contains('this phone already has another Dars account'));
    });

    test('the app shows the code, the field at sign-up and the discount when booking', () {
      final account = _src('lib/screens/shared/account_screen.dart');
      expect(account, contains("Key('invite-friends')"));
      expect(account, contains('app.role == UserRole.student && app.inviteOn'), reason: 'students only, only while Admin has it on');
      expect(account, contains("'https://wa.me/?text="), reason: 'Share opens WhatsApp with the message');
      expect(account, contains('Clipboard.setData'));
      final wizard = _src('lib/screens/onboarding/student_wizard_screen.dart');
      expect(wizard, contains("Key('invite-code-field')"));
      expect(wizard, contains('app.redeemInviteCode(code)'));
      final booking = _src('lib/screens/student/booking_screen.dart');
      expect(booking, contains('_package ? 0.0 : app.inviteDiscountFor(original)'), reason: 'single lessons only, like the server');
      final state = _src('lib/state/app_state.dart');
      expect(state, contains('unawaited(_noteDevice())'), reason: 'the phone id is saved at each sign-in');
      expect(_src('android_src/MainActivity.kt'), contains('"deviceId" ->'));
      expect(_src('lib/services/device_id.dart'), contains("'a:\$a'"));
    });

    test('the old "Invite & earn 10%" text is gone', () {
      final l10n = _src('lib/l10n.dart');
      expect(l10n.contains("'referral_b'"), isFalse);
      expect(l10n.contains('10% of their bookings'), isFalse);
      expect(_src('lib/data/backend.dart'), contains("'referral' => const L('مكافأة دعوة', 'Invite reward')"));
    });
  });

  group('5. weekly parent report', () {
    test('the report notice opens the report', () {
      expect(noticeOpens({'type': 'weekly_report', 'report_id': 'r1'}, tutor: false), NoticeOpen.weeklyReport);
      expect(noticeOpens({'type': 'weekly_report', 'report_id': ''}, tutor: false), NoticeOpen.other);
      expect(noticeOpens({'lesson_id': 'l1'}, tutor: false), NoticeOpen.lesson, reason: 'other notices as before');
      final state = _src('lib/state/app_state.dart');
      expect(state, contains('WeeklyReportScreen(reportId:'));
      expect(state, contains('opens == NoticeOpen.weeklyReport) {'), reason: 'a tapped phone notification opens it too');
    });

    test('words for homework and attendance', () {
      expect(homeworkStatusText('reviewed', ar: false), 'Reviewed by the tutor');
      expect(homeworkStatusText('late', ar: true), 'متأخر');
      expect(homeworkStatusText('waiting', ar: false), 'Not handed in yet');
      expect(attendanceText({'status': 'delivered', 'attended': true}, ar: false), 'Attended');
      expect(attendanceText({'status': 'no_show', 'attended': false}, ar: false), 'Missed');
      expect(attendanceText({'status': 'confirmed'}, ar: false), 'Not confirmed yet');
      expect(attendanceSummary({'lessons_done': 4, 'attended': 3}, ar: false), 'Attended 3 of 4');
      expect(attendanceSummary({'lessons_done': 0}, ar: true), 'لا دروس في آخر 7 أيام');
    });

    test('the switch and the reports row are for parents', () {
      final account = _src('lib/screens/shared/account_screen.dart');
      expect(account, contains("Key('notify-weekly-report')"));
      expect(account, contains("Key('weekly-reports')"));
      expect(account, contains('a.role == UserRole.parent'));
    });

    testWidgets('a child\'s part of the report: lessons, attendance, the tutor\'s note, coming lessons, homework', (tester) async {
      final now = DateTime.now();
      final child = {
        'name': 'Kid One',
        'lessons_done': 2,
        'attended': 1,
        'past': [
          {'status': 'delivered', 'attended': true, 'subject_en': 'Math', 'tutor': 'Lama', 'summary': 'Good work on fractions',
            'starts_at': now.subtract(const Duration(days: 3)).toIso8601String()},
          {'status': 'no_show', 'attended': false, 'subject_en': 'Math', 'starts_at': now.subtract(const Duration(days: 2)).toIso8601String()},
        ],
        'next': [
          {'subject_en': 'Physics', 'tutor': 'Lama', 'starts_at': now.add(const Duration(days: 2)).toIso8601String()},
        ],
        'homework': [
          {'title': 'Fractions sheet', 'status': 'answered'},
          {'title': 'Read chapter 2', 'status': 'late'},
        ],
      };
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ReportChildCard(child: child)))));
      expect(find.text('Kid One'), findsOneWidget);
      expect(find.text('Attended 1 of 2'), findsOneWidget);
      expect(find.text('Attended'), findsOneWidget);
      expect(find.text('Missed'), findsOneWidget);
      expect(find.textContaining('Good work on fractions'), findsOneWidget);
      expect(find.textContaining('Physics'), findsOneWidget);
      expect(find.text('Handed in'), findsOneWidget);
      expect(find.text('Late'), findsOneWidget);
    });
  });
}
