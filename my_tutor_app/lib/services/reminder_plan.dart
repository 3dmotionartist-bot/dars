import '../data/models.dart';

/// Batch 4: the pure parts of reminders (6.2), the booked pop-up (6.1) and the get-ready card (12.4), so they
/// can be tested without a phone or a server.

/// One person's reminder settings (server: my_reminder_settings / set_reminder_settings).
class ReminderSettings {
  final bool reminders;
  final List<int> minutes; // minutes before the lesson, largest first
  final bool startRing;
  final bool alarmOn;
  final String alarmSound;
  final String ringSound;
  final bool emailLessons;
  final bool emailReminders;
  final bool emailWeekly;
  final bool hasEmail;
  final bool emailEnabled;
  final List<int> choices;
  final List<String> sounds;

  const ReminderSettings({
    this.reminders = true,
    this.minutes = const [1440, 60, 10],
    this.startRing = true,
    this.alarmOn = true,
    this.alarmSound = 'alarm',
    this.ringSound = 'ringtone',
    this.emailLessons = true,
    this.emailReminders = true,
    this.emailWeekly = true,
    this.hasEmail = false,
    this.emailEnabled = false,
    this.choices = const [5, 10, 15, 30, 60, 120, 1440],
    this.sounds = const ['alarm', 'ringtone', 'notification'],
  });

  static List<int> _ints(Object? v, List<int> d) =>
      v is List ? (v.map((e) => int.tryParse('$e')).whereType<int>().toList()..sort((a, b) => b.compareTo(a))) : d;

  factory ReminderSettings.fromJson(Map<String, dynamic> j) {
    bool b(String k, bool d) => j[k] is bool ? j[k] as bool : d;
    const d = ReminderSettings();
    return ReminderSettings(
      reminders: b('reminders', true),
      minutes: _ints(j['minutes'], d.minutes),
      startRing: b('start_ring', true),
      alarmOn: b('alarm_on', true),
      alarmSound: '${j['alarm_sound'] ?? d.alarmSound}',
      ringSound: '${j['ring_sound'] ?? d.ringSound}',
      emailLessons: b('email_lessons', true),
      emailReminders: b('email_reminders', true),
      emailWeekly: b('email_weekly', true),
      hasEmail: b('has_email', false),
      emailEnabled: b('email_enabled', false),
      choices: _ints(j['choices'], d.choices).reversed.toList(),
      sounds: j['sounds'] is List ? (j['sounds'] as List).map((e) => '$e').toList() : d.sounds,
    );
  }

  ReminderSettings copyWith({
    List<int>? minutes, bool? startRing, bool? alarmOn, String? alarmSound, String? ringSound,
    bool? emailLessons, bool? emailReminders, bool? emailWeekly,
  }) =>
      ReminderSettings(
        reminders: reminders,
        minutes: minutes ?? this.minutes,
        startRing: startRing ?? this.startRing,
        alarmOn: alarmOn ?? this.alarmOn,
        alarmSound: alarmSound ?? this.alarmSound,
        ringSound: ringSound ?? this.ringSound,
        emailLessons: emailLessons ?? this.emailLessons,
        emailReminders: emailReminders ?? this.emailReminders,
        emailWeekly: emailWeekly ?? this.emailWeekly,
        hasEmail: hasEmail,
        emailEnabled: emailEnabled,
        choices: choices,
        sounds: sounds,
      );

  Map<String, dynamic> toJson() => {
        'minutes': minutes,
        'start_ring': startRing,
        'alarm_on': alarmOn,
        'alarm_sound': alarmSound,
        'ring_sound': ringSound,
        'email_lessons': emailLessons,
        'email_reminders': emailReminders,
        'email_weekly': emailWeekly,
      };
}

/// The server's name for a reminder time ('24h', '1h', '10m' as Round D; '30m', '120m'… for the others).
String reminderKind(int m) => m == 1440 ? '24h' : m == 60 ? '1h' : m == 10 ? '10m' : '${m}m';

/// "24 hours", "2 hours", "1 hour", "30 minutes" (and the Arabic).
String reminderLabel(int m, bool ar) {
  if (m >= 60) {
    final h = m ~/ 60;
    if (ar) return h == 1 ? 'ساعة' : h == 2 ? 'ساعتين' : h <= 10 ? '$h ساعات' : '$h ساعة';
    return h == 1 ? '1 hour' : '$h hours';
  }
  if (ar) return m <= 10 ? '$m دقائق' : '$m دقيقة';
  return '$m minutes';
}

