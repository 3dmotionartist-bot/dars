/// When the call buttons of a chat work (Round I1b, 1.2): only while a booked lesson between the two
/// people is running (start → end + grace), unless the admin switched "Calls in chat" to "Any time".
/// The server checks the same rule on every call message, so this only decides what the buttons show.
class CallWindow {
  const CallWindow({required this.allowed, this.anytime = false, this.endsAt, this.nextStartsAt, this.graceMinutes = 10});

  final bool allowed;
  final bool anytime;

  /// End of the running lesson (calls stay open for [graceMinutes] after it).
  final DateTime? endsAt;

  /// Start of the next paid lesson in this chat, if any.
  final DateTime? nextStartsAt;
  final int graceMinutes;

  /// Before the first answer, or with a server that does not have the rule yet: buttons work as before
  /// (the server still refuses a call outside the lesson).
  static const unknown = CallWindow(allowed: true, anytime: true);

  static DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

  factory CallWindow.fromJson(Map<String, dynamic> j) => CallWindow(
        allowed: j['allowed'] == true,
        anytime: j['anytime'] == true,
        endsAt: _time(j['ends_at']),
        nextStartsAt: _time(j['next_starts_at']),
        graceMinutes: (j['grace_minutes'] as num?)?.toInt() ?? 10,
      );

  /// When the answer can change by itself: the next lesson starts, or the running one closes.
  DateTime? nextChange(DateTime now) {
    if (anytime) return null;
    if (allowed && endsAt != null) return endsAt!.add(Duration(minutes: graceMinutes));
    if (!allowed && nextStartsAt != null && nextStartsAt!.isAfter(now)) return nextStartsAt;
    return null;
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// The grey call button's explanation: "Calls open at the lesson time" + the next lesson's time.
String callsClosedText(CallWindow w, {required bool ar, DateTime? now}) {
  final head = ar ? 'المكالمات تُفتح في وقت الدرس' : 'Calls open at the lesson time';
  final n = w.nextStartsAt;
  // Batch 2-fix: "upcoming" — right after a lesson, "no booked lesson" sounded wrong.
  if (n == null) return ar ? '$head. لا يوجد درس قادم محجوز مع هذا الشخص.' : '$head. You have no upcoming lesson with this person.';
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final day = DateTime(n.year, n.month, n.day);
  // Build 107 (16): 12-hour time with AM/PM (ص/م), like the rest of the app; it showed 18:30
  final hm = '${n.hour % 12 == 0 ? 12 : n.hour % 12}:${_two(n.minute)} ${n.hour < 12 ? (ar ? 'ص' : 'AM') : (ar ? 'م' : 'PM')}';
  final diff = day.difference(today).inDays;
  final when = diff == 0
      ? (ar ? 'اليوم $hm' : 'today $hm')
      : diff == 1
          ? (ar ? 'غداً $hm' : 'tomorrow $hm')
          : '${n.year}-${_two(n.month)}-${_two(n.day)} $hm';
  return ar ? '$head. الدرس القادم: $when' : '$head. Next lesson: $when';
}

/// Shown in the call when the lesson time is over (the call is not dropped at once).
String lessonEndedText(int graceMinutes, {required bool ar}) => ar
    ? 'انتهى وقت الدرس. ستُغلق المكالمة بعد $graceMinutes دقائق.'
    : 'The lesson time is over. The call will close in $graceMinutes minutes.';
