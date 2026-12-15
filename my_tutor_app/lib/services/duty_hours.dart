/// Batch 10 (14.7): «ساعات المناوبة», a tutor's duty hours for live help.
///
/// In these weekly hours live-help requests reach the tutor by themselves, as if "I'm available now" were on.
/// Do-not-disturb still pauses them. The server decides who gets each request (tutor_on_duty); the app uses the
/// same rule to show the requests and the dashboard text.
///
/// No Flutter widgets here: tested in test/batch10_test.dart.
library;

import '../data/models.dart' show WorkPeriod;

/// The duty period [local] falls in (the tutor's own clock), or null.
WorkPeriod? dutyPeriodAt(List<WorkPeriod> periods, DateTime local) {
  final day = local.weekday % 7; // Dart: Monday 1 … Sunday 7; ours: Sunday 0 … Saturday 6
  final m = local.hour * 60 + local.minute;
  for (final p in periods) {
    if (p.weekday == day && m >= p.start && m < p.end) return p;
  }
  return null;
}

bool onDutyAt(List<WorkPeriod> periods, DateTime local) => dutyPeriodAt(periods, local) != null;

/// When the current duty period ends (the tutor's own clock), or null when not on duty.
DateTime? dutyEndsAt(List<WorkPeriod> periods, DateTime local) {
  final p = dutyPeriodAt(periods, local);
  if (p == null) return null;
  return DateTime(local.year, local.month, local.day).add(Duration(minutes: p.end));
}

/// Live-help requests reach me now: "available" is on, or I am on duty, and do-not-disturb is not running.
bool liveHelpOn({required bool switchedOn, required bool onDuty, DateTime? dndUntil, required DateTime now}) {
  final dnd = dndUntil != null && dndUntil.isAfter(now);
  if (dnd) return false;
  return switchedOn || onDuty;
}
