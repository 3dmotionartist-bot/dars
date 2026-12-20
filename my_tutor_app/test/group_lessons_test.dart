// Feature 6 (21 Dec 2026): group lessons (2 to 6 students).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/group/group_logic.dart';
import 'package:my_tutor_app/group/group_screens.dart';

String _src(String path) => File(path).readAsStringSync();

Map<String, dynamic> _g({
  String status = 'open',
  int capacity = 4,
  int taken = 1,
  int paid = 1,
  int min = 2,
  bool ahead = false,
  bool tutor = false,
  Map<String, dynamic>? seat,
  DateTime? start,
  DateTime? cutoff,
}) {
  final s = start ?? DateTime.now().add(const Duration(days: 2));
  return {
    'id': 'g1', 'number': 7, 'tutor_id': 't1', 'tutor_name': 'Samer', 'subject_id': 'math', 'subject_ar': 'الرياضيات', 'subject_en': 'Math',
    'title': 'Algebra revision', 'starts_at': s.toUtc().toIso8601String(), 'duration_min': 60, 'capacity': capacity, 'min_students': min,
    'price': 8, 'status': status, 'cutoff_at': (cutoff ?? s.subtract(const Duration(hours: 6))).toUtc().toIso8601String(),
    'seats_taken': taken, 'seats_paid': paid, 'going_ahead': ahead, 'is_tutor': tutor, 'my_seat': seat,
  };
}

