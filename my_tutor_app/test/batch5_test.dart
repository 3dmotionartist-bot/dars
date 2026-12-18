import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/student/tutor_profile_screen.dart';
import 'package:my_tutor_app/services/after_lesson.dart';
import 'package:my_tutor_app/widgets/common.dart';
import 'package:my_tutor_app/widgets/rate_lesson_sheet.dart';

Lesson _lesson(String id, DateTime start,
        {LessonStatus status = LessonStatus.delivered, int minutes = 60, bool reviewed = false, String state = '', String summary = ''}) =>
    Lesson(
      id: id,
      tutor: MockData.tutors.first,
      studentName: const L('سارة', 'Sara'),
      subject: const L('رياضيات', 'Math'),
      start: start,
      minutes: minutes,
      online: true,
      status: status,
      price: 8,
      reviewed: reviewed,
      state: state,
      summary: summary,
    );

void main() {
  final now = DateTime(2026, 12, 16, 12, 0);

  group('Batch 5 (6.3): which lesson to ask about', () {
    test('the student is asked about the newest ended lesson that is not rated', () {
      final a = _lesson('a', now.subtract(const Duration(hours: 5)));
      final b = _lesson('b', now.subtract(const Duration(hours: 2)));
      final rated = _lesson('r', now.subtract(const Duration(hours: 1, minutes: 30)), reviewed: true);
      final running = _lesson('run', now.subtract(const Duration(minutes: 30)), status: LessonStatus.upcoming);
      final old = _lesson('old', now.subtract(const Duration(days: 8)));
      final disputed = _lesson('d', now.subtract(const Duration(hours: 1, minutes: 10)), state: 'disputed');
      final noShow = _lesson('n', now.subtract(const Duration(hours: 1, minutes: 20)), state: 'no_show');
      final cancelled = _lesson('c', now.subtract(const Duration(hours: 1, minutes: 5)), status: LessonStatus.cancelled);
      expect(lessonToRate([a, b, rated, running, old, disputed, noShow, cancelled], now)?.id, 'b');
      // a lesson that ended but is not marked delivered yet still counts
      final ended = _lesson('e', now.subtract(const Duration(hours: 1, minutes: 5)), status: LessonStatus.upcoming);
      expect(lessonToRate([a, ended], now)?.id, 'e');
      expect(lessonToRate([rated, running, old], now), isNull);
    });

    test('"Later" asks again 24 hours after the lesson end (tester 18 Dec: same time as the push)', () {
      final b = _lesson('b', now.subtract(const Duration(hours: 2)));
      expect(lessonToRate([b], now, later: {'b': now.subtract(const Duration(minutes: 30))}), isNull);
      // ended 25 hours ago, put off right after it ended: asked again now
      final c = _lesson('c', now.subtract(const Duration(hours: 26)));
      expect(lessonToRate([c], now, later: {'c': now.subtract(const Duration(hours: 24, minutes: 50))})?.id, 'c');
    });

    test('the tutor is asked for the summary from 10 minutes to 3 days after the end', () {
      final fresh = _lesson('f', now.subtract(const Duration(minutes: 90))); // ended 30 minutes ago
      final done = _lesson('s', now.subtract(const Duration(hours: 3)), summary: 'Fractions');
      final tooOld = _lesson('o', now.subtract(const Duration(days: 4)));
      final justEnded = _lesson('j', now.subtract(const Duration(minutes: 63)));
      expect(lessonToSummarize([fresh, done, tooOld], now)?.id, 'f');
      expect(lessonToSummarize([justEnded], now), isNull); // ended 3 minutes ago
      expect(lessonToSummarize([fresh], now, later: {'f': now}), isNull);
    });
  });

  group('Batch 5 (9.1, 9.2): stats and badges', () {
    test('reads the server row; numbers stay null until there is enough behind them', () {
      final x = TutorExtras.fromRow({
        'id': 't',
        'stats': {'attendance_pct': 96, 'lessons_per_student': '4.5', 'response_minutes': null},
        'badges': [
          {'code': 'clear', 'n': 7},
          {'code': 'patient', 'n': 3},
        ],
      });
      expect(x.attendancePct, 96);
      expect(x.lessonsPerStudent, 4.5);
      expect(x.responseMinutes, isNull);
      expect(x.hasStats, isTrue);
      expect(x.badges.map((b) => '${b.code}:${b.n}'), ['clear:7', 'patient:3']);
      final empty = TutorExtras.fromRow({'id': 't', 'stats': {}, 'badges': []});
      expect(empty.hasStats, isFalse);
      expect(empty.badges, isEmpty);
    });

    test('reply time in words', () {
      expect(responseText(3, false), 'Replies within 5 minutes');
      expect(responseText(18, false), 'Replies within 20 minutes');
      expect(responseText(60, false), 'Replies within an hour');
      expect(responseText(95, true), 'يرد خلال ساعتين');
      expect(responseText(300, false), 'Replies within 5 hours');
      expect(responseText(2000, true), 'يرد خلال يوم');
    });

    test('badge names come from the server list, then the suggested list, then the code', () {
      const server = [ReviewBadge('clear', L('واضح جداً', 'Very clear'))];
      expect(badgeName('clear', server).en, 'Very clear');
      expect(badgeName('patient', server).ar, 'صبور');
      expect(badgeName('xyz', server).en, 'xyz');
      expect(defaultBadges.length, 7);
    });

    testWidgets('profile shows the stats and the badges with counts', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: TutorExtrasView(
            extras: TutorExtras(attendancePct: 98, lessonsPerStudent: 4, responseMinutes: 25, badges: [TutorBadge('clear', 5)]),
          ),
        ),
      ));
      expect(find.byKey(const Key('tutor-stats')), findsOneWidget);
      expect(find.text('Attends 98% of lessons'), findsOneWidget);
      expect(find.text('4 lessons per student'), findsOneWidget);
      expect(find.text('Replies within 25 minutes'), findsOneWidget);
      expect(find.text('Explains clearly · 5'), findsOneWidget);
    });

    testWidgets('the search card shows at most two badges', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TutorCard(tutor: MockData.tutors.first, onTap: () {}, badges: const ['Patient', 'Fun lessons', 'On time']),
          ),
        ),
      ));
      expect(find.text('Patient'), findsOneWidget);
      expect(find.text('Fun lessons'), findsOneWidget);
      expect(find.text('On time'), findsNothing);
    });
  });

  group('Batch 5 (6.3): the rating sheet', () {
    testWidgets('one tap on a star sends the rating, then badges (max 3) and a comment', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rated = <int>[];
      List<String>? sentBadges;
      String? sentComment;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RateLessonSheet(
            lesson: _lesson('x', now.subtract(const Duration(hours: 2))),
            onRate: (s) async {
              rated.add(s);
              return true;
            },
            onDetails: (s, b, c) async {
              sentBadges = b;
              sentComment = c;
              return true;
            },
          ),
        ),
      ));
      expect(find.byKey(const Key('badge-clear')), findsNothing);
      await tester.tap(find.byKey(const Key('rate-star-4')));
      await tester.pumpAndSettle();
      expect(rated, [4]);
      expect(find.text('Thanks! Your rating is sent'), findsOneWidget);
      for (final c in ['clear', 'patient', 'fun', 'on_time']) {
        await tester.tap(find.byKey(Key('badge-$c')));
        await tester.pump();
      }
      FilterChip chip(String c) => tester.widget<FilterChip>(find.byKey(Key('badge-$c')));
      expect(chip('clear').selected, isTrue);
      expect(chip('fun').selected, isTrue);
      expect(chip('on_time').selected, isFalse); // a fourth is refused
      await tester.pump(const Duration(seconds: 4));
      await tester.enterText(find.byKey(const Key('rate-comment')), '  Great lesson  ');
      await tester.tap(find.byKey(const Key('rate-send')));
      await tester.pumpAndSettle();
      expect(sentBadges, unorderedEquals(['clear', 'patient', 'fun']));
      expect(sentComment, 'Great lesson');
    });

    testWidgets('if the rating could not be sent, the stars go back', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RateLessonSheet(
            lesson: _lesson('x', now.subtract(const Duration(hours: 2))),
            onRate: (s) async => false,
            onDetails: (s, b, c) async => true,
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('rate-star-5')));
      await tester.pumpAndSettle();
      expect(find.text('How was the lesson?'), findsOneWidget);
      expect(find.byKey(const Key('badge-clear')), findsNothing);
    });

    testWidgets('opened again, it starts on the badges with what was given', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RateLessonSheet(
            lesson: _lesson('x', now.subtract(const Duration(hours: 2))),
            initialStars: 5,
            initialBadges: const ['patient'],
            initialComment: 'Thanks',
            onRate: (s) async => true,
            onDetails: (s, b, c) async => true,
          ),
        ),
      ));
      expect(tester.widget<FilterChip>(find.byKey(const Key('badge-patient'))).selected, isTrue);
      expect(find.text('Thanks'), findsOneWidget);
    });
  });
}
