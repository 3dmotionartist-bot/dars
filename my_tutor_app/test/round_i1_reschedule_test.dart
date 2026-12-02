import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart' show freeStartsOn;
import 'package:my_tutor_app/services/reschedule_rules.dart';

void main() {
  final now = DateTime(2026, 12, 2, 10);

  group('Round I1 (1.4): when "Change time" can be used', () {
    test('well before the lesson, no moves yet: allowed', () {
      expect(rescheduleBlock(start: now.add(const Duration(days: 2)), now: now, noticeHours: 12, count: 0, max: 2), RescheduleBlock.none);
    });
    test('inside the tutor\'s notice period: off, with the reason', () {
      expect(rescheduleBlock(start: now.add(const Duration(hours: 6)), now: now, noticeHours: 12, count: 0, max: 2), RescheduleBlock.notice);
    });
    test('after the owner\'s limit of moves: off', () {
      expect(rescheduleBlock(start: now.add(const Duration(days: 2)), now: now, noticeHours: 12, count: 2, max: 2), RescheduleBlock.limit);
      expect(rescheduleBlock(start: now.add(const Duration(days: 2)), now: now, noticeHours: 12, count: 1, max: 2), RescheduleBlock.none);
    });
    test('a limit of 0 turns moving off', () {
      expect(rescheduleBlock(start: now.add(const Duration(days: 2)), now: now, noticeHours: 0, count: 0, max: 0), RescheduleBlock.limit);
    });
  });

  group('Round I1 (1.4): the free times offered', () {
    // A tutor in my own time zone working 09:00–13:00 every day, with the lesson being moved at 10:00–11:00
    // on day 3 and another student's lesson at 12:00–13:00 that day.
    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day + 3);
    final off = day.timeZoneOffset.inMinutes;
    final mine = day.add(const Duration(hours: 10));
    final other = day.add(const Duration(hours: 12));
    final s = TutorSchedule(
      tzOffset: off,
      periods: [for (var d = 0; d < 7; d++) WorkPeriod(d, 9 * 60, 13 * 60)],
      busy: [
        (start: mine, end: mine.add(const Duration(hours: 1))),
        (start: other, end: other.add(const Duration(hours: 1))),
      ],
    );

    test('the lesson\'s own time no longer blocks the times next to it', () {
      final before = freeStartsOn(s, day, 60).where((x) => !x.taken).map((x) => x.time.hour).toList();
      final after = freeStartsOn(scheduleWithout(s, mine, 60), day, 60).where((x) => !x.taken).map((x) => x.time.hour).toList();
      expect(before, [9, 11]);
      expect(after, [9, 10, 11]);
    });
    test('other people\'s lessons and times outside working hours are never offered', () {
      final free = freeStartsOn(scheduleWithout(s, mine, 60), day, 60).where((x) => !x.taken).map((x) => x.time.hour).toList();
      expect(free.contains(12), isFalse); // booked by someone else
      expect(free.every((h) => h >= 9 && h + 1 <= 13), isTrue); // inside 09–13, same length
    });
  });

  test('Round I1 (1.4): the lesson card opens the day + time picker, not a date-only picker', () {
    final src = File('lib/screens/student/lessons_screen.dart').readAsStringSync();
    expect(src, contains('showRescheduleSheet(context, l)'));
    expect(src.contains('showDatePicker'), isFalse);
  });
}
