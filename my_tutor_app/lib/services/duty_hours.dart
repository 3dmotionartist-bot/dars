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

/// Session 2 (O.3): what the app sends to set_availability. Whole hours go as p_dnd_hours (understood by the server
/// before session 2); other lengths (30 minutes) as p_dnd_minutes.
Map<String, dynamic> dndArgs({required bool available, required int minutes}) => {
      'p_available': available,
      if (minutes <= 0 || minutes % 60 == 0) 'p_dnd_hours': minutes <= 0 ? 0 : minutes ~/ 60 else 'p_dnd_minutes': minutes,
    };

/// Session 2 (O.3): the do-not-disturb lengths offered on the tutor's dashboard, in minutes.
const dndChoices = [30, 60, 120, 240, 480];

/// "30د" / "1س" (Arabic) or "30m" / "1h".
String dndLabel(int minutes, {required bool ar}) {
  if (minutes < 60) return ar ? '$minutesد' : '${minutes}m';
  final h = minutes ~/ 60;
  return ar ? '$hس' : '${h}h';
}

/// Session 2 (O.1): the line under "I'm available now" on the tutor's dashboard.
/// It says whether live-help requests reach the tutor now, and why.
String availabilityLine({
  required bool switchedOn,
  required bool onDuty,
  DateTime? dutyEnds,
  DateTime? dndUntil,
  required DateTime now,
  required bool ar,
  required String Function(DateTime) clock,
}) {
  if (dndUntil != null && dndUntil.isAfter(now)) {
    // Build 83: do-not-disturb also silences calls (they are listed as missed calls).
    return ar
        ? 'عدم الإزعاج حتى ${clock(dndUntil)}: لا طلبات مباشرة، وتُسكت المكالمات وتظهر كمكالمات فائتة'
        : 'Do not disturb until ${clock(dndUntil)}: no live requests; calls are silenced and listed as missed';
  }
  if (switchedOn) return ar ? 'تصلك الطلبات المباشرة الآن' : 'You receive live requests now';
  if (onDuty) {
    final end = dutyEnds == null ? '' : (ar ? ' حتى ${clock(dutyEnds)}' : ' until ${clock(dutyEnds)}');
    return ar ? 'في المناوبة$end: تصلك الطلبات المباشرة' : 'On duty$end: you receive live requests';
  }
  return ar ? 'لن تصلك طلبات مباشرة' : 'You will not receive live requests';
}
