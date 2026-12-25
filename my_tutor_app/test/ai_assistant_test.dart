import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/teach/ai_assistant.dart';
import 'package:my_tutor_app/teach/ai_assistant_screen.dart';
import 'package:my_tutor_app/teach/teach_logic.dart';
import 'package:my_tutor_app/teach/teach_screens.dart';

// Feature 8 (22 Dec 2026): the AI assistant for tutors.
void main() {
  group('Feature 8: the plain logic', () {
    test('the request: only what the tutor typed, with the kind\'s own fields', () {
      final plan = AiAsk(kind: 'plan', topic: ' Fractions ', subject: 'Maths', grade: 7, minutes: 45, notes: '');
      expect(plan.toJson(ar: false), {'kind': 'plan', 'lang': 'en', 'topic': 'Fractions', 'subject': 'Maths', 'grade': 7, 'minutes': 45});
      final quiz = AiAsk(kind: 'quiz', topic: 'x', count: 10, types: ['mc', 'match']);
      expect(quiz.toJson(ar: true), {'kind': 'quiz', 'lang': 'ar', 'topic': 'x', 'count': 10, 'types': ['mc', 'match']});
      expect(AiAsk(kind: 'homework', topic: 'x', notes: 'n').toJson(ar: true).containsKey('count'), isFalse);
    });

    test('what is missing before sending', () {
      expect(AiAsk(kind: 'plan', topic: '  ').problem(ar: false), 'Write the topic');
      expect(AiAsk(kind: 'poem', topic: 'x').problem(ar: false), 'Pick what to draft');
      expect(AiAsk(kind: 'quiz', topic: 'x', types: const []).problem(ar: false), 'Pick at least one kind of question');
      expect(AiAsk(kind: 'quiz', topic: 'x' * 201).problem(ar: true), 'الموضوع طويل جداً');
      expect(AiAsk(kind: 'explain', topic: 'x').problem(ar: false), isNull);
    });

    test('the server\'s answer', () {
      final ok = aiAssistFromReply(200, {
        'kind': 'homework',
        'draft': {'title': 'HW', 'details': '1. a'},
        'tries_left': 7,
      });
      expect(ok.draft, isNotNull);
      expect(ok.title, 'HW');
      expect(ok.text, '1. a');
      expect(ok.triesLeft, 7);
      expect(aiAssistFromReply(404, null).error, 'not_configured', reason: 'a function not deployed yet');
      expect(aiAssistFromReply(429, {'error': 'daily_limit'}).error, 'daily_limit');
      expect(aiAssistFromReply(502, 'oops').error, 'ai_failed');
      expect(aiAssistFromReply(200, {'draft': {}}).error, 'ai_failed', reason: 'an empty draft is no draft');
    });

    test('every refusal has its own words', () {
      for (final c in ['not_configured', 'off', 'not_chosen', 'daily_limit', 'budget_limit', 'busy', 'sign_in', 'bad_request', 'ai_failed']) {
        expect(aiAssistMessage(c, ar: true), isNotEmpty);
        expect(aiAssistMessage(c, ar: false), isNotEmpty);
      }
      expect(aiAssistMessage('budget_limit', ar: false), contains('next month'));
    });

    test('who may use it', () {
      expect(const AiAssistInfo().enabled, isFalse, reason: 'old servers and errors: hidden');
      final i = AiAssistInfo.fromJson({'enabled': true, 'tries_left': 3, 'daily': 20, 'paused': true});
      expect([i.enabled, i.triesLeft, i.daily, i.paused], [true, 3, 20, true]);
      expect(AiAssistInfo.fromJson({'enabled': false, 'reason': 'not_chosen'}).reason, 'not_chosen');
    });

    test('a plan draft opens as an unsaved template the editor accepts', () {
      final it = aiDraftItem('plan', {
        'title': 'Fractions',
        'steps': [
          {'title': 'Review', 'min': 10},
          {'title': 'Explain', 'min': 20},
        ],
      }, subjectId: 'math', grade: 7);
      expect(it.id, isEmpty);
      expect(it.kind, 'plan');
      expect(it.steps.map((s) => s.title), ['Review', 'Explain']);
      expect(planProblem(it.steps, ar: false), isNull);
      expect([it.subjectId, it.grade], ['math', 7]);
    });

    test('a game draft opens with questions in the app\'s own format', () {
      final it = aiDraftItem('quiz', {
        'title': 'Fractions',
        'questions': [
          {'t': 'mc', 'q': 'Bigger?', 'choices': ['1/2', '1/3'], 'answer': 0, 'why': 'Smaller denominator'},
          {'t': 'tf', 'q': '1/2 = 2/4', 'answer': true},
          {'t': 'match', 'q': 'Match', 'pairs': [['1/2', '0.5'], ['1/4', '0.25']]},
          {'t': 'fix', 'q': 'Where?', 'lines': ['1/2+1/3', '=2/5'], 'answer': 1},
        ],
      });
      expect(it.questions.map((q) => q.type), [QType.mc, QType.tf, QType.match, QType.fix]);
      for (final q in it.questions) {
        expect(q.problem(ar: false), isNull);
      }
    });
  });

  group('Feature 8: screens (demo, no server)', () {
    tearDown(() => TeachDemo.items.clear());

    Future<void> big(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('a game drafted by the assistant opens unsaved in the editor; saving adds it', (tester) async {
      await big(tester);
      await tester.pumpWidget(const MaterialApp(home: TeachingToolsScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-open')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-start-quiz')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-note')), findsOneWidget, reason: 'the tutor reads what is sent and that drafts need checking');
      expect(find.byKey(const Key('ai-count')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pump();
      expect(find.text('Write the topic'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));

      await tester.enterText(find.byKey(const Key('ai-topic')), 'Fractions');
      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-draft-banner')), findsOneWidget);
      expect(TeachDemo.items, isEmpty, reason: 'nothing is saved before the tutor presses Save');
      expect(tester.widget<TextField>(find.byKey(const Key('quiz-title'))).controller!.text, 'Fractions');

      await tester.tap(find.byKey(const Key('quiz-save')));
      await tester.pumpAndSettle();
      expect(TeachDemo.items.single.kind, 'quiz');
      expect(TeachDemo.items.single.questions, hasLength(2));
      expect(find.text('Saved in your teaching tools'), findsOneWidget);
      expect(find.text('Left today: 19 of 20'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(Key('teach-item-${TeachDemo.items.single.id}')), findsOneWidget, reason: 'the list reloads with the new game');
    });

    testWidgets('leaving a game draft without saving asks first', (tester) async {
      await big(tester);
      await tester.pumpWidget(const MaterialApp(home: AiAssistantScreen(info: AiAssistInfo.demo, initialKind: 'quiz')));
      await tester.enterText(find.byKey(const Key('ai-topic')), 'Vectors');
      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });

    testWidgets('a plan draft opens in the template editor without the ready plans', (tester) async {
      await big(tester);
      await tester.pumpWidget(const MaterialApp(home: AiAssistantScreen(info: AiAssistInfo.demo, initialKind: 'plan')));
      expect(find.byKey(const Key('ai-minutes')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('ai-topic')), 'Fractions');
      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-draft-banner')), findsOneWidget);
      expect(find.text('Start from a ready plan:'), findsNothing);
      await tester.tap(find.byKey(const Key('plan-save')));
      await tester.pumpAndSettle();
      expect(TeachDemo.items.single.steps, hasLength(4));
    });

    testWidgets('homework comes back as text to edit and copy', (tester) async {
      await big(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(const MaterialApp(home: AiAssistantScreen(info: AiAssistInfo.demo)));
      await tester.tap(find.byKey(const Key('ai-kind-homework')));
      await tester.pump();
      expect(find.byKey(const Key('ai-count')), findsNothing);
      await tester.enterText(find.byKey(const Key('ai-topic')), 'Fractions');
      await tester.tap(find.byKey(const Key('ai-go')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('ai-out-body'))).controller!.text, contains('exercises 1 to 5'));
      await tester.enterText(find.byKey(const Key('ai-out-body')), 'Do page 12.');
      await tester.tap(find.byKey(const Key('ai-copy')));
      await tester.pump();
      expect(copied, 'Fractions\n\nDo page 12.', reason: 'the tutor\'s edited text is what is copied');
      expect(TeachDemo.items, isEmpty, reason: 'homework is never saved or sent by the assistant');
    });

    testWidgets('paused for the month, or no drafts left today: the button is off', (tester) async {
      await big(tester);
      await tester.pumpWidget(const MaterialApp(home: AiAssistantScreen(info: AiAssistInfo(enabled: true, triesLeft: 5, daily: 20, paused: true))));
      expect(find.byKey(const Key('ai-paused')), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('ai-go'))).onPressed, isNull);
      await tester.pumpWidget(const MaterialApp(home: AiAssistantScreen(info: AiAssistInfo(enabled: true, triesLeft: 0, daily: 20), key: Key('x'))));
      expect(tester.widget<FilledButton>(find.byKey(const Key('ai-go'))).onPressed, isNull);
    });
  });
}
