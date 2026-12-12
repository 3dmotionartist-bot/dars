/// Launch fixes (test 1c): the cancel box says what will really happen, from the server's cancel_preview()
/// (the same rules as cancel_lesson). It always said «سيُعاد المبلغ إلى رصيدك», but a late cancel (inside the
/// tutor's notice, after the free minutes) gives nothing back and pays the tutor.
library;

/// The result shown before the student confirms. [p] is cancel_preview()'s answer, or null when it could not
/// be read (an older server, no internet): then the box says the refund depends on the tutor's notice.
/// [money] formats an amount in dollars the way the app shows money.
String cancelPreviewText(Map<String, dynamic>? p, {required bool ar, required String Function(num) money}) {
  if (p == null) {
    return ar
        ? 'تعذّر التحقق من الاسترداد الآن. إذا ألغيت خلال مهلة الإلغاء عند المدرس لا يُعاد المبلغ.'
        : "We couldn't check the refund right now. Cancelling inside the tutor's notice period gives no refund.";
  }
  num n(String k) => (p[k] as num?) ?? num.tryParse('${p[k] ?? ''}') ?? 0;
  final hours = n('notice_hours').toInt();
  final mins = n('free_minutes').toInt();
  final byTutor = p['by_tutor'] == true;
  switch ('${p['outcome']}') {
    case 'no_refund':
      return ar
          ? 'لن يُعاد المبلغ (${money(n('paid'))}): الدرس يبدأ خلال أقل من $hours ساعة، وهي مهلة الإلغاء عند هذا المدرس، '
              'ومضى على الحجز أكثر من $mins دقائق. يحصل المدرس على أجر الدرس.'
          : "No refund (${money(n('paid'))}): the lesson starts in less than $hours hours — this tutor's notice period — "
              'and it was booked more than $mins minutes ago. The tutor is paid for the lesson.';
    case 'refund':
      final free = p['free_after_booking'] == true;
      if (byTutor) {
        return ar ? 'سيُعاد كامل المبلغ (${money(n('refund'))}) إلى رصيد الطالب.' : 'The student gets the full ${money(n('refund'))} back to their balance.';
      }
      return ar
          ? 'سيُعاد ${money(n('refund'))} إلى رصيدك في درس${free ? ' (ألغيت خلال أول $mins دقائق من الحجز)' : ''}.'
          : '${money(n('refund'))} goes back to your Dars balance${free ? ' (cancelled within $mins minutes of booking)' : ''}.';
    case 'package':
      final m = n('package_minutes').toInt();
      return ar ? 'تعود $m دقيقة إلى باقتك.' : '$m minutes go back to your package.';
    default: // nothing_paid
      final waiting = n('waiting_transfer');
      final base = ar ? 'لم يُدفع شيء لهذا الدرس بعد، فلا يوجد مبلغ لإعادته.' : 'Nothing has been paid for this lesson yet, so there is nothing to refund.';
      if (waiting <= 0) return base;
      return ar
          ? '$base سيُلغى تحويلك قيد المراجعة (${money(waiting)}).'
          : '$base Your transfer being checked (${money(waiting)}) is cancelled.';
  }
}

/// The confirm button: plain "Cancel lesson", or "Cancel without refund" when nothing comes back for a payment.
bool cancelLosesMoney(Map<String, dynamic>? p) => p != null && p['outcome'] == 'no_refund';

/// The message after cancelling, from the server's answer to cancel_lesson().
String cancelDoneText(Map<String, dynamic>? r, {required bool ar, required String Function(num) money}) {
  final refunded = (r?['refunded'] as num?) ?? 0;
  if (r != null && r['late_cancellation'] == true) return ar ? 'أُلغي الدرس دون استرداد.' : 'Lesson cancelled, no refund.';
  if (refunded > 0) return ar ? 'أُلغي الدرس وأُعيد ${money(refunded)} إلى رصيدك.' : 'Lesson cancelled. ${money(refunded)} is back in your balance.';
  return ar ? 'تم إلغاء الدرس' : 'Lesson cancelled';
}