String soundLabel(String s, bool ar) => switch (s) {
      'ringtone' => ar ? 'نغمة الرنين' : 'Ringtone',
      'notification' => ar ? 'صوت الإشعار' : 'Notification sound',
      _ => ar ? 'صوت المنبّه' : 'Alarm sound',
    };

/// Night session 24 Dec (5): the "lesson starts" line matches the time left on this device's clock: "starts now"
/// only within a minute of the start (or after it), otherwise "starts in 10 minutes". A start alert came up
/// 10 minutes early saying "starts now".
({String title, String body}) lessonStartText(DateTime start, DateTime now, {required bool ar, String subject = ''}) {
  final left = start.difference(now);
  if (left.inSeconds <= 60) {
    return (
      title: ar ? 'درسك يبدأ الآن' : 'Your lesson starts now',
      body: subject.isEmpty
          ? (ar ? 'درسك يبدأ الآن. اضغط «انضم» للدخول.' : 'Your lesson starts now. Tap Join to go in.')
          : (ar ? 'درس $subject يبدأ الآن. اضغط «انضم» للدخول.' : 'Your $subject lesson starts now. Tap Join to go in.'),
    );
  }
  final m = (left.inSeconds / 60).round();
  final when = reminderLabel(m, ar);
  return (
    title: ar ? 'درسك يبدأ بعد $when' : 'Your lesson starts in $when',
    body: subject.isEmpty
        ? (ar ? 'درسك يبدأ بعد $when.' : 'Your lesson starts in $when.')
        : (ar ? 'درس $subject يبدأ بعد $when.' : 'Your $subject lesson starts in $when.'),
  );
}

/// One alarm the phone rings by itself (Android) or the open app shows (web, Windows).
class PlannedAlarm {
  final String lessonId;
  final String kind;
  final DateTime at;
  final String title;
  final String body;
  /// Session 1 (6): the sound of this alarm ('' = the reminder sound). The start ring uses the ring sound.
  final String sound;

  /// Session 2 (I.6): the label of the notification's Join button ('' = no button). The start ring has one, so
  /// the student goes straight into the lesson with Dars closed.
  final String join;
  const PlannedAlarm(this.lessonId, this.kind, this.at, this.title, this.body, {this.sound = '', this.join = ''});
  Map<String, dynamic> toMap() => {
        'lesson_id': lessonId,
        'kind': kind,
        'at': at.millisecondsSinceEpoch,
        'title': title,
        'body': body,
        if (sound.isNotEmpty) 'sound': sound,
        if (join.isNotEmpty) 'join': join,
      };
}

/// Session 1 (11): the lesson for «درسك القادم»: the first confirmed lesson that has not ended yet. A lesson
/// stays "confirmed" until someone marks it delivered, so the earliest one could be one that already finished.
/// A booking the tutor has not accepted yet is not a lesson to join, so it is left out too.
Lesson? nextUpcomingLesson(List<Lesson> lessons, DateTime now) {
  Lesson? best;
  for (final l in lessons) {
    if (l.status != LessonStatus.upcoming || l.awaitingTutor) continue;
    if (!l.start.add(Duration(minutes: l.minutes)).isAfter(now)) continue;
    if (best == null || l.start.isBefore(best.start)) best = l;
  }
  return best;
}

