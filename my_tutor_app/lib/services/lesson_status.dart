/// Session 2 leftovers (9, 10). Small rules about lessons, kept apart so they can be tested alone.
library;

import '../data/models.dart';

/// Minutes after a lesson's end while its call stays open (the server's call window default, CallWindow).
const lessonGraceMinutes = 10;

/// A confirmed lesson whose time is over. The server marks it delivered by itself 24 hours later (so the
/// student can still report it), so until then it is still "confirmed": it showed in Upcoming with Join for
/// hours. A request the tutor has not answered is never "ended" here (it lapses on its own).
bool lessonEnded(Lesson l, DateTime now, {int graceMinutes = lessonGraceMinutes}) =>
    l.status == LessonStatus.upcoming &&
    !l.awaitingTutor &&
    now.isAfter(l.start.add(Duration(minutes: l.minutes + graceMinutes)));

/// Lessons still ahead (or running): confirmed and not ended.
bool lessonAhead(Lesson l, DateTime now) => l.status == LessonStatus.upcoming && !lessonEnded(l, now);

/// "Ended" label of such a lesson (it waits for the server to mark it delivered).
String endedLabel(bool ar) => ar ? 'انتهى' : 'Ended';

/// The server lets a tutor give homework, see the workspace and add cards only to a student with at least one
/// lesson that was not cancelled (taught_together). "New homework" for a student whose only lesson was
/// cancelled was offered and then refused with "Not your student".
bool canTeachStudent(StudentSummary s) => s.lessons.any((l) => l.status != LessonStatus.cancelled);
