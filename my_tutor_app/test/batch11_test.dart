import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/room/lesson_room_screen.dart';
import 'package:my_tutor_app/room/room_link.dart';
import 'package:my_tutor_app/room/room_state.dart';
import 'package:my_tutor_app/teach/teach_logic.dart';
import 'package:my_tutor_app/teach/teach_screens.dart';
import 'package:my_tutor_app/workspace/workspace_logic.dart';

/// A pretend realtime channel (as in batch10_test.dart); [sent] keeps every message for the checks.
class FakeHub {
  final List<FakeTransport> ends = [];
  final List<Map<String, dynamic>> sent = [];
  FakeTransport join() {
    final t = FakeTransport(this);
    ends.add(t);
    return t;
  }
}

class FakeTransport implements RoomTransport {
  FakeTransport(this.hub);
  final FakeHub hub;
  void Function(Map<String, dynamic>)? _on;
  bool closed = false;

  @override
  void open(void Function(Map<String, dynamic>) onMessage, void Function(bool) onStatus) {
    _on = onMessage;
    scheduleMicrotask(() => onStatus(true));
  }

  @override
  Future<bool> send(Map<String, dynamic> payload) async {
    if (closed) return false;
    final copy = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
    hub.sent.add(copy);
    for (final t in hub.ends) {
      if (t != this && !t.closed) t._on?.call(copy);
    }
    return true;
  }

  @override
  Future<void> close() async => closed = true;
}

QuizQuestion mc() => QuizQuestion(type: QType.mc, q: '2 + 3 × 2 = ?', choices: ['10', '8'], answerIndex: 1, why: 'Multiply first');
QuizQuestion tf() => QuizQuestion(type: QType.tf, q: 'Acceleration is a vector', answerBool: true);
QuizQuestion match() => QuizQuestion(type: QType.match, pairs: [
      ['Force', 'N'],
      ['Energy', 'J'],
      ['Power', 'W'],
    ]);
QuizQuestion fix() => QuizQuestion(type: QType.fix, q: 'Solve 2x = 6', lines: ['2x = 6', 'x = 6 - 2', 'x = 4'], answerIndex: 1);

TeachItem quizItem({bool levelTest = false}) => TeachItem.fromJson({
      'id': 'q1',
      'kind': 'quiz',
      'title': 'Units',
      'subject_id': 'physics',
      'grade': 12,
      'level_test': levelTest,
      'body': {
        'questions': [for (final q in [mc(), tf(), match(), fix()]) q.toJson()]
      },
    })!;

