// Build 83 full app test: the screen findings (lesson buttons, no-show, tutor cancel, summaries, packages,
// texts, dead links, dashboard month, small remarks).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/backend.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/shared/transfer_screens.dart' show paidFromBalanceText;
import 'package:my_tutor_app/screens/student/booking_screen.dart' show bookingPaidText, bookingTopUpText;
import 'package:my_tutor_app/screens/student/lessons_screen.dart' show lessonButtons, cancelReasonOf, lessonLinkUri, noShowAfterMinutes;
import 'package:my_tutor_app/screens/student/tutor_profile_screen.dart' show tutorShareText;
import 'package:my_tutor_app/screens/tutor/tutor_dashboard_screen.dart' show monthEarnings;
import 'package:my_tutor_app/screens/tutor/tutor_lessons_screen.dart' show noShowConfirmText, noShowRefusedText, tutorCancelText;
import 'package:my_tutor_app/widgets/after_lesson_prompt.dart' show lessonsToSummarize;
import 'package:my_tutor_app/widgets/common.dart';

Lesson _l(String id, DateTime start,
        {LessonStatus status = LessonStatus.upcoming,
        bool awaiting = false,
        double price = 10,
        double commission = 1.5,
        String state = '',
        String summary = '',
        String? link,
        String reason = ''}) =>
    Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: 60,
      online: true,
      status: status,
      price: price,
      commission: commission,
      awaitingTutor: awaiting,
      state: state,
      summary: summary,
      link: link,
      cancelReason: reason,
    );

String _src(String p) => File(p).readAsStringSync();

