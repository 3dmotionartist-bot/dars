import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/backend.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart' show freeStartsOn;
import 'package:my_tutor_app/services/reschedule_rules.dart';

void main() {
  group('Batch 6 (12.2): the start-time step', () {
    test('only 15, 30 and 60 are kept; anything else falls back to whole hours', () {
      expect(scheduleStep(15), 15);
      expect(scheduleStep(30), 30);
      expect(scheduleStep(60), 60);
      expect(scheduleStep(null), 60);
      expect(scheduleStep(20), 60);
      expect(scheduleStep('30'), 30); // a text value from the server is read too
      expect(scheduleStep('45'), 60);
    });

    test('whole hours count from the working period\'s own start (unchanged rule)', () {
      expect(startMinutes(9 * 60 + 10, 12 * 60, 60, 60), [550, 610]); // 9:10 and 10:10
      expect(startMinutes(9 * 60, 12 * 60, 60, 60), [540, 600, 660]);
    });

    test('half hours and quarter hours sit on the clock grid', () {
      expect(startMinutes(9 * 60, 11 * 60, 60, 30), [540, 570, 600]);
      expect(startMinutes(9 * 60, 10 * 60 + 30, 60, 15), [540, 555, 570, 585, 600, 615, 630].where((m) => m + 60 <= 630).toList());
    });

    test('a period that starts off the grid rounds up to the next allowed start', () {
      expect(startMinutes(9 * 60 + 10, 11 * 60, 60, 15).first, 9 * 60 + 15);
      expect(startMinutes(9 * 60 + 10, 11 * 60, 60, 30).first, 9 * 60 + 30);
    });

    test('a lesson longer than the period offers nothing', () {
      expect(startMinutes(9 * 60, 9 * 60 + 45, 60, 15), isEmpty);
    });
  });

  group('Batch 6 (12.2): the free times a student sees', () {
    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day + 3);
    final off = day.timeZoneOffset.inMinutes;
    final other = day.add(const Duration(hours: 10));
    TutorSchedule sched(int step) => TutorSchedule(
          tzOffset: off,
          periods: [for (var d = 0; d < 7; d++) WorkPeriod(d, 9 * 60, 12 * 60)],
          busy: [(start: other, end: other.add(const Duration(hours: 1)))],
          startStep: step,
        );
    List<String> free(int step) => freeStartsOn(sched(step), day, 60)
        .where((x) => !x.taken)
        .map((x) => '${x.time.hour}:${x.time.minute.toString().padLeft(2, '0')}')
        .toList();

    test('whole hours: same as before', () {
      expect(free(60), ['9:00', '11:00']);
    });
    test('half hours: every free half-hour start that fits around the 10:00 lesson', () {
      expect(free(30), ['9:00', '11:00']);
      // A 30-minute lesson shows the in-between starts too.
      final short = freeStartsOn(sched(30), day, 30).where((x) => !x.taken).map((x) => x.time.hour * 60 + x.time.minute).toList();
      expect(short, [540, 570, 660, 690]);
    });
    test('quarter hours with a 45-minute lesson', () {
      final q = freeStartsOn(sched(15), day, 45).where((x) => !x.taken).map((x) => x.time.hour * 60 + x.time.minute).toList();
      expect(q, [540, 555, 660, 675]); // 11:15 + 45 min ends exactly at 12:00
    });
    test('moving a lesson keeps the tutor\'s step', () {
      expect(scheduleWithout(sched(15), other, 60).startStep, 15);
    });
  });

  group('Batch 6 (9.5): first-lesson text and record-checked badge', () {
    test('read from the server row', () {
      final t = Backend.tutorFromRow({
        'id': 'a',
        'full_name': 'T',
        'hourly_price': 10,
        'subject_ids': ['math'],
        'first_lesson_text': '  We start with a short level check.  ',
        'record_checked': true,
      });
      expect(t.firstLessonText, 'We start with a short level check.');
      expect(t.recordChecked, isTrue);
    });
    test('old rows without the new columns still work', () {
      final t = Backend.tutorFromRow({'id': 'b', 'full_name': 'T', 'hourly_price': 10, 'subject_ids': ['math']});
      expect(t.firstLessonText, '');
      expect(t.recordChecked, isFalse);
    });
  });

  test('Batch 6: the screens show and save the new fields', () {
    final profile = File('lib/screens/student/tutor_profile_screen.dart').readAsStringSync();
    expect(profile, contains('t.recordChecked'));
    expect(profile, contains("context.tr('first_lesson_t')"));
    final edit = File('lib/screens/shared/edit_profile_screen.dart').readAsStringSync();
    expect(edit, contains('firstLesson: tutor ? _firstLesson.text : null'));
    final settings = File('lib/screens/tutor/tutor_settings_screen.dart').readAsStringSync();
    expect(settings, contains('updateTutorSettings(startStep: step)'));
    final l10n = File('lib/l10n.dart').readAsStringSync();
    for (final k in ['first_lesson_t', 'record_checked', 'start_times', 'start_step_15', 'start_step_30', 'start_step_60']) {
      expect(l10n, contains("'$k'"), reason: k);
    }
  });
}