void main() {
  group('Batch 11 (14.8): the four kinds of question', () {
    test('each kind goes to the server and back the same', () {
      for (final q in [mc(), tf(), match(), fix()]) {
        final back = QuizQuestion.fromJson(jsonDecode(jsonEncode(q.toJson())))!;
        expect(back.toJson(), q.toJson());
        expect(back.problem(ar: false), isNull);
      }
      expect(mc().toJson()['t'], 'mc');
      expect(QuizQuestion.fromJson({'t': 'essay', 'q': 'x'}), isNull, reason: 'a kind a newer app may add is skipped');
    });

    test('the same rules as the server before saving', () {
      expect(QuizQuestion(type: QType.mc, q: 'x', choices: ['a']).problem(ar: false), '2 to 6 choices');
      expect(QuizQuestion(type: QType.mc, q: 'x', choices: ['a', ''], answerIndex: 0).problem(ar: false), 'Write every choice');
      expect(QuizQuestion(type: QType.mc, q: 'x', choices: ['a', 'b'], answerIndex: 5).problem(ar: false), 'Mark the right answer');
      expect(QuizQuestion(type: QType.tf).problem(ar: false), 'Write the question');
      expect(
          QuizQuestion(type: QType.match, pairs: [
            ['a', 'x'],
            ['b', 'x']
          ]).problem(ar: false),
          'The right sides must all be different');
      expect(QuizQuestion(type: QType.match).problem(ar: false), isNotNull, reason: 'a matching question needs both sides of each pair');
      expect(QuizQuestion(type: QType.fix, q: 'x', lines: ['a', 'b'], answerIndex: 2).problem(ar: false), 'Mark the line with the mistake');
      expect(QuizQuestion(type: QType.match, pairs: [['a', 'x'], ['b', 'y']]).problem(ar: false), isNull, reason: 'matching needs no question text');
    });
  });

  group('Batch 11 (14.8, 14.11): marks and levels (same as the server)', () {
    test('one mark a question; matching gives part marks', () {
      expect(scoreOf(mc(), 1), 1);
      expect(scoreOf(mc(), 0), 0);
      expect(scoreOf(tf(), false), 0);
      expect(scoreOf(match(), ['N', 'W', 'J']), closeTo(1 / 3, 1e-9));
      expect(scoreOf(fix(), 1), 1);
      expect(scoreOf(mc(), null), 0, reason: 'no answer is wrong');
    });

    test('a hand-in: 2.33 of 4 is 58%, with the right answers and reasons', () {
      final r = markLocally(quizItem(), [1, true, ['N', 'W', 'J'], 2]);
      expect(r.score, 2.33);
      expect(r.total, 4);
      expect(r.percent, 58);
      expect(r.band, '', reason: 'only a level test gives a level');
      expect(r.marks.first['why'], 'Multiply first');
      expect(r.marks[2]['answer'], ['N', 'J', 'W']);
      expect(r.scoreText, '2.3 / 4');
    });

    test('a level test gives start / middle / strong', () {
      expect([bandOf(0), bandOf(39), bandOf(40), bandOf(74), bandOf(75), bandOf(100)], ['start', 'start', 'middle', 'middle', 'strong', 'strong']);
      expect(markLocally(quizItem(levelTest: true), [1, true, ['N', 'J', 'W'], 1]).band, 'strong');
      expect(markLocally(quizItem(levelTest: true), [0, false, null, 0]).band, 'start');
      expect(bandText('middle', ar: true), 'متوسط');
    });

    test('what the student plays has no answers, and the right sides are mixed', () {
      final p = PlayQuestion.of(match());
      expect(p.left, ['Force', 'Energy', 'Power']);
      expect(p.right, ['J', 'N', 'W']);
      final server = PlayQuestion.fromJson({'t': 'mc', 'q': 'x', 'choices': ['a', 'b']})!;
      expect(answered(server, null), isFalse);
      expect(answered(server, 0), isTrue);
      expect(answered(p, ['N', '']), isFalse, reason: 'a matching question counts as answered only when every pair is');
      expect(clock(const Duration(minutes: 3, seconds: 5)), '3:05');
    });

    test('a result read from the server', () {
      final r = QuizResult.fromJson({'id': 'r1', 'kind': 'level', 'score': '7.5', 'total': 10, 'percent': 75, 'band': 'strong', 'marks': [{'score': 1}], 'subject_id': 'math', 'grade': 9});
      expect(r.scoreText, '7.5 / 10');
      expect(r.band, 'strong');
      expect(r.grade, 9);
      expect(QuizResult.listOf(null), isEmpty);
    });
  });

  group('Batch 11 (14.9): the lesson plan in timed steps', () {
    PlanStep s(String t, int m, {bool done = false}) => PlanStep(id: newStepId(), title: t, min: m, done: done);

    test('the server rules: 1 to 30 steps, 1 to 180 minutes each, 10 hours at most', () {
      expect(planProblem([], ar: false), isNotNull);
      expect(planProblem([s('a', 0)], ar: false), isNotNull);
      expect(planProblem([for (var i = 0; i < 4; i++) s('a', 180)], ar: false), 'A plan is 10 hours at most');
      expect(planProblem([s('Review', 10), s('New idea', 20)], ar: false), isNull);
      expect(planMinutes([s('a', 10), s('b', 25)]), 35);
    });

    test('steps not finished last time come first, once, and are marked', () {
      final carried = [s('Fractions exercises', 15), s('Summary', 10)];
      final plan = withCarried(carried, [s('Summary', 10), s('Decimals', 20)]);
      expect(plan.map((x) => x.title), ['Fractions exercises', 'Summary', 'Decimals']);
      expect(plan.first.carried, isTrue);
      expect(plan.first.done, isFalse);
      expect(plan[1].carried, isFalse, reason: 'a step that is already in the plan is not added twice');
      expect(currentStep([s('a', 5, done: true), s('b', 5)])!.title, 'b');
    });

    test('three ready templates, and steps read from the server', () {
      final t = starterPlans(ar: false);
      expect(t.length, 3);
      expect(t.every((x) => planProblem(x.$2, ar: false) == null), isTrue);
      expect(planMinutes(t.first.$2), 60);
      final back = stepsOf([
        {'id': 'a', 'title': 'Warm up', 'min': 5, 'done': true},
        {'title': ''},
        'junk',
      ]);
      expect(back.length, 1);
      expect(back.first.done, isTrue);
      expect(back.first.toJson(), {'id': 'a', 'title': 'Warm up', 'min': 5, 'done': true});
    });
  });

  group('Batch 11 (14.10): library items', () {
    test('Syrian school years and the kinds of material', () {
      expect(gradeName(12, ar: true), 'البكالوريا');
      expect(gradeName(9, ar: true), 'الصف التاسع');
      expect(gradeName(10, ar: false), 'Grade 10 (secondary 1)');
      expect(materialTypes, contains('exam_bac'));
      expect(materialTypeName('exam_ninth', ar: false), isNotEmpty);
    });

    test('an item read from the server; a library item has no answers for a student', () {
      final it = TeachItem.fromJson({
        'id': 'm1',
        'kind': 'material',
        'title': 'Math 2024',
        'owner_id': null,
        'material_type': 'exam_bac',
        'exam_year': 2024,
        'file_path': 'library/dars/x/math.pdf',
        'library': 'approved',
      })!;
      expect(it.fromDars, isTrue);
      expect(it.examYear, 2024);
      expect(libraryStateText(it.library, ar: false), 'In the library');
      expect(TeachItem.fromJson({'id': 'x', 'kind': 'quiz', 'title': 't', 'body': {'count': 4}})!.questionCount, 4);
      expect(shareRuleText(ar: false), contains('Ministry of Education'));
    });

    test('homework given as a game keeps its item (older rows have none)', () {
      expect(Homework.fromJson({'id': 'h', 'title': 'Game', 'item_id': 'q1'})!.itemId, 'q1');
      expect(Homework.fromJson({'id': 'h', 'title': 'Old'})!.itemId, '');
    });
  });

  group('Batch 11 (14.8): the game in the lesson room', () {
    test('the tutor chooses the game; the student follows; it comes back for a late joiner', () {
      final v = RoomView();
      expect(v.apply({'o': 'game', 'id': 'q1'}, 0), isTrue);
      expect(v.gameId, 'q1');
      expect(v.apply({'o': 'game', 'id': 'q1'}, 0), isFalse);
      expect(v.snapshot(0).any((x) => x['o'] == 'game' && x['id'] == 'q1'), isTrue);
      expect(acceptOp('game', fromTutor: false), isFalse, reason: 'a student app cannot start a game');
      expect(tabOf('game'), RoomTab.game);
      expect(RoomView().snapshot(0).any((x) => x['o'] == 'game'), isFalse);
    });

    tearDown(() => TeachDemo.items.clear());

    testWidgets('the tutor opens Game, picks one of their games, and the student\'s app gets it', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TeachDemo.save({'kind': 'quiz', 'title': 'Units game', 'body': {'questions': [mc().toJson()]}});
      final id = TeachDemo.items.first.id;
      final hub = FakeHub();
      await tester.pumpWidget(MaterialApp(
          home: LessonRoomScreen(room: 'lesson-test', video: true, iAmTutor: true, transport: hub.join(), callBuilder: (k) => Container(key: k, color: Colors.black))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-tab-game')), findsNothing, reason: 'no game tab until the tutor opens it');
      expect(find.byKey(const Key('room-normal-call')).hitTestable(), findsOneWidget, reason: '«open the normal call» stays in sight');
      await tester.ensureVisible(find.byKey(const Key('room-game-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-game-start')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-tab-game')), findsOneWidget);
      await tester.tap(find.byKey(const Key('room-game-pick')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('pick-$id')));
      await tester.pumpAndSettle();
      expect(find.text('Units game'), findsOneWidget);
      expect(find.text('✓ 8'), findsOneWidget, reason: 'the tutor sees the right answer');
      expect(jsonEncode(hub.sent), contains('"o":"game","id":"$id"'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a step of the lesson plan starts the shared timer', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final hub = FakeHub();
      await tester.pumpWidget(MaterialApp(
          home: LessonRoomScreen(room: 'lesson-test', video: true, iAmTutor: true, transport: hub.join(), callBuilder: (k) => Container(key: k, color: Colors.black))));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('room-plan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-plan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-plan-template')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(starterPlans(ar: false).first.$1));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('plan-total')), findsOneWidget);
      await tester.tap(find.byKey(const Key('plan-start-0')));
      await tester.pumpAndSettle();
      expect(jsonEncode(hub.sent), contains('"o":"timer"'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('Batch 11: screens (demo, no server)', () {
    tearDown(() => TeachDemo.items.clear());

    testWidgets('a tutor makes a true / false game and tries it', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: TeachingToolsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('teach-new-quiz')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('quiz-title')), 'Vectors');
      await tester.tap(find.byKey(const Key('quiz-save')));
      await tester.pump();
      expect(find.text('Add at least one question'), findsOneWidget, reason: 'a game needs a question');
      await tester.pump(const Duration(seconds: 4));
      await tester.tap(find.byKey(const Key('quiz-add-tf')));
      await tester.pumpAndSettle();
      final qField = find.byWidgetPredicate((w) => w is TextFormField && w.key is ValueKey<String> && (w.key as ValueKey<String>).value.endsWith('-q'));
      await tester.enterText(qField, 'Acceleration is a vector');
      await tester.tap(find.byKey(const Key('quiz-save')));
      await tester.pumpAndSettle();
      expect(TeachDemo.items.single.title, 'Vectors');
      expect(TeachDemo.items.single.questions.single.type, QType.tf);
      final id = TeachDemo.items.single.id;
      expect(find.byKey(Key('teach-item-$id')), findsOneWidget);

      await tester.tap(find.byKey(Key('teach-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('teach-do-try')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('play-progress')), findsOneWidget);
      await tester.tap(find.byKey(const Key('play-true')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('play-submit')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('play-percent'))).data, '100%');
    });

    testWidgets('handing in with questions left asks first; no answer counts as wrong', (tester) async {
      await tester.pumpWidget(MaterialApp(home: QuizPlayScreen(local: quizItem(levelTest: true), title: 'Units')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 4'), findsOneWidget);
      await tester.tap(find.byKey(const Key('play-choice-1')));
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('play-next')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('play-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('play-submit-ok')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('play-percent'))).data, '25%');
      expect(find.byKey(const Key('play-band')), findsOneWidget);
      expect(find.text('Starting'), findsOneWidget);
    });

    testWidgets('the library starts empty', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LibraryScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('library-empty')), findsOneWidget);
    });
  });
}
