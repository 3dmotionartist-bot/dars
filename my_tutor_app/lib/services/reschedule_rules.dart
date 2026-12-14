import '../data/models.dart';

/// Round I1 (1.4): moving a booked lesson to another day AND time. The server checks everything again
/// (`reschedule_lesson`); these rules only decide what the student is offered and why a button is off.
enum RescheduleBlock { none, notice, limit }

/// Why "Change time" cannot be used now ([RescheduleBlock.none] = it can).
/// [noticeHours]: the tutor's notice period; [count]: moves already made; [max]: owner's limit (`max_reschedules`).
RescheduleBlock rescheduleBlock({required DateTime start, required DateTime now, required int noticeHours, required int count, required int max}) {
  if (count >= max) return RescheduleBlock.limit;
  if (now.isAfter(start.subtract(Duration(hours: noticeHours)))) return RescheduleBlock.notice;
  return RescheduleBlock.none;
}

/// The tutor's schedule without the lesson being moved, so its own time does not block the times next to it
/// (a 60-minute lesson can move 30 minutes later).
TutorSchedule scheduleWithout(TutorSchedule s, DateTime start, int minutes) {
  final end = start.add(Duration(minutes: minutes));
  return TutorSchedule(
    tzOffset: s.tzOffset,
    periods: s.periods,
    startStep: s.startStep,
    busy: [
      for (final b in s.busy)
        if (!(b.start.isAtSameMomentAs(start) && b.end.isAtSameMomentAs(end))) b,
    ],
  );
}
