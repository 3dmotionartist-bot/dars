// Night session 24 Dec 2026 on build 103 (group + one-to-one lesson): 6 fixes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/group/group_logic.dart';
import 'package:my_tutor_app/services/reminder_plan.dart' show lessonStartText;

String _src(String path) => File(path).readAsStringSync();

void main() {
  test('1 (G.5): a group-call function that is not deployed means "not set up yet"', () {
    expect(groupCallRefusal(404, {'code': 'NOT_FOUND', 'message': 'Requested function was not found'}), {'error': 'not_set_up'});
    expect(groupCallRefusal(404, null), {'error': 'not_set_up'});
    expect(groupCallRefusal(503, {'error': 'not_set_up'}), {'error': 'not_set_up'});
    expect(groupCallRefusal(500, 'oops'), {'error': 'status_500'});
    expect(_src('lib/group/group_backend.dart'), contains('return groupCallRefusal(e.status, e.details);'));
  });

  test('2: the group room button follows one rule for tutor and student (until the end)', () {
    final start = DateTime(2027, 1, 10, 18), end = start.add(const Duration(minutes: 60));
    expect(groupRoomOpen(start, end, start.subtract(const Duration(minutes: 16))), isFalse);
    expect(groupRoomOpen(start, end, start.subtract(const Duration(minutes: 15))), isTrue);
    expect(groupRoomOpen(start, end, end.subtract(const Duration(minutes: 1))), isTrue);
    expect(groupRoomOpen(start, end, end), isFalse);
    expect(groupRoomOpen(start, end, end.add(const Duration(hours: 1))), isFalse);
    final s = _src('lib/group/group_screens.dart');
    expect(s, isNot(contains('g.end.add(const Duration(hours: 2))')));
  });

  test('3: after Mark delivered the real seats show, done buttons hide', () {
    final g = GroupLesson({'capacity': 3, 'seats_taken': 0, 'seats_booked': 3, 'seats_confirmed': 0, 'summary_written': true, 'status': 'done'});
    expect(seatsText(g, ar: false), '3 of 3 seats taken');
    expect(g.seatsToDeliver, 0);
    expect(g.summaryWritten, isTrue);
    expect(g.live, isFalse);
    final old = GroupLesson({'capacity': 3, 'seats_taken': 2});
    expect(seatsText(old, ar: false), '2 of 3 seats taken');
    expect(old.seatsToDeliver, -1); // older server: Mark delivered stays as before
    final s = _src('lib/group/group_screens.dart');
    expect(s, contains('started && g.live && g.seatsToDeliver != 0'));
    expect(s, contains("!g.summaryWritten"));
    final sql = _src('../my_tutor_backend/supabase/migrations/20261225000060_group_after_delivered.sql');
    expect(sql, contains("'seats_booked'"));
    expect(sql, contains("update group_lessons set status = 'done' where id = g.id"));
  });

  test('4: Open on YouTube comes first and the panel scrolls; WebView must be switched on', () {
    final s = _src('lib/room/room_video.dart');
    expect(s, contains("Key('room-yt-open-first')"));
    expect(s, contains('Center(child: SingleChildScrollView(child: _noPlayer(ar, v)))'));
    expect(_src('android_src/MainActivity.kt'), contains('applicationInfo?.enabled == true'));
  });

  test('5: "starts now" only at the start; 10 minutes early says so', () {
    final start = DateTime(2027, 1, 10, 14, 30);
    expect(lessonStartText(start, start.subtract(const Duration(minutes: 10)), ar: false).title, 'Your lesson starts in 10 minutes');
    expect(lessonStartText(start, start.subtract(const Duration(minutes: 10)), ar: true).title, 'درسك يبدأ بعد 10 دقائق');
    expect(lessonStartText(start, start.subtract(const Duration(seconds: 40)), ar: false).title, 'Your lesson starts now');
    expect(lessonStartText(start, start.add(const Duration(minutes: 2)), ar: false).title, 'Your lesson starts now');
    expect(_src('lib/services/local_alarms.dart'), contains("lessonStartText(a.at, DateTime.now(), ar: _lastAr)"));
    expect(_src('android_src/DarsMessagingService.kt'), contains('startTitle(d["starts_at"], ar)'));
  });

  test('6: the booking screen keeps the amounts from the moment Book is pressed', () {
    final s = _src('lib/screens/student/booking_screen.dart');
    expect(s, contains('final balanceUsed = _sentBalanceUsed ??'));
    expect(s, contains('_sentBalanceUsed = balanceUsed;'));
  });
}
