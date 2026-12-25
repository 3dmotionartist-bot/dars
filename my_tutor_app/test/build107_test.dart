// Build 107 tester round (25 Dec 2026): the 18 fixes that live in the app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/shared/notifications_screen.dart' show joinableLessonOf;
import 'package:my_tutor_app/screens/student/booking_screen.dart' show childBookingLevel;
import 'package:my_tutor_app/screens/student/lessons_screen.dart' show lessonButtons, deliverOpensAt;
import 'package:my_tutor_app/services/call_window.dart';
import 'package:my_tutor_app/services/reminder_plan.dart';
import 'package:my_tutor_app/state/app_state.dart' show supportWhatsAppDigits;
import 'package:my_tutor_app/teach/ai_assistant.dart';
import 'package:my_tutor_app/teach/ai_assistant_screen.dart';
import 'package:my_tutor_app/widgets/after_lesson_prompt.dart' show lessonsToSummarize;
import 'package:my_tutor_app/widgets/common.dart';

Lesson _l(String id, DateTime start, {String group = '', String summary = '', LessonStatus status = LessonStatus.upcoming, int minutes = 60}) => Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: true,
      status: status,
      price: 10,
      commission: 1.5,
      summary: summary,
      groupId: group,
    );

String _src(String p) => File(p).readAsStringSync();

