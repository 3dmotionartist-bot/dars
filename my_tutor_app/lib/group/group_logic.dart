/// Feature 6 (21 Dec 2026): group lessons (2 to 6 students). The parts without Flutter widgets or Supabase,
/// tested in test/group_lessons_test.dart.
///
/// On the server a seat is an ordinary lesson with `group_id`, so a student's seat shows in the lessons list,
/// is paid, cancelled, rated and summarised like any lesson. Joining it opens the group room instead of the
/// one-to-one call.
library;

/// One group lesson as the server sends it (group_lesson_json).
class GroupLesson {
  GroupLesson(this.raw);
  final Map<String, dynamic> raw;

  String get id => '${raw['id'] ?? ''}';
  int get number => _int(raw['number']);
  String get tutorId => '${raw['tutor_id'] ?? ''}';
  String get tutorName => '${raw['tutor_name'] ?? ''}';
  String get tutorPhoto => '${raw['tutor_photo'] ?? ''}';
  double get rating => _num(raw['rating']);
  String get subjectId => '${raw['subject_id'] ?? ''}';
  String subjectName(bool ar) => '${raw[ar ? 'subject_ar' : 'subject_en'] ?? raw['subject_id'] ?? ''}';
  String levelName(bool ar) => '${raw[ar ? 'level_ar' : 'level_en'] ?? ''}';
  String get title => '${raw['title'] ?? ''}'.trim();
  String get notes => '${raw['notes'] ?? ''}'.trim();
  DateTime get start => DateTime.tryParse('${raw['starts_at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0);
  int get minutes => _int(raw['duration_min']);
  DateTime get end => start.add(Duration(minutes: minutes));
  int get capacity => _int(raw['capacity']);
  int get minStudents => _int(raw['min_students']);
  double get price => _num(raw['price']);
  String get status => '${raw['status'] ?? ''}';
  DateTime? get cutoff => DateTime.tryParse('${raw['cutoff_at'] ?? ''}')?.toLocal();
  int get seatsTaken => _int(raw['seats_taken']);
  int get seatsPaid => _int(raw['seats_paid']);
  bool get goingAhead => raw['going_ahead'] == true;
  bool get isTutor => raw['is_tutor'] == true;
  String get cancelReason => '${raw['cancel_reason'] ?? ''}'.trim();

  /// My seat (students): {lesson_id, number, status} or null.
  Map<String, dynamic>? get mySeat => raw['my_seat'] is Map ? Map<String, dynamic>.from(raw['my_seat'] as Map) : null;
  bool get haveSeat => mySeat != null && const ['pending_payment', 'confirmed'].contains(mySeat!['status']);

  /// Members only: [{id, name, photo?, lesson_id?, status?}].
  List<Map<String, dynamic>> get students =>
      [for (final s in (raw['students'] is List ? raw['students'] as List : const [])) if (s is Map) Map<String, dynamic>.from(s)];

  /// Night session 24 Dec (3): seats booked including delivered ones (migration 060; older servers: seats taken).
  int get seatsBooked => raw['seats_booked'] == null ? seatsTaken : _int(raw['seats_booked']);
  /// Confirmed seats still to mark delivered (-1 = the server didn't say: older servers).
  int get seatsToDeliver => raw['seats_confirmed'] == null ? -1 : _int(raw['seats_confirmed']);
  /// The group summary was already sent (every seat has it).
  bool get summaryWritten => raw['summary_written'] == true;

