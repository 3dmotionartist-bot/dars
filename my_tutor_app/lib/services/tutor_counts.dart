/// Session 2 (9): a booking the tutor has not accepted yet is not money or a lesson yet. The tutor's dashboard
/// counted it in "This month", and "My students" showed it as "Confirmed".
library;

import '../data/models.dart';

/// Money still to come from lessons that are booked and accepted (what the tutor gets after Dars' share).
double pendingEarnings(Iterable<Lesson> lessons) => lessons
    .where((l) => l.status == LessonStatus.upcoming && !l.awaitingTutor)
    .fold(0.0, (s, l) => s + l.price - l.commission);

/// One summary per student, from the tutor's lessons. [keyOf] is who the lesson is with.
List<StudentSummary> studentSummaries(Iterable<Lesson> tutorLessons, DateTime now, String Function(Lesson) keyOf) {
  final by = <String, List<Lesson>>{};
  for (final l in tutorLessons) {
    by.putIfAbsent(keyOf(l), () => []).add(l);
  }
  final list = <StudentSummary>[];
  by.forEach((id, ls) {
    ls.sort((a, b) => a.start.compareTo(b.start));
    final ahead = ls.where((l) => l.status == LessonStatus.upcoming && l.start.isAfter(now.subtract(Duration(minutes: l.minutes))));
    final upcoming = ahead.where((l) => !l.awaitingTutor).toList();
    final requests = ahead.where((l) => l.awaitingTutor).length;
    final done = ls.where((l) => l.status == LessonStatus.delivered).toList();
    list.add(StudentSummary(
      id: id,
      name: ls.first.studentName,
      lessons: ls,
      completed: done.length,
      upcoming: upcoming.length,
      pendingPayment: ls.where((l) => l.status == LessonStatus.pending).length,
      cancelled: ls.where((l) => l.status == LessonStatus.cancelled).length,
      next: upcoming.isEmpty ? null : upcoming.first,
      last: done.isEmpty ? null : done.last,
      earned: done.fold(0.0, (s, l) => s + l.price - l.commission),
      requests: requests,
    ));
  });
  list.sort((a, b) {
    if ((a.next == null) != (b.next == null)) return a.next == null ? 1 : -1;
    if (a.next != null) return a.next!.start.compareTo(b.next!.start);
    return (b.last?.start ?? DateTime(2000)).compareTo(a.last?.start ?? DateTime(2000));
  });
  return list;
}