void main() {
  final start = DateTime(2026, 12, 18, 16, 0);

  group('3. lesson buttons follow the lesson time', () {
    test('days before: Join, Reschedule, Cancel; no Mark delivered or No-show', () {
      final b = lessonButtons(_l('a', start), start.subtract(const Duration(days: 2)));
      expect([b.join, b.reschedule, b.cancel, b.delivered, b.noShow], [true, true, true, false, false]);
    });

    test('once started: still Join, no Reschedule or Cancel; No-show only after 15 minutes', () {
      var b = lessonButtons(_l('a', start), start.add(const Duration(minutes: 1)));
      expect([b.join, b.reschedule, b.cancel, b.delivered, b.noShow], [true, false, false, false, false],
          reason: 'build 107 (17): Mark delivered only once most of the lesson time has passed');
      b = lessonButtons(_l('a', start), start.add(const Duration(minutes: noShowAfterMinutes - 1)));
      expect(b.noShow, isFalse);
      b = lessonButtons(_l('a', start), start.add(const Duration(minutes: noShowAfterMinutes)));
      expect(b.noShow, isTrue);
      expect(noShowAfterMinutes, 15);
    });

    test('an old lesson: no Join, Reschedule or Cancel; Mark delivered / No-show stay until used', () {
      final b = lessonButtons(_l('a', start), start.add(const Duration(hours: 3)));
      expect([b.join, b.reschedule, b.cancel, b.delivered, b.noShow], [false, false, false, true, true]);
    });

    test('a request waiting for the tutor: cancel before the start only, nothing else', () {
      var b = lessonButtons(_l('r', start, awaiting: true), start.subtract(const Duration(hours: 1)));
      expect([b.join, b.reschedule, b.cancel, b.delivered, b.noShow], [false, false, true, false, false]);
      b = lessonButtons(_l('r', start, awaiting: true), start.add(const Duration(minutes: 30)));
      expect([b.cancel, b.delivered, b.noShow], [false, false, false]);
    });

    test('a booking waiting for payment can be paid only before its time; delivered / cancelled show none', () {
      expect(lessonButtons(_l('p', start, status: LessonStatus.pending), start.subtract(const Duration(hours: 1))).pay, isTrue);
      expect(lessonButtons(_l('p', start, status: LessonStatus.pending), start.add(const Duration(minutes: 1))).pay, isFalse);
      for (final s in [LessonStatus.delivered, LessonStatus.cancelled]) {
        final b = lessonButtons(_l('x', start, status: s), start.add(const Duration(minutes: 30)));
        expect([b.join, b.reschedule, b.cancel, b.delivered, b.noShow, b.pay], everyElement(isFalse));
      }
    });

    test('the student and tutor screens use it', () {
      final student = _src('lib/screens/student/lessons_screen.dart');
      expect(student, contains('if (b.reschedule && l.groupId.isEmpty) btn(context.tr(\'reschedule\')')); // 21 Dec: a group seat is not moved
      expect(student, contains('if (b.cancel) btn(context.tr(\'cancel_lesson\')'));
      expect(student, contains('if (b.join)'));
      final tutor = _src('lib/screens/tutor/tutor_lessons_screen.dart');
      expect(tutor, contains('if (b.delivered)'));
      expect(tutor, contains('if (b.noShow)'));
      expect(tutor, contains('lessonButtons(l, now).join'));
    });
  });

  group('1, 2. no-show asks first and shows a refusal; the tutor can cancel with a reason', () {
    test('the question and the refusal texts', () {
      expect(noShowConfirmText(false), contains("The student will lose this lesson's money"));
      expect(noShowConfirmText(false), contains('at least 2 minutes during the lesson time, it will be refused'));
      expect(noShowConfirmText(true), contains('هل أنت متأكد؟'));
      expect(noShowRefusedText('The student joined this lesson (12 minutes)', true), contains('دخل الطالب هذا الدرس'));
      expect(noShowRefusedText('Something else', false), 'Something else');
    });

    test('the tutor cancel says full refund and that it counts in the record', () {
      expect(tutorCancelText(false), contains('full refund'));
      expect(tutorCancelText(false), contains('counts in your record'));
      expect(tutorCancelText(true), contains('كاملاً'));
    });

    test('app_state: no-show returns the refusal, the tutor cancel sends the reason', () {
      final app = _src('lib/state/app_state.dart');
      expect(app, contains('Future<String?> reportStudentNoShow(Lesson l)'));
      expect(app, contains("Future<bool> tutorCancelLesson(Lesson l, String reason)"));
      expect(app, contains("'p_reason': reason.trim()"));
      final tutor = _src('lib/screens/tutor/tutor_lessons_screen.dart');
      expect(tutor, contains("Key('no-show-confirm')"));
      expect(tutor, contains("Key('no-show-refused')"));
      expect(tutor, contains('app.tutorCancelLesson(l, reason.text)'));
    });
  });

  group('8, 9. the student sees the decline reason and the lesson link', () {
    test('the reason is read from the lesson row and shown only on a cancelled lesson', () {
      final l = Backend.lessonFromRow({
        'id': 'x1',
        'starts_at': '2026-12-18T13:00:00Z',
        'duration_min': 60,
        'status': 'cancelled',
        'price': 10,
        'cancel_reason': '  I am ill that day ',
      }, tutor: MockData.tutors.first, studentName: const L('أنت', 'You'));
      expect(l.cancelReason, 'I am ill that day');
      expect(cancelReasonOf(l), 'I am ill that day');
      expect(cancelReasonOf(_l('y', start, reason: 'old')), '', reason: 'a confirmed lesson shows no reason');
    });

    test('only an http(s) link opens', () {
      expect(lessonLinkUri(_l('a', start, link: 'https://zoom.us/j/123'))?.host, 'zoom.us');
      expect(lessonLinkUri(_l('a', start, link: 'zoom.us/j/123')), isNull);
      expect(lessonLinkUri(_l('a', start, link: 'javascript:alert(1)')), isNull);
      expect(lessonLinkUri(_l('a', start)), isNull);
    });

    test('no made-up addresses are left', () {
      expect(_src('lib/screens/tutor/tutor_lessons_screen.dart'), isNot(contains('meet.dars.app')));
      expect(_src('lib/screens/shared/account_screen.dart'), isNot(contains('MOH2026')));
      expect(_src('lib/screens/student/tutor_profile_screen.dart'), isNot(contains('dars.app/t/')));
    });

    test('"Copy" puts the tutor\'s details as text', () {
      final t = MockData.tutors.first;
      expect(tutorShareText(t, false), contains(t.name.en));
      expect(tutorShareText(t, false), contains('per hour'));
      expect(tutorShareText(t, true), contains(t.name.ar));
      expect(tutorShareText(t, false), isNot(contains('http')));
    });
  });

  group('4. lesson summaries: one card, each with its date', () {
    test('all lessons waiting for a summary, newest first', () {
      final now = DateTime(2026, 12, 18, 20, 0);
      final list = lessonsToSummarize([
        _l('old', DateTime(2026, 12, 16, 10), status: LessonStatus.delivered),
        _l('new', DateTime(2026, 12, 18, 15)),
        _l('done', DateTime(2026, 12, 18, 12), status: LessonStatus.delivered, summary: 'We did fractions'),
        _l('ahead', DateTime(2026, 12, 19, 10)),
        _l('put-off', DateTime(2026, 12, 17, 10), status: LessonStatus.delivered),
      ], now, later: {'put-off': now.subtract(const Duration(hours: 2))});
      expect(list.map((l) => l.id), ['new', 'old']);
    });

    test('the tutor side is a card in the page, not boxes over the screen', () {
      final src = _src('lib/widgets/after_lesson_prompt.dart');
      expect(src, isNot(contains('_askSummary')));
      expect(src, contains('dayOf(context, l.start)'));
    });
  });

  group('5. progress on Accept / Decline / Save / switches', () {
    test('BusyButton and BusySwitch are used', () {
      expect(_src('lib/screens/student/lessons_screen.dart'), contains("BusyButton(\n              key: Key('accept-booking-"));
      expect(_src('lib/screens/tutor/tutor_requests_screen.dart'), contains('BusySwitch('));
      expect(_src('lib/screens/tutor/tutor_requests_screen.dart'), contains('BusyButton.outlined('));
      expect(_src('lib/screens/tutor/tutor_dashboard_screen.dart'), contains("BusySwitch(value: app.tutorAvailable, busy: app.isBusy('available')"));
      expect(_src('lib/screens/tutor/tutor_dashboard_screen.dart'), contains("app.isBusy('dnd')"));
      final settings = _src('lib/screens/tutor/tutor_settings_screen.dart');
      expect(settings, contains("BusyButton.filled(\n            key: const Key('trial-save')"));
      expect(settings, contains("busy: app.isBusy('startStep')"));
      expect(settings, contains("busy: app.isBusy('packages')"));
    });
  });

  group('6. packages: the subject, and no "waits for the tutor"', () {
    HoursPackage pkg(Tutor t, String subject) =>
        HoursPackage(id: 'P1', tutor: t, totalHours: 4, usedHours: 0, discount: 5, active: true, price: 40, subjectId: subject);

    test("a lesson from a package uses the package's subject, else the tutor's first", () {
      final two = MockData.tutors.firstWhere((t) => t.subjectIds.length > 1);
      expect(packageSubject(pkg(two, two.subjectIds[1])), two.subjectIds[1]);
      expect(packageSubject(pkg(two, '')), two.subjectIds.first);
      expect(packageSubject(pkg(Backend.stubTutor('x', 'X'), '')), isNull);
    });

    test('buy_package sends p_subject (and an older server still works); the package step asks the subject', () {
      final app = _src('lib/state/app_state.dart');
      expect(app, contains("'p_subject': subj"));
      expect(app, contains("subjectId: '\${r['subject_id'] ?? ''}'"));
      expect(app, contains("if (packageSubject(p) != null) 'p_subject': packageSubject(p)"));
      final booking = _src('lib/screens/student/booking_screen.dart');
      expect(booking, contains("_subjectChips(context, key: const Key('package-subject'))"));
      expect(booking, contains('bookingPaidText(ar, instant: _package || _t.instantBooking)'));
      expect(booking, contains('bookingTopUpText(ar, instant: _package || _t.instantBooking)'));
      expect(bookingPaidText(false, instant: true), isNot(contains('accept')));
      expect(bookingTopUpText(true, instant: true), isNot(contains('يقبله')));
    });
  });

  group('7. texts: the unpaid hold and "paid and confirmed"', () {
    test('the hold uses the owner\'s hours, with the Arabic count words', () {
      expect(hoursText(6, true), '6 ساعات');
      expect(hoursText(1, true), 'ساعة واحدة');
      expect(hoursText(2, true), 'ساعتين');
      expect(hoursText(24, true), '24 ساعة');
      expect(hoursText(6, false), '6 hours');
      expect(holdText(trOf('pending_note', 'ar'), 6, true), 'تُلغى الحجوزات غير المدفوعة بعد 6 ساعات');
      expect(holdText(trOf('pending_note', 'en'), 6, false), 'Unpaid bookings are cancelled after 6 hours');
      expect(trOf('pm_bank_d', 'ar'), isNot(contains('48')));
      expect(_src('lib/screens/student/lessons_screen.dart'), contains('holdText(context.tr(\'pending_note\'), app.unpaidHoldHours'));
    });

    test('paying a booking that waits for the tutor does not say confirmed', () {
      expect(paidFromBalanceText(true, waitsForTutor: true), isNot(contains('تأكيد')));
      expect(paidFromBalanceText(true, waitsForTutor: true), contains('بانتظار موافقة المعلّم'));
      expect(paidFromBalanceText(false, waitsForTutor: true), contains('if they decline'));
      expect(paidFromBalanceText(true, waitsForTutor: false), 'تم الدفع من رصيدك وتأكيد الحجز');
    });
  });

  group('10. "This month" counts delivered lessons only', () {
    test('earned and expected', () {
      final now = DateTime(2026, 12, 18, 12);
      final r = monthEarnings([
        _l('d1', DateTime(2026, 12, 2, 10), status: LessonStatus.delivered), // 8.5
        _l('ns', DateTime(2026, 12, 3, 10), status: LessonStatus.delivered, state: 'no_show'), // 8.5
        _l('dis', DateTime(2026, 12, 4, 10), status: LessonStatus.delivered, state: 'disputed'), // under review
        _l('nov', DateTime(2026, 11, 28, 10), status: LessonStatus.delivered), // last month
        _l('up', DateTime(2026, 12, 20, 10)), // expected 8.5
        _l('jan', DateTime(2027, 1, 5, 10)), // next month: not counted
        _l('req', DateTime(2026, 12, 21, 10), awaiting: true), // not answered yet
        _l('c', DateTime(2026, 12, 22, 10), status: LessonStatus.cancelled),
      ], now);
      expect(r.earned, closeTo(17, 1e-9));
      expect(r.expected, closeTo(8.5, 1e-9));
    });
  });

  group('11. do not disturb says what it does', () {
    test('the text', () {
      expect(trOf('dnd', 'en'), 'Do not disturb (calls and notifications are silenced; missed calls are listed)');
      expect(trOf('dnd', 'ar'), 'عدم الإزعاج (تُسكت المكالمات والإشعارات وتظهر المكالمات الفائتة)');
    });
  });

  group('13. small remarks', () {
    tearDown(() {
      Money.sypPerUsd = 0;
      Money.showSyp = true;
      Money.arabic = true;
    });

    test('an amount after a label: no brackets inside brackets', () {
      Money.sypPerUsd = 13000;
      expect(moneyApprox(10), r'130,000 ل.س (≈ $10)');
      expect(money(10), r'130,000 ل.س ($10)', reason: 'the price on its own keeps its look');
      Money.sypPerUsd = 0;
      expect(moneyApprox(10), r'$10');
      final booking = _src('lib/screens/student/booking_screen.dart');
      expect(booking, isNot(contains("(\${money(app.walletBalance)})")));
      expect(booking, contains("\${context.tr('use_balance')}: \${moneyApprox(app.walletBalance)}"));
    });

    test('the empty country row is hidden and the testing line is gone from sign-in', () {
      expect(_src('lib/screens/student/tutor_profile_screen.dart'), contains("if (t.country.of(context).trim().isNotEmpty) _kv(Icons.public_rounded"));
      expect(_src('lib/screens/auth/login_screen.dart'), isNot(contains('email_sub')));
      expect(_src('lib/l10n.dart'), isNot(contains('للتجربة قبل تفعيل رموز')));
    });
  });
}