void main() {
  final start = DateTime(2026, 12, 25, 18, 0);

  group('17. Mark delivered only once most of the lesson has passed', () {
    test('a 60-minute lesson: not at 7 or 44 minutes, from 45 minutes on', () {
      expect(deliverOpensAt(start, 60), start.add(const Duration(minutes: 45)));
      expect(lessonButtons(_l('a', start), start.add(const Duration(minutes: 7))).delivered, isFalse);
      expect(lessonButtons(_l('a', start), start.add(const Duration(minutes: 44))).delivered, isFalse);
      expect(lessonButtons(_l('a', start), start.add(const Duration(minutes: 45))).delivered, isTrue);
    });
    test('the tutor sees why (from when), and the server refusal shows in a box', () {
      final s = _src('lib/screens/tutor/tutor_lessons_screen.dart');
      expect(s, contains("Key('deliver-from-\${l.id}')"));
      expect(s, contains("key: const Key('delivered-refused')"));
      expect(_src('lib/group/group_screens.dart'), contains("Key('group-deliver-from')"));
    });
  });

  group('9. a group lesson: one alarm set and one summary prompt for the tutor', () {
    test('two seats of one group give one set of alarms', () {
      final now = start.subtract(const Duration(days: 1));
      final alarms = planAlarms([_l('s1', start, group: 'g1'), _l('s2', start, group: 'g1'), _l('x', start.add(const Duration(hours: 3)))],
          const ReminderSettings(), now, ar: false);
      expect(alarms.map((a) => a.lessonId).toSet(), {'s1', 'x'});
    });
    test('two ended seats of one group need one summary, a 1:1 lesson its own', () {
      final now = start.add(const Duration(hours: 2));
      final list = lessonsToSummarize([_l('s1', start, group: 'g1', status: LessonStatus.delivered), _l('s2', start, group: 'g1', status: LessonStatus.delivered),
          _l('x', start, status: LessonStatus.delivered)], now);
      expect(list.map((l) => l.id).toList()..sort(), ['s1', 'x']);
    });
    test('the summary of a group seat is saved for the whole group', () {
      expect(_src('lib/state/app_state.dart'), contains('_b.saveGroupSummary(group, text.trim())'));
    });
  });

  group('8. the support WhatsApp number', () {
    test('the old placeholder or nothing: no number; a real one: its digits', () {
      expect(supportWhatsAppDigits('+963000000000'), '');
      expect(supportWhatsAppDigits('+963 000 000 000'), '');
      expect(supportWhatsAppDigits(null), '');
      expect(supportWhatsAppDigits(''), '');
      expect(supportWhatsAppDigits('+963 944 123 456'), '963944123456');
      expect(supportWhatsAppDigits('00963944123456'), '963944123456');
    });
    test('no fake number left in the app', () {
      for (final f in ['lib/screens/student/home_screen.dart', 'lib/screens/shared/account_screen.dart']) {
        expect(_src(f), isNot(contains('963000000000')), reason: f);
        expect(_src(f), contains('openSupportWhatsApp(context)'), reason: f);
      }
    });
  });

  group('13. a parent booking for a child sees the child\'s level price', () {
    test('the server\'s rule: the child\'s level, else the booking level, else secondary', () {
      expect(childBookingLevel('primary', 'high'), 'primary');
      expect(childBookingLevel(null, 'middle'), 'middle');
      expect(childBookingLevel('', null), 'high');
    });
    test('"Lesson for" is the first choice, before the prices', () {
      final s = _src('lib/screens/student/booking_screen.dart');
      expect(s.indexOf("_label(context.tr('lesson_for'))"), lessThan(s.indexOf("_label(context.tr('duration'))")));
      expect(s, contains('_childHourly() ??'));
    });
  });

  test('15. a parent has no school level under the name', () {
    expect(_src('lib/screens/shared/account_screen.dart'), contains("UserRole.parent => context.tr('role_parent'),"));
  });

  test('16. "Calls open at the lesson time" uses 12-hour time', () {
    final now = DateTime(2026, 12, 25, 9);
    expect(callsClosedText(CallWindow(allowed: false, nextStartsAt: DateTime(2026, 12, 25, 21, 15)), ar: false, now: now),
        'Calls open at the lesson time. Next lesson: today 9:15 PM');
    expect(callsClosedText(CallWindow(allowed: false, nextStartsAt: DateTime(2026, 12, 26, 0, 5)), ar: true, now: now),
        'المكالمات تُفتح في وقت الدرس. الدرس القادم: غداً 12:05 ص');
  });

  test('11. a lesson notice has Join when the lesson can be joined (the Home rule)', () {
    final n = AppNotification(const L('تذكير', 'Reminder'), const L('', ''), start, Icons.alarm, Colors.blue, data: const {'lesson_id': 'a'});
    final l = _l('a', start);
    expect(joinableLessonOf(n, [l], start.subtract(const Duration(minutes: 20))), isNull, reason: 'not yet (20 minutes before)');
    expect(joinableLessonOf(n, [l], start.subtract(const Duration(minutes: 10)))?.id, 'a');
    expect(joinableLessonOf(n, [l], start.add(const Duration(hours: 3))), isNull, reason: 'over');
    expect(_src('lib/screens/shared/notifications_screen.dart'), contains('NoticeJoin(notice: n)'));
  });

  test('12. the new homework box scrolls with the keyboard open', () {
    final s = _src('lib/workspace/workspace_screen.dart');
    expect(s.substring(s.indexOf("key: const Key('hw-dialog')"), s.indexOf("key: const Key('hw-dialog')") + 200), contains('scrollable: true'));
  });

  group('6. money in a narrow card keeps "(\$…)" together', () {
    testWidgets('pounds on one line, dollars under them, nothing broken', (t) async {
      Money.sypPerUsd = 12000;
      Money.showSyp = true;
      addTearDown(() {
        Money.sypPerUsd = 0;
        Money.showSyp = false;
      });
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: Center(child: SizedBox(width: 90, child: MoneyAmount(1.4, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)))))));
      expect(find.text('(\$1.40)'), findsOneWidget);
      final texts = t.widgetList<Text>(find.byType(Text)).toList();
      expect(texts.every((x) => x.maxLines == 1 && x.softWrap == false), isTrue);
      expect(t.takeException(), isNull);
    });
    test('Earnings and My students use it', () {
      expect(_src('lib/screens/tutor/tutor_dashboard_screen.dart'), contains("MoneyAmount(v, key: Key('earn-box-\$label')"));
      expect(_src('lib/screens/tutor/my_students_screen.dart'), contains("MoneyAmount(amount, key: const Key('students-earned-total')"));
    });
  });

  test('5, 18. the lesson summary uses the card\'s whole width, the price a third at most', () {
    final s = _src('lib/screens/student/lessons_screen.dart');
    final card = s.substring(s.indexOf('class LessonCard'), s.indexOf('List<Widget> _actions'));
    expect(card.indexOf("key: Key('summary-\${l.id}')"), greaterThan(card.indexOf("Key('lesson-price-\${l.id}')")),
        reason: 'the summary comes after the row with the price, not beside it');
    expect(card, contains('maxWidth: MediaQuery.sizeOf(context).width * 0.3'));
  });

  group('1-4. AI assistant', () {
    Future<void> big(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    test('the notice names Google Gemini and asks for no student details', () {
      expect(aiAssistNotice('gemini', ar: false), "What you write is sent to Google Gemini. Never write a student's name, phone or personal details.");
      expect(aiAssistNotice('gemini', ar: true), contains('Google Gemini'));
      expect(aiAssistNotice('gemini', ar: true), contains('لا تكتب أبداً اسم طالب'));
      expect(aiAssistNotice('', ar: false), startsWith('What you write is sent to an AI service.'));
    });
    test('a draft that took too long says so plainly', () {
      expect(aiAssistMessage('timeout', ar: false), 'No draft came back within a minute. Press Try again.');
    });
    testWidgets('the panel shows the notice and the drafts left; a timeout shows Try again, which asks again', (tester) async {
      await big(tester);
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
          home: AiAssistantScreen(
              info: AiAssistInfo.demo,
              initialKind: 'explain',
              run: (a, ar) async {
                calls++;
                return const AiAssistResult(error: 'timeout');
              })));
      expect(find.byKey(const Key('ai-notice')), findsOneWidget);
      expect(find.textContaining('Google Gemini'), findsOneWidget);
      expect(find.text('Left today: 20 of 20'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('ai-topic')), 'Fractions');
      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-error')), findsOneWidget);
      expect(find.text('No draft came back within a minute. Press Try again.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-retry')));
      await tester.pumpAndSettle();
      expect(calls, 2);
    });
    testWidgets('no Retry when the limit for today is reached', (tester) async {
      await big(tester);
      await tester.pumpWidget(MaterialApp(
          home: AiAssistantScreen(info: AiAssistInfo.demo, initialKind: 'explain', run: (a, ar) async => const AiAssistResult(error: 'daily_limit'))));
      await tester.enterText(find.byKey(const Key('ai-topic')), 'Fractions');
      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-error')), findsOneWidget);
      expect(find.byKey(const Key('ai-retry')), findsNothing);
    });
    test('the draft banner opens with "Check every answer before saving or sending."; the buttons have a border', () {
      final s = _src('lib/teach/teach_screens.dart');
      expect(s, contains("'Check every answer before saving or sending."));
      expect(s, contains('side: const BorderSide(color: AppColors.primary, width: 1.6)'));
      expect(s, contains('IconButton.outlined('));
      expect(_src('lib/teach/ai_assistant_screen.dart'), contains("key: const Key('ai-title')"));
    });
  });
}