  int get seatsLeft => (capacity - seatsTaken).clamp(0, capacity);
  bool get full => seatsLeft == 0;
  bool get live => status == 'open' || status == 'confirmed';
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// Whether a student can book a seat now, or why not (Arabic / English). Null = can book.
String? bookingBlock(GroupLesson g, DateTime now, {required bool ar}) {
  if (g.isTutor) return ar ? 'هذا درسك.' : 'This is your lesson.';
  if (g.haveSeat) return ar ? 'لديك مقعد في هذا الدرس.' : 'You have a seat in this lesson.';
  if (!g.live || !now.isBefore(g.start)) return ar ? 'الحجز مغلق.' : 'Booking is closed.';
  if (g.status == 'open' && g.cutoff != null && !now.isBefore(g.cutoff!)) return ar ? 'الحجز مغلق.' : 'Booking is closed.';
  if (g.full) return ar ? 'الدرس مكتمل.' : 'This lesson is full.';
  return null;
}

/// The state of a group lesson in a few words, for its card.
String groupStateText(GroupLesson g, {required bool ar}) {
  switch (g.status) {
    case 'cancelled':
      return ar ? 'ملغى' : 'Cancelled';
    case 'done':
      return ar ? 'انتهى' : 'Done';
    case 'confirmed':
      return ar ? 'قائم في موعده' : 'Going ahead';
  }
  if (g.goingAhead) return ar ? 'اكتمل الحد الأدنى' : 'Minimum reached';
  final need = (g.minStudents - g.seatsPaid).clamp(0, g.minStudents);
  return ar ? 'يحتاج $need ${need == 1 ? 'طالباً' : 'طلاب'} آخرين' : 'Needs $need more ${need == 1 ? 'student' : 'students'}';
}

/// "3 of 6 seats taken".
String seatsText(GroupLesson g, {required bool ar}) =>
    ar ? '${g.seatsBooked} من ${g.capacity} مقاعد محجوزة' : '${g.seatsBooked} of ${g.capacity} seats taken';

/// The tutor's form: the first problem found (Arabic / English), or null when it can be sent.
/// [lo]..[hi] are the seat limits from Admin settings (2..6 by default); [cutoffHours] the check time.
String? groupFormProblem({
  required String? subjectId,
  required DateTime? start,
  required int minutes,
  required int capacity,
  required int minStudents,
  required double price,
  required DateTime now,
  required bool ar,
  int lo = 2,
  int hi = 6,
  int cutoffHours = 6,
}) {
  if (subjectId == null || subjectId.isEmpty) return ar ? 'اختر المادة.' : 'Choose the subject.';
  if (start == null) return ar ? 'اختر اليوم والساعة.' : 'Choose the day and time.';
  if (start.subtract(Duration(hours: cutoffHours)).isBefore(now.add(const Duration(minutes: 30)))) {
    return ar ? 'اختر موعداً بعد ${cutoffHours + 1} ساعات على الأقل من الآن.' : 'Choose a time at least ${cutoffHours + 1} hours from now.';
  }
  if (minutes < 20 || minutes > 180) return ar ? 'مدة الدرس من 20 إلى 180 دقيقة.' : 'A lesson lasts 20 to 180 minutes.';
  if (capacity < lo || capacity > hi) return ar ? 'عدد المقاعد بين $lo و$hi.' : 'Seats: between $lo and $hi.';
  if (minStudents < lo || minStudents > capacity) return ar ? 'أقل عدد طلاب بين $lo و$capacity.' : 'Fewest students: between $lo and $capacity.';
  if (price <= 0) return ar ? 'حدّد السعر لكل طالب.' : 'Set the price per student.';
  return null;
}

/// One alarm per group for the tutor (each paid seat is a lesson of its own on the server).
/// [groupOf] gives a lesson's group id ('' for a one-to-one lesson).
List<T> oneAlarmPerGroup<T>(List<T> lessons, String Function(T) groupOf) {
  final seen = <String>{};
  return [
    for (final l in lessons)
      if (groupOf(l).isEmpty || seen.add(groupOf(l))) l,
  ];
}

/// Group chat: the messages known so far plus new ones, each once, in the server's order (its id).
List<Map<String, dynamic>> mergeGroupMessages(List<Map<String, dynamic>> have, Iterable<Map<String, dynamic>> incoming) {
  final byId = <int, Map<String, dynamic>>{for (final m in have) _int(m['id']): m};
  for (final m in incoming) {
    final id = _int(m['id']);
    if (id > 0) byId[id] = m;
  }
  final out = byId.values.toList()..sort((a, b) => _int(a['id']).compareTo(_int(b['id'])));
  return out.length > 300 ? out.sublist(out.length - 300) : out;
}

/// The highest message id known (the server sends what comes after it).
int lastMessageId(List<Map<String, dynamic>> msgs) => msgs.isEmpty ? 0 : msgs.map((m) => _int(m['id'])).reduce((a, b) => a > b ? a : b);

/// One video or sound someone in the group sends: their media-server session and the track's name.
class RemoteTrack {
  const RemoteTrack(this.userId, this.sessionId, this.trackName);
  final String userId;
  final String sessionId;
  final String trackName;
  String get key => '$sessionId/$trackName';
}

/// What to ask the media server for: every track the others publish (group_call_peers) that this phone is not
/// receiving yet. A person who joined again has a new session, so their new tracks are asked for again.
List<RemoteTrack> tracksToPull(List<Map<String, dynamic>> peers, Set<String> pulled, {required String me}) {
  final out = <RemoteTrack>[];
  for (final p in peers) {
    final user = '${p['user_id'] ?? ''}';
    final session = '${p['session_id'] ?? ''}';
    if (user.isEmpty || user == me || session.isEmpty) continue;
    for (final t in (p['tracks'] is List ? p['tracks'] as List : const [])) {
      final name = t is Map ? '${t['trackName'] ?? ''}' : '';
      if (name.isEmpty) continue;
      final r = RemoteTrack(user, session, name);
      if (!pulled.contains(r.key)) out.add(r);
    }
  }
  return out;
}

/// People who left (no longer in group_call_peers, or with a new session): their old tracks are dropped.
Set<String> tracksGone(List<Map<String, dynamic>> peers, Set<String> pulled) {
  final now = <String>{};
  for (final p in peers) {
    final session = '${p['session_id'] ?? ''}';
    for (final t in (p['tracks'] is List ? p['tracks'] as List : const [])) {
      if (t is Map) now.add('$session/${t['trackName'] ?? ''}');
    }
  }
  return pulled.where((k) => !now.contains(k)).toSet();
}

/// The video grid: how many columns for [n] tiles on a screen [wide] or not.
int gridColumns(int n, {required bool wide}) {
  if (n <= 1) return 1;
  if (n <= 2) return wide ? 2 : 1;
  if (n <= 4) return 2;
  return wide ? 4 : 2;
}


/// 24 Dec night session (G.5): what a refused call to the group-call function means. A function that is not
/// deployed answers 404 with the platform's own body (no 'error' key), which read as "could not connect";
/// it means group video is not set up yet, the same as a deployed function with no Cloudflare SFU keys.
Map<String, dynamic> groupCallRefusal(int status, Object? details) {
  if (details is Map && details['error'] != null) return Map<String, dynamic>.from(details);
  if (status == 404) return {'error': 'not_set_up'};
  return {'error': 'status_$status'};
}

/// Night session 24 Dec (2): the group room button shows from 15 minutes before the start until the group's end,
/// the same for the tutor and the student (the tutor's button stayed for 2 hours after the end).
const groupRoomLeadMinutes = 15;
bool groupRoomOpen(DateTime start, DateTime end, DateTime now) =>
    !now.isBefore(start.subtract(const Duration(minutes: groupRoomLeadMinutes))) && now.isBefore(end);
