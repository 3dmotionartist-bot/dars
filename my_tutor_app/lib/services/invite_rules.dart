// Feature 4 (20 Dec 2026): the invite code, and feature 5: the weekly parent report.
// Pure rules (no Flutter, no network) so they can be tested anywhere (test/invite_weekly_test.dart).

/// The code as the server keeps it: capitals and digits only ("k7m p2q" → "K7MP2Q").
String normalizeInviteCode(String typed) => typed.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Six letters/digits with no look-alikes (no 0, O, 1, I), the server's own shape.
bool looksLikeInviteCode(String typed) => RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(normalizeInviteCode(typed));

/// The same discount the server takes off the first lesson: pct of the price, at most capUsd (the admin's
/// maximum in pounds, already turned into dollars by the server), never more than the price. Kept to the
/// millionth of a dollar like the wallet.
double inviteDiscount({required double price, required double pct, required double capUsd}) {
  if (price <= 0 || pct <= 0 || capUsd <= 0) return 0;
  var d = price * pct;
  if (d > capUsd) d = capUsd;
  if (d > price) d = price;
  return (d * 1e6).round() / 1e6;
}

/// "20%" from 0.2.
String pctText(num pct) {
  final p = pct * 100;
  return '${p == p.roundToDouble() ? p.round() : p.toStringAsFixed(1)}%';
}

/// The message the student shares with a friend (WhatsApp or copy).
String inviteShareText({required String code, required bool ar, required num pct, String link = ''}) {
  final p = pctText(pct);
  final tail = link.isEmpty ? '' : (ar ? '\nحمّل التطبيق: $link' : '\nGet the app: $link');
  return ar
      ? 'جرّب درس لتجد مدرّساً خاصاً. اكتب رمز الدعوة $code عند إنشاء حسابك لتحصل على خصم $p على درسك الأول.$tail'
      : 'Try Dars to find a private tutor. Type the invite code $code when you create your account to get $p off your first lesson.$tail';
}

/// What redeem_invite_code answered, in words for the friend.
String redeemResultText(Map<String, dynamic> r, {required bool ar}) {
  if (r['discount'] == true) {
    final p = pctText((r['pct'] as num?) ?? 0.2);
    return ar ? 'تم! ستحصل على خصم $p على درسك الأول.' : 'Done! You get $p off your first lesson.';
  }
  return ar
      ? 'حُفظ الرمز، لكن هذا الهاتف عليه حساب آخر في درس، لذلك لا يُطبَّق خصم الدعوة.'
      : 'The code is saved, but this phone already has another Dars account, so the invite discount does not apply.';
}

// ───────────────────────────────────────────── weekly parent report

/// One homework line's status in words.
String homeworkStatusText(String status, {required bool ar}) => switch (status) {
      'reviewed' => ar ? 'راجعه المعلّم' : 'Reviewed by the tutor',
      'answered' => ar ? 'تم التسليم' : 'Handed in',
      'late' => ar ? 'متأخر' : 'Late',
      _ => ar ? 'لم يُسلَّم بعد' : 'Not handed in yet',
    };

/// One lesson of the last 7 days: attended / missed / not yet known.
String attendanceText(Map<String, dynamic> lesson, {required bool ar}) {
  final st = '${lesson['status'] ?? ''}';
  if (st == 'confirmed' && lesson['attended'] == null) return ar ? 'بانتظار التأكيد' : 'Not confirmed yet';
  if (lesson['attended'] == true) return ar ? 'حضر' : 'Attended';
  return ar ? 'لم يحضر' : 'Missed';
}

/// "Attended 3 of 4 lessons" for one child.
String attendanceSummary(Map<String, dynamic> child, {required bool ar}) {
  final done = (child['lessons_done'] as num?)?.toInt() ?? 0;
  final att = (child['attended'] as num?)?.toInt() ?? 0;
  if (done == 0) return ar ? 'لا دروس في آخر 7 أيام' : 'No lessons in the last 7 days';
  return ar ? 'حضر $att من $done' : 'Attended $att of $done';
}

/// The report's children, safely read from the server's JSON.
List<Map<String, dynamic>> reportChildren(Map<String, dynamic> report) =>
    [for (final c in (report['children'] as List? ?? const [])) if (c is Map) Map<String, dynamic>.from(c)];

List<Map<String, dynamic>> reportList(Map<String, dynamic> child, String key) =>
    [for (final x in (child[key] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
