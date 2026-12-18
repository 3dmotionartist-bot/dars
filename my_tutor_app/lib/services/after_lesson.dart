import '../data/models.dart';
import '../l10n.dart';

/// Batch 5: the pure parts of the rating pop-up (6.3), the profile stats (9.1) and the quality badges (9.2).

/// One quality badge a student can give (server: review_badges). The owner can rename or hide them.
class ReviewBadge {
  final String code;
  final L name;
  const ReviewBadge(this.code, this.name);
}

/// The suggested list, used until the server's list has loaded (and by the demo).
const defaultBadges = [
  ReviewBadge('clear', L('يشرح بوضوح', 'Explains clearly')),
  ReviewBadge('patient', L('صبور', 'Patient')),
  ReviewBadge('prepared', L('محضّر جيداً', 'Well prepared')),
  ReviewBadge('on_time', L('ملتزم بالوقت', 'On time')),
  ReviewBadge('encouraging', L('مشجّع', 'Encouraging')),
  ReviewBadge('fun', L('درسه ممتع', 'Fun lessons')),
  ReviewBadge('exam_ready', L('يجهّز للامتحان', 'Exam ready')),
];

const maxBadges = 3;

/// A badge on a tutor's profile: how many students gave it.
class TutorBadge {
  final String code;
  final int n;
  const TutorBadge(this.code, this.n);
}

/// What the server says about a tutor beyond the list row (server: tutor_extras). Numbers are null until there
/// is enough behind them.
class TutorExtras {
  final int? attendancePct;
  final double? lessonsPerStudent;
  final int? responseMinutes;
  final List<TutorBadge> badges;
  const TutorExtras({this.attendancePct, this.lessonsPerStudent, this.responseMinutes, this.badges = const []});

  static int? _int(Object? v) => v is num ? v.round() : int.tryParse('${v ?? ''}');

  factory TutorExtras.fromRow(Map<String, dynamic> r) {
    final s = r['stats'] is Map ? Map<String, dynamic>.from(r['stats'] as Map) : const <String, dynamic>{};
    final lps = s['lessons_per_student'];
    return TutorExtras(
      attendancePct: _int(s['attendance_pct']),
      lessonsPerStudent: lps is num ? lps.toDouble() : double.tryParse('${lps ?? ''}'),
      responseMinutes: _int(s['response_minutes']),
      badges: [
        for (final b in (r['badges'] as List?) ?? const [])
          if (b is Map && b['code'] != null) TutorBadge('${b['code']}', _int(b['n']) ?? 0),
      ],
    );
  }

  bool get hasStats => attendancePct != null || lessonsPerStudent != null || responseMinutes != null;
}

/// The name of a badge from the list, or its code when the list does not know it.
L badgeName(String code, List<ReviewBadge> list) {
  for (final b in list) {
    if (b.code == code) return b.name;
  }
  for (final b in defaultBadges) {
    if (b.code == code) return b.name;
  }
  return L(code, code);
}

/// "Replies within 20 minutes", "within 2 hours", "within a day" (and the Arabic).
String responseText(int minutes, bool ar) {
  if (minutes < 60) {
    final m = minutes < 5 ? 5 : ((minutes + 4) ~/ 5) * 5;
    return ar ? 'يرد خلال $m دقيقة' : 'Replies within $m minutes';
  }
  final h = (minutes + 59) ~/ 60;
  if (h >= 24) return ar ? 'يرد خلال يوم' : 'Replies within a day';
  if (ar) return h == 1 ? 'يرد خلال ساعة' : h == 2 ? 'يرد خلال ساعتين' : 'يرد خلال $h ساعات';
  return h == 1 ? 'Replies within an hour' : 'Replies within $h hours';
}

DateTime _end(Lesson l) => l.start.add(Duration(minutes: l.minutes));

/// Build 83: "How was the lesson?" never opens during a call or lesson room on this device, nor before the
/// lesson's end time.
bool mayAskRating(Lesson l, DateTime now, {required bool inCall}) => !inCall && !now.isBefore(_end(l));

/// 6.3: the lesson to ask the student to rate: ended in the last 7 days, not rated, not refunded, and not put off
/// ("Later"): asked again 24 hours after the lesson's end, with the push (see [rateAgainAt]). The newest first.
/// Build 83: never before the lesson's end time, even when the student left its room early ([left] is kept for
/// older callers; leaving only makes the prompt look again).
Lesson? lessonToRate(List<Lesson> lessons, DateTime now, {Map<String, DateTime> later = const {}, Set<String> left = const {}}) {
  Lesson? best;
  for (final l in lessons) {
    if (l.reviewed || l.id.isEmpty || l.firstRefunded) continue;
    if (l.status != LessonStatus.delivered && l.status != LessonStatus.upcoming) continue;
    if (l.state == 'disputed' || l.state == 'no_show') continue;
    final end = _end(l);
    if (!mayAskRating(l, now, inCall: false) || now.difference(end) > const Duration(days: 7)) continue;
    final put = later[l.id];
    if (put != null && now.isBefore(rateAgainAt(end, put))) continue;
    if (best == null || end.isAfter(_end(best))) best = l;
  }
  return best;
}

/// Tester 18 Dec: the rating reminder (the push) comes 24 hours after the lesson's END, so "Later" on the rating
/// sheet asks again at that same time; put off after that, it waits 24 hours from the "Later".
DateTime rateAgainAt(DateTime end, DateTime putOff) {
  final reminder = end.add(const Duration(hours: 24));
  return putOff.isBefore(reminder) ? reminder : putOff.add(const Duration(hours: 24));
}

/// What the student is told after closing the rating sheet without rating ("we will remind you…").
String rateLaterText(DateTime end, DateTime now, {required bool ar}) {
  if (now.isBefore(end.add(const Duration(hours: 24)))) {
    return ar ? 'سنذكّرك بتقييم الدرس بعد 24 ساعة من نهايته.' : 'We will remind you to rate it 24 hours after the lesson ended.';
  }
  return ar ? 'سنسألك مرة أخرى غداً، ويمكنك تقييمه من «دروسي» في أي وقت.' : 'We will ask again tomorrow. You can rate it from My lessons at any time.';
}

/// 6.3: the lesson to ask the tutor to write the summary for: ended in the last 3 days, more than 10 minutes ago,
/// no summary yet, and not put off in the last 24 hours.
Lesson? lessonToSummarize(List<Lesson> lessons, DateTime now, {Map<String, DateTime> later = const {}}) {
  Lesson? best;
  for (final l in lessons) {
    if (l.summary.trim().isNotEmpty || l.id.isEmpty) continue;
    if (l.status != LessonStatus.delivered && l.status != LessonStatus.upcoming) continue;
    if (l.state == 'disputed' || l.state == 'no_show') continue;
    final end = _end(l);
    if (now.difference(end) < const Duration(minutes: 10) || now.difference(end) > const Duration(days: 3)) continue;
    final put = later[l.id];
    if (put != null && now.difference(put) < const Duration(hours: 24)) continue;
    if (best == null || end.isAfter(_end(best))) best = l;
  }
  return best;
}