void main() {
  group('booking rules', () {
    final now = DateTime.now();
    test('an open group with free seats can be booked', () {
      expect(bookingBlock(GroupLesson(_g()), now, ar: false), isNull);
    });
    test('full, closed after the check time, already booked, or the tutor\'s own: no Book button', () {
      expect(bookingBlock(GroupLesson(_g(taken: 4)), now, ar: false), 'This lesson is full.');
      expect(bookingBlock(GroupLesson(_g(cutoff: now.subtract(const Duration(minutes: 1)))), now, ar: false), 'Booking is closed.');
      expect(bookingBlock(GroupLesson(_g(status: 'confirmed', cutoff: now.subtract(const Duration(hours: 1)))), now, ar: false), isNull,
          reason: 'a group that goes ahead stays bookable until the start while seats are free');
      expect(bookingBlock(GroupLesson(_g(seat: {'lesson_id': 'l1', 'status': 'confirmed'})), now, ar: false), contains('have a seat'));
      expect(bookingBlock(GroupLesson(_g(seat: {'lesson_id': 'l1', 'status': 'cancelled'})), now, ar: false), isNull,
          reason: 'a cancelled seat can be booked again');
      expect(bookingBlock(GroupLesson(_g(tutor: true)), now, ar: false), 'This is your lesson.');
      expect(bookingBlock(GroupLesson(_g(status: 'cancelled')), now, ar: true), 'الحجز مغلق.');
    });
    test('the state line: needs N more, minimum reached, going ahead, cancelled', () {
      expect(groupStateText(GroupLesson(_g(paid: 0, min: 2)), ar: false), 'Needs 2 more students');
      expect(groupStateText(GroupLesson(_g(paid: 1, min: 2)), ar: false), 'Needs 1 more student');
      expect(groupStateText(GroupLesson(_g(paid: 2, min: 2, ahead: true)), ar: false), 'Minimum reached');
      expect(groupStateText(GroupLesson(_g(status: 'confirmed')), ar: true), 'قائم في موعده');
      expect(groupStateText(GroupLesson(_g(status: 'cancelled')), ar: false), 'Cancelled');
      expect(seatsText(GroupLesson(_g(taken: 3, capacity: 6)), ar: false), '3 of 6 seats taken');
    });
  });

  group('the tutor\'s form', () {
    final now = DateTime(2026, 12, 21, 10);
    String? p({String? subject = 'math', DateTime? start, int minutes = 60, int cap = 4, int min = 2, double price = 8}) => groupFormProblem(
        subjectId: subject, start: start ?? now.add(const Duration(days: 1)), minutes: minutes, capacity: cap, minStudents: min, price: price, now: now, ar: false);
    test('a good form passes', () => expect(p(), isNull));
    test('each mistake has its own message', () {
      expect(p(subject: null), 'Choose the subject.');
      expect(p(start: now.add(const Duration(hours: 5))), 'Choose a time at least 7 hours from now.', reason: 'before the 6-hour check time');
      expect(p(cap: 7), 'Seats: between 2 and 6.');
      expect(p(cap: 1), 'Seats: between 2 and 6.');
      expect(p(cap: 3, min: 4), 'Fewest students: between 2 and 3.');
      expect(p(price: 0), 'Set the price per student.');
      expect(p(minutes: 10), 'A lesson lasts 20 to 180 minutes.');
    });
  });

  group('room logic', () {
    test('the tutor gets one alarm per group lesson, one-to-one lessons are kept', () {
      final ls = [('a', 'g1'), ('b', 'g1'), ('c', ''), ('d', 'g2'), ('e', 'g1'), ('f', '')];
      expect(oneAlarmPerGroup(ls, (x) => x.$2).map((x) => x.$1).toList(), ['a', 'c', 'd', 'f']);
    });
    test('chat messages are merged once each, in the server\'s order', () {
      final have = [
        {'id': 1, 'body': 'a'},
        {'id': 3, 'body': 'c'},
      ];
      final out = mergeGroupMessages(have, [
        {'id': 2, 'body': 'b'},
        {'id': 3, 'body': 'c'},
      ]);
      expect(out.map((m) => m['body']).join(), 'abc');
      expect(lastMessageId(out), 3);
      expect(lastMessageId(const []), 0);
    });
    test('what to pull from the media server: the others\' new tracks only', () {
      final peers = [
        {'user_id': 't1', 'session_id': 'sessT', 'tracks': [{'trackName': 'video'}, {'trackName': 'audio'}]},
        {'user_id': 'me', 'session_id': 'sessMe', 'tracks': [{'trackName': 'video'}]},
        {'user_id': 's2', 'session_id': 'sessS2', 'tracks': [{'trackName': 'audio'}]},
      ];
      final want = tracksToPull(peers, {'sessT/video'}, me: 'me');
      expect(want.map((t) => t.key).toList(), ['sessT/audio', 'sessS2/audio']);
      expect(tracksGone(peers, {'sessT/video', 'sessOld/video'}), {'sessOld/video'}, reason: 'someone who left or joined again with a new session');
    });
    test('the video grid', () {
      expect(gridColumns(1, wide: false), 1);
      expect(gridColumns(2, wide: false), 1);
      expect(gridColumns(3, wide: false), 2);
      expect(gridColumns(7, wide: true), 4);
    });
  });

  group('screens', () {
    testWidgets('the card shows the subject, seats, price and state', (t) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: GroupLessonCard(g: GroupLesson(_g(taken: 2, paid: 1))))));
      expect(find.text('Algebra revision'), findsOneWidget);
      expect(find.text('2 of 4 seats taken'), findsOneWidget);
      expect(find.text('Needs 1 more student'), findsOneWidget);
      expect(find.text(r'$8'), findsOneWidget);
    });

    test('entry points show only while Admin has group lessons on', () {
      final home = _src('lib/screens/student/home_screen.dart');
      expect(home, contains('if (app.groupLessonsOn)'));
      expect(home, contains("Key('home-group-lessons')"));
      final dash = _src('lib/screens/tutor/tutor_dashboard_screen.dart');
      expect(dash, contains('if (app.groupLessonsOn)'));
      expect(dash, contains("Key('tutor-group-lessons')"));
    });

    test('a seat opens the group room; it can be cancelled but not moved', () {
      final state = _src('lib/state/app_state.dart');
      expect(state, contains('if (l.groupId.isNotEmpty) return openGroupRoom(l.groupId);'));
      expect(state, contains('oneAlarmPerGroup(tutorLessons, (l) => l.groupId)'));
      final card = _src('lib/screens/student/lessons_screen.dart');
      expect(card, contains('if (b.reschedule && l.groupId.isEmpty)'));
      expect(_src('lib/data/backend.dart'), contains("groupId: '\${r['group_id'] ?? ''}'"));
    });

    test('the room: private channel, chat through the server (contact filter), video through the edge function', () {
      final be = _src('lib/group/group_backend.dart');
      expect(be, contains("liveChannel('dars-room-group-\$id', mode: LiveMode.fallback)"));
      expect(be, contains("db.rpc('send_group_message'"));
      expect(be, contains("db.functions.invoke('group-call'"));
      final call = _src('lib/group/group_call.dart');
      expect(call, contains("'action': 'publish'"));
      expect(call, contains('GroupCallState.notSetUp'), reason: 'no Cloudflare yet: the board and chat keep working');
      expect(call, isNot(contains('CF_REALTIME')), reason: 'the Cloudflare key never reaches the app');
    });
  });
}