/// The alarms of the coming week: one per reminder time per upcoming lesson, only those still ahead.
/// Session 1 (6): plus a "lesson starts now" ring at the start (when the start ring is on), so a phone with Dars
/// closed still rings: the server's push for it does not always reach a swiped-away app.
/// A booking the tutor has not accepted yet gets no alarms.
/// Tester 18 Dec: [inLessonId] is the lesson the person is inside right now (its room or call is open on this
/// device): it gets no alarms, so the phone does not ring for a lesson they already joined.
List<PlannedAlarm> planAlarms(List<Lesson> lessons, ReminderSettings s, DateTime now, {required bool ar, String inLessonId = ''}) {
  if (!s.reminders || (!s.alarmOn && !s.startRing)) return const [];
  final out = <PlannedAlarm>[];
  final groups = <String>{}; // Build 107 (F.2): the tutor of a group lesson gets one set of alarms, not one per seat.
  for (final l in lessons) {
    if (l.status != LessonStatus.upcoming || l.id.isEmpty || l.awaitingTutor) continue;
    if (l.groupId.isNotEmpty && !groups.add(l.groupId)) continue;
    if (inLessonId.isNotEmpty && l.id == inLessonId) continue;
    if (!l.start.isAfter(now) || l.start.isAfter(now.add(const Duration(days: 8)))) continue;
    if (s.startRing && l.online) {
      final subject = ar ? l.subject.ar : l.subject.en;
      out.add(PlannedAlarm(
        l.id,
        'start',
        l.start,
        ar ? 'درسك يبدأ الآن' : 'Your lesson starts now',
        ar ? 'درس $subject يبدأ الآن. اضغط «انضم» للدخول.' : 'Your $subject lesson starts now. Tap Join to go in.',
        sound: s.ringSound,
        join: ar ? 'انضم' : 'Join',
      ));
    }
    if (!s.alarmOn) continue;
    for (final m in s.minutes) {
      final at = l.start.subtract(Duration(minutes: m));
      if (!at.isAfter(now)) continue;
      final subject = ar ? l.subject.ar : l.subject.en;
      out.add(PlannedAlarm(
        l.id,
        reminderKind(m),
        at,
        ar ? 'تذكير بالدرس' : 'Lesson reminder',
        ar ? 'درس $subject يبدأ بعد ${reminderLabel(m, true)}' : 'Your $subject lesson starts in ${reminderLabel(m, false)}',
      ));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.length > 40 ? out.sublist(0, 40) : out;
}

/// Tester 18 Dec: the lesson a call room belongs to ('lesson-<id>'), or '' for a chat call or a meeting room.
String lessonIdOfRoom(String room) => room.startsWith('lesson-') ? room.substring('lesson-'.length) : '';

/// Tester 18 Dec: how long this device stays "inside" a lesson after joining it: until the lesson's end plus
/// 15 minutes (a lesson that is not in the list, or has no time, counts for 3 hours). Leaving the room ends it
/// sooner; the time only matters when the app is closed while the room is open.
DateTime inLessonUntil(Lesson? l, DateTime now) {
  if (l == null || l.minutes <= 0) return now.add(const Duration(hours: 3));
  final end = l.start.add(Duration(minutes: l.minutes + 15));
  return end.isAfter(now) ? end : now.add(const Duration(minutes: 15));
}

/// 12.4: the lesson to get ready for: an upcoming online lesson that starts within 10 minutes or is under way.
Lesson? getReadyLesson(List<Lesson> lessons, DateTime now, {Duration before = const Duration(minutes: 10)}) {
  Lesson? best;
  for (final l in lessons) {
    if (l.status != LessonStatus.upcoming || !l.online || l.awaitingTutor) continue;
    final end = l.start.add(Duration(minutes: l.minutes));
    if (now.isBefore(l.start.subtract(before)) || !now.isBefore(end)) continue;
    if (best == null || l.start.isBefore(best.start)) best = l;
  }
  return best;
}

/// "in 2 days 3 h", "in 45 min", "now" (and the Arabic), for the booked pop-up and the get-ready card.
String countdown(Duration d, bool ar) {
  if (d.inSeconds <= 30) return ar ? 'الآن' : 'now';
  final days = d.inDays, hours = d.inHours % 24, mins = d.inMinutes % 60;
  if (days > 0) return ar ? 'بعد $days يوم${hours > 0 ? ' و$hours ساعة' : ''}' : 'in $days day${days == 1 ? '' : 's'}${hours > 0 ? ' $hours h' : ''}';
  if (d.inHours > 0) return ar ? 'بعد ${d.inHours} ساعة${mins > 0 ? ' و$mins دقيقة' : ''}' : 'in ${d.inHours} h${mins > 0 ? ' $mins min' : ''}';
  final m = d.inMinutes < 1 ? 1 : d.inMinutes;
  return ar ? 'بعد $m دقيقة' : 'in $m min';
}

String _utc(DateTime t) {
  final u = t.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}

/// 6.1: "Add to calendar": Google Calendar's own page with the lesson filled in (works on phones, Windows and
/// the web, with no calendar permission in the app).
Uri calendarLink({required String title, required DateTime start, required int minutes, String details = ''}) =>
    Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': title,
      'dates': '${_utc(start)}/${_utc(start.add(Duration(minutes: minutes)))}',
      if (details.isNotEmpty) 'details': details,
    });
