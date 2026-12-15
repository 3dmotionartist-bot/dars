import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/tutor/lesson_report_screen.dart';
import 'package:my_tutor_app/services/ai_draft.dart';

Lesson _lesson() => Lesson(
      id: 'L-ai',
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: DateTime(2026, 12, 15, 10),
      minutes: 60,
      online: true,
      status: LessonStatus.delivered,
      price: 8,
    );

void main() {
  group('AI lesson report draft (Gemini)', () {
    test('the edge function reply is read into a draft or a reason', () {
      final ok = aiDraftFromReply(200, {'draft': ' We practised fractions. ', 'tries_left': 2});
      expect(ok.draft, 'We practised fractions.');
      expect(ok.triesLeft, 2);
      expect(ok.error, isNull);
      expect(aiDraftFromReply(503, {'error': 'not_configured'}).error, 'not_configured');
      expect(aiDraftFromReply(429, {'error': 'lesson_limit'}).error, 'lesson_limit');
      // the function is not deployed yet: Supabase answers 404 without our code
      expect(aiDraftFromReply(404, 'Function not found').error, 'not_configured');
      expect(aiDraftFromReply(500, null).error, 'ai_failed');
      expect(aiDraftFromReply(200, {'draft': '  '}).error, 'ai_failed');
    });

    test('every reason has a message in both languages', () {
      for (final c in ['not_configured', 'off', 'consent', 'not_yet', 'lesson_limit', 'daily_limit', 'busy', 'not_found', 'sign_in', 'ai_failed', 'x']) {
        expect(aiDraftMessage(c, ar: true), isNotEmpty);
        expect(aiDraftMessage(c, ar: false), isNotEmpty);
      }
      expect(aiDraftMessage('not_configured', ar: false), 'The AI draft is not set up yet.');
    });

    Widget report(Map<String, dynamic>? info, Future<AiDraftResult> Function(String, String) make) =>
        MaterialApp(home: LessonReportScreen(lesson: _lesson(), load: (_) async => info, makeDraft: make));

    testWidgets('the tutor writes a draft from quick points, then copies it into the summary to edit', (tester) async {
      String? gotLesson, gotPoints;
      await tester.pumpWidget(report({'ai_enabled': true, 'ai_both_ok': true, 'ai_tries_left': 3}, (l, p) async {
        gotLesson = l;
        gotPoints = p;
        return const AiDraftResult(draft: 'We practised fractions. Homework: page 12.', triesLeft: 2);
      }));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-ai-draft')), findsNothing);
      expect(find.byKey(const Key('report-ai-privacy')), findsOneWidget);
      expect(find.text('Tries left today: 3'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('report-ai-points')), 'fractions, homework page 12');
      await tester.ensureVisible(find.byKey(const Key('report-ai-make')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-ai-make')));
      await tester.pumpAndSettle();
      expect(gotLesson, 'L-ai');
      expect(gotPoints, 'fractions, homework page 12');
      expect(find.byKey(const Key('report-ai-draft')), findsOneWidget);
      expect(find.text('Tries left today: 2'), findsOneWidget);
      // the draft is never sent by itself: the summary is still empty until the tutor copies it
      expect(tester.widget<TextField>(find.byKey(const Key('report-text'))).controller!.text, '');
      expect(tester.widget<FilledButton>(find.byKey(const Key('report-send'))).onPressed, isNull);
      await tester.ensureVisible(find.byKey(const Key('report-use-draft')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-use-draft')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('report-text'))).controller!.text, 'We practised fractions. Homework: page 12.');
    });

    testWidgets('no key yet: a clear message, and the summary box still works', (tester) async {
      await tester.pumpWidget(report({'ai_enabled': true, 'ai_both_ok': true}, (_, __) async => const AiDraftResult(error: 'not_configured')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('report-ai-make')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-ai-make')));
      await tester.pumpAndSettle();
      expect(find.text('The AI draft is not set up yet.'), findsOneWidget);
      expect(find.byKey(const Key('report-ai-draft')), findsNothing);
      await tester.enterText(find.byKey(const Key('report-text')), 'My own summary');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const Key('report-send'))).onPressed, isNotNull);
    });

    testWidgets('after the three tries the button is off', (tester) async {
      await tester.pumpWidget(report({'ai_enabled': true, 'ai_both_ok': true, 'ai_tries_left': 1},
          (_, __) async => const AiDraftResult(error: 'lesson_limit')));
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('report-ai-make'))).onPressed, isNotNull);
      await tester.ensureVisible(find.byKey(const Key('report-ai-make')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-ai-make')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-ai-error')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('report-ai-make'))).onPressed, isNull);
    });

    testWidgets('AI off or not agreed: no draft button (as in batch 10)', (tester) async {
      await tester.pumpWidget(report({'ai_enabled': false}, (_, __) async => const AiDraftResult(error: 'off')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-ai-make')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(report({'ai_enabled': true, 'ai_both_ok': false}, (_, __) async => const AiDraftResult(error: 'consent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('report-ai-needs-ok')), findsOneWidget);
      expect(find.byKey(const Key('report-ai-make')), findsNothing);
    });
  });
}
