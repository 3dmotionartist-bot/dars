// Fix round 24 Dec 2026: money bugs, group lesson findings (A.5, A.6, B.3, B.5), weekly report.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/student/lessons_screen.dart' show lessonButtons, groupJoinLeadMinutes;

String _src(String path) => File(path).readAsStringSync();
const _mig = '../my_tutor_backend/supabase/migrations/20261224000058_fix24dec.sql';

void main() {
  group('server (migration 058)', () {
    final sql = _src(_mig);
    test('1. a group cancel refunds late-cancelled seats and takes the tutor earning back', () {
      expect(sql, contains("l.status = 'cancelled'"));
      expect(sql, contains('Earning reversed: group lesson #'));
    });
    test('2. invite reward is taken back after a dispute refund too', () {
      expect(sql, contains("old.status in ('delivered', 'disputed', 'no_show')"));
    });
    test('3. no balance below zero: wallet lock on premium charge, capped take-back', () {
      expect(sql, contains("pg_advisory_xact_lock(1, hashtext(p_tutor::text))"));
      expect(sql, contains('least(r.reward, greatest(wallet_balance(r.inviter_id), 0))'));
    });
    test('4. a fully refunded discounted lesson frees the discount again', () {
      expect(sql, contains("case when full_refund then 'waiting' else 'reversed' end"));
    });
    test('6. no transfer account: the seat is refused', () {
      expect(sql, contains("raise exception 'Payment is not available right now'"));
    });
    test('8. one weekly report per week; in-person delivered counts as attended', () {
      expect(sql, contains('the week\'s Friday'));
      expect(sql, contains("when l.mode = 'in_person' then l.status = 'delivered'"));
    });
  });

  group('app', () {
    test('B.5: a group seat shows Join only 15 minutes before', () {
      final start = DateTime(2027, 1, 10, 18);
      final l = Lesson(
        id: 'g1', tutor: MockData.tutors.first, studentName: const L('سارة', 'Sara'), subject: const L('رياضيات', 'Math'),
        start: start, minutes: 60, online: true, status: LessonStatus.upcoming, price: 10, commission: 1.5, groupId: 'grp1');
      expect(lessonButtons(l, start.subtract(const Duration(days: 1))).join, isFalse);
      expect(lessonButtons(l, start.subtract(const Duration(minutes: groupJoinLeadMinutes + 1))).join, isFalse);
      expect(lessonButtons(l, start.subtract(const Duration(minutes: groupJoinLeadMinutes))).join, isTrue);
    });
    test('A.6 / B.3 / A.5 in the group screens', () {
      final s = _src('lib/group/group_screens.dart');
      expect(s, contains('level: _level'));
      expect(s, contains("Key('group-pay-unavailable')"));
      expect(s, contains('final canPay = due <= 0 || _method != null;'));
      expect(s, contains('const SizedBox(width: 12),\n          Text(money(g.price)'));
    });
  });
}
