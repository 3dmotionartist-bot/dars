import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/room/lesson_room_screen.dart';
import 'package:my_tutor_app/room/room_link.dart';
import 'package:my_tutor_app/room/room_notes.dart';
import 'package:my_tutor_app/workspace/board_pdf.dart';
import 'package:my_tutor_app/workspace/workspace_logic.dart';

/// Two rooms joined by a pretend realtime channel (as in batch7_test.dart).
class FakeHub {
  final List<FakeTransport> ends = [];
  final List<Map<String, dynamic>> log = [];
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
    hub.log.add(copy);
    for (final t in hub.ends) {
      if (t != this && !t.closed) t._on?.call(copy);
    }
    return true;
  }

  @override
  Future<void> close() async => closed = true;
}

Map<String, dynamic> wire(Map<String, dynamic> op) => jsonDecode(jsonEncode(op)) as Map<String, dynamic>;

void main() {
  group('Batch 9 (13.4): shared notes', () {
    test('a change goes across whole and both sides end with the same text', () {
      final a = RoomNotes(), b = RoomNotes();
      final op = a.edit('x² + 1', 'tutor', 0)!;
      expect(op['o'], 'notes');
      expect(b.apply(wire(op), 'student', 10000), isTrue);
      expect(b.text, 'x² + 1');
      expect(b.version, a.version);
      // nothing changed: nothing is sent
      expect(a.edit('x² + 1', 'tutor', 100), isNull);
    });

    test('an older or repeated message is ignored', () {
      final a = RoomNotes(), b = RoomNotes();
      final first = a.edit('one', 'tutor', 0)!;
      final second = a.edit('one two', 'tutor', 10)!;
      expect(b.apply(wire(second), 'student', 10000), isTrue);
      expect(b.apply(wire(first), 'student', 10000), isFalse);
      expect(b.text, 'one two');
      expect(b.apply(wire(second), 'student', 10000), isFalse);
    });

    test('the same version from both sides settles the same way on both', () {
      final a = RoomNotes(), b = RoomNotes();
      final fromA = a.edit('from a', 'aaa', 0)!;
      final fromB = b.edit('from b', 'bbb', 0)!;
      // long after typing, so the typing guard does not step in
      a.apply(wire(fromB), 'aaa', 100000);
      b.apply(wire(fromA), 'bbb', 100000);
      expect(a.text, b.text);
      expect(a.text, 'from b'); // the higher id wins a tie
    });

    test('while I type, the other side does not overwrite me: mine is sent again with the next version', () {
      final a = RoomNotes(), b = RoomNotes();
      b.edit('theirs', 'bbb', 0);
      b.edit('theirs!', 'bbb', 1);
      a.edit('mine', 'aaa', 1000);
      final theirs = b.op();
      expect(a.apply(wire(theirs), 'aaa', 1500), isNull);
      expect(a.text, 'mine');
      expect(a.version, theirs['v'] + 1);
      expect(b.apply(wire(a.op()), 'bbb', 100000), isTrue);
      expect(b.text, 'mine');
    });

    test('saved notes come back only into an empty room, and anything typed beats them', () {
      final n = RoomNotes();
      expect(n.restore('saved text'), isTrue);
      expect(n.text, 'saved text');
      final fresh = RoomNotes()..edit('typed', 'tutor', 0);
      expect(n.apply(wire(fresh.op()), 'student', 100000), isTrue);
      expect(n.text, 'typed');
      expect(fresh.restore('saved text'), isFalse);
    });

    test('notes are cut at 20,000 characters', () {
      final n = RoomNotes()..edit('a' * 25000, 'me', 0);
      expect(n.text.length, maxNotesChars);
    });

    test('a math symbol goes where the cursor is, or over the selection', () {
      expect(insertAt('x  = 4', 1, 1, '²'), ('x²  = 4', 2));
      expect(insertAt('a b', 1, 2, '×'), ('a×b', 2));
      expect(insertAt('end', -1, -1, '√'), ('end√', 4));
    });
  });

  group('Batch 9 (13.5): correction in chat', () {
    test('a correction is a reply that starts with the pen mark', () {
      final t = makeCorrection('  I went to school ');
      expect(t, '✏️ I went to school');
      expect(isCorrection(t, replyTo: 12), isTrue);
      expect(isCorrection(t), isFalse); // not a reply: a plain message
      expect(isCorrection('✏️ ', replyTo: 12), isFalse);
      expect(correctionBody(t), 'I went to school');
      expect(correctionBody('plain'), 'plain');
      expect(clipMaxSeconds, 60);
    });
  });

  group('Batch 9 (13.6): review cards (same rule as the server)', () {
    test('good: 1 day, 3 days, then interval × ease', () {
      var s = nextReview(intervalDays: 0, ease: 2.5, reps: 0, lapses: 0, grade: Grade.good);
      expect(s.intervalDays, 1);
      s = nextReview(intervalDays: s.intervalDays, ease: s.ease, reps: s.reps, lapses: 0, grade: Grade.good);
      expect(s.intervalDays, 3);
      s = nextReview(intervalDays: s.intervalDays, ease: s.ease, reps: s.reps, lapses: 0, grade: Grade.good);
      expect(s.intervalDays, 7.5);
      expect(s.reps, 3);
      expect(s.wait, const Duration(hours: 180));
    });

    test('again: back in 10 minutes, ease down, one more lapse', () {
      final s = nextReview(intervalDays: 7.5, ease: 2.5, reps: 3, lapses: 0, grade: Grade.again);
      expect(s.intervalDays, 0);
      expect(s.ease, 2.3);
      expect(s.reps, 0);
      expect(s.lapses, 1);
      expect(s.wait, const Duration(minutes: 10));
      expect(nextReview(intervalDays: 1, ease: 1.35, reps: 1, lapses: 0, grade: Grade.again).ease, 1.3);
    });

    test('easy and hard', () {
      final easy = nextReview(intervalDays: 0, ease: 2.5, reps: 0, lapses: 0, grade: Grade.easy);
      expect(easy.intervalDays, 3);
      expect(easy.ease, 2.65);
      final hard = nextReview(intervalDays: 3, ease: 2.5, reps: 2, lapses: 0, grade: Grade.hard);
      expect(hard.intervalDays, 3.6);
      expect(hard.ease, 2.35);
      expect(nextReview(intervalDays: 300, ease: 3.5, reps: 9, lapses: 0, grade: Grade.easy).intervalDays, 365);
      expect(nextReview(intervalDays: 1, ease: 3.45, reps: 2, lapses: 0, grade: Grade.easy).ease, 3.5);
    });

    test('the wait under each button', () {
      expect(waitText(const Duration(minutes: 10), ar: false), '10 min');
      expect(waitText(const Duration(days: 1), ar: false), '1 day');
      expect(waitText(const Duration(hours: 84), ar: false), '3.5 days');
      expect(waitText(const Duration(days: 60), ar: true), '2 شهر');
    });

    test('due cards first (longest waiting first), then at most 20 new ones', () {
      final now = DateTime(2026, 12, 15, 10);
      ReviewCard card(String id, {int reps = 0, Duration ago = Duration.zero}) =>
          ReviewCard(id: id, studentId: 's', createdBy: 't', front: id, back: id, due: now.subtract(ago), reps: reps, intervalDays: reps * 1.0);
      final cards = [
        for (var i = 0; i < 30; i++) card('new$i'),
        card('old1', reps: 2, ago: const Duration(days: 1)),
        card('old2', reps: 2, ago: const Duration(days: 5)),
        ReviewCard(id: 'later', studentId: 's', createdBy: 't', front: '', back: '', due: now.add(const Duration(days: 2)), reps: 3),
      ];
      final q = reviewQueue(cards, now);
      expect(q.length, 22);
      expect(q[0].id, 'old2');
      expect(q[1].id, 'old1');
      expect(q.any((c) => c.id == 'later'), isFalse);
    });

    test('a card read from the server and answered', () {
      final c = ReviewCard.fromJson({
        'id': 'c1',
        'student_id': 's',
        'created_by': 't',
        'front': 'كتاب',
        'back': 'book',
        'due_at': '2026-12-15T07:00:00Z',
        'interval_days': 3,
        'ease': '2.5',
        'reps': 2,
      })!;
      final now = DateTime.utc(2026, 12, 15, 8);
      expect(c.dueAt(now), isTrue);
      c.answer(Grade.good, now);
      expect(c.intervalDays, 7.5);
      expect(c.dueAt(now), isFalse);
      expect(ReviewCard.fromJson({'front': 'no id'}), isNull);
    });
  });

  group('Batch 9 (13.7, 14.4): homework and the task before a lesson', () {
    final now = DateTime(2026, 12, 15, 12);
    Homework hw(String id, {DateTime? due, DateTime? answered, DateTime? reviewed, DateTime? created}) =>
        Homework(id: id, tutorId: 't', title: id, due: due, answeredAt: answered, reviewedAt: reviewed, createdAt: created);

    test('the state of a homework', () {
      expect(hw('a', due: now.add(const Duration(days: 1))).stateAt(now), HomeworkState.open);
      expect(hw('b', due: now.subtract(const Duration(hours: 1))).stateAt(now), HomeworkState.late);
      expect(hw('c', due: now.subtract(const Duration(hours: 1)), answered: now).stateAt(now), HomeworkState.answered);
      final done = hw('d', answered: now, reviewed: now);
      expect(done.stateAt(now), HomeworkState.reviewed);
      expect(done.canAnswer, isFalse);
      expect(hw('e', answered: now).canAnswer, isTrue); // may answer again until reviewed
      expect(homeworkStateText(HomeworkState.late, ar: true), 'متأخر');
    });

    test('late first, then open by due date, then answered, then reviewed', () {
      final list = sortHomework([
        hw('reviewed', answered: now, reviewed: now),
        hw('open-far', due: now.add(const Duration(days: 5))),
        hw('answered', answered: now),
        hw('open-near', due: now.add(const Duration(days: 1))),
        hw('late', due: now.subtract(const Duration(days: 1))),
        hw('no-date'),
      ], now);
      expect(list.map((h) => h.id), ['late', 'open-near', 'open-far', 'no-date', 'answered', 'reviewed']);
    });

    test('read from the server row', () {
      final h = Homework.fromJson({
        'id': 'h1',
        'tutor_id': 't',
        'tutor_name': 'Sara',
        'kind': 'before_lesson',
        'title': 'Read page 4',
        'due_at': '2026-12-20T09:00:00Z',
        'answer_files': ['homework/u/h1/a.jpg'],
      })!;
      expect(h.beforeLesson, isTrue);
      expect(h.answerFiles.single, 'homework/u/h1/a.jpg');
      expect(h.due, isNotNull);
      expect(Homework.fromJson({'title': 'no id'}), isNull);
      expect(Homework.fromJson({'id': 'h2', 'tutor_id': 't', 'title': 'x'})!.beforeLesson, isFalse);
      expect(maxAnswerPhotos, 6);
    });

    test('the workspace reads its lessons, homework and cards; a missing part is empty', () {
      final w = Workspace.fromJson({
        'lessons': [
          {'id': 'l1', 'starts_at': '2026-12-10T09:00:00Z', 'has_notes': true, 'has_board': false, 'files': 2},
          {'nothing': 1},
        ],
        'homework': [
          {'id': 'h1', 'tutor_id': 't', 'title': 'x'}
        ],
        'cards': {'total': 12, 'due': 3},
      });
      expect(w.lessons.length, 1);
      expect(w.lessons.single.hasNotes, isTrue);
      expect(w.homework.length, 1);
      expect(w.cardsTotal, 12);
      expect(w.cardsDue, 3);
      final empty = Workspace.fromJson(null);
      expect(empty.lessons, isEmpty);
      expect(empty.cardsTotal, 0);
    });
  });

  group('Batch 9 (14.3): the PDF', () {
    test('notes pages are cut between lines, never inside one', () {
      expect(pageBreaks([10, 10, 10, 10, 10], 25), [2, 4]);
      expect(pageBreaks([40, 10], 25), [1]); // a line taller than a page sits alone
      expect(pageBreaks([], 25), isEmpty);
      expect(pdfFileName(12), 'dars-lesson-12.pdf');
      expect(pdfFileName(0), 'dars-lesson.pdf');
    });
  });

  group('Batch 9: the lesson room', () {
    tearDown(() {
      final v = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      v.resetPhysicalSize();
      v.resetDevicePixelRatio();
    });

    Widget room(FakeHub hub, {required bool tutor}) => LessonRoomScreen(
          room: 'lesson-test',
          video: true,
          iAmTutor: tutor,
          transport: hub.join(),
          callBuilder: (k) => Container(key: k, color: Colors.black),
        );

    testWidgets('typing in the notes tab sends the notes to the other side', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      final hub = FakeHub();
      await tester.pumpWidget(MaterialApp(home: room(hub, tutor: true)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-tab-notes')), findsOneWidget);
      await tester.tap(find.byKey(const Key('room-tab-notes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-notes')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('room-notes')), 'x = 2');
      await tester.tap(find.byKey(const Key('notes-sym-²')));
      await tester.pump(const Duration(milliseconds: 500));
      final sent = [
        for (final m in hub.log)
          for (final o in (m['ops'] as List? ?? const [])) o as Map
      ].where((o) => o['o'] == 'notes').toList();
      expect(sent, isNotEmpty);
      expect(sent.last['t'], contains('x = 2'));
      expect(sent.last['t'], contains('²'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the practice room has no call: a note in its place, and an end button', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(home: LessonRoomScreen.practiceRoom(ar: false)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('practice-call-note')), findsOneWidget);
      expect(find.byKey(const Key('practice-leave')), findsOneWidget);
      expect(find.byKey(const Key('room-normal-call')), findsNothing);
      expect(find.byKey(const Key('room-board-canvas')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
