/// Batch 10 (14.6): the participation meter. The tutor's own app measures, during the lesson room:
/// - who is talking: each second, the sound level of the tutor's microphone and of the student's voice
///   (read from the call's statistics); a level above [talkLevel] counts as talking,
/// - who writes on the board (new strokes, shapes, texts and photos) and in the shared notes (letters added).
///
/// Only the tutor sees it (the student's app measures nothing, and the server gives the totals to the
/// lesson's tutor only). Each time the tutor's app is in the room is one session; the server adds them up.
///
/// No Flutter widgets here: tested in test/batch10_test.dart.
library;

import 'dart:math' as math;

/// A sound level (0–1, as WebRTC reports it) at or above this counts as talking. 0.02 is quiet speech a little
/// away from the microphone; room noise and a fan stay below it.
const talkLevel = 0.02;

/// The longest gap between two readings that is counted (a phone that slept for a minute does not add a minute).
const maxTickMs = 3000;

class ParticipationMeter {
  ParticipationMeter({
    this.tutorTalkMs = 0,
    this.studentTalkMs = 0,
    this.roomMs = 0,
    this.tutorBoard = 0,
    this.studentBoard = 0,
    this.tutorChars = 0,
    this.studentChars = 0,
  });

  int tutorTalkMs;
  int studentTalkMs;
  int roomMs;
  int tutorBoard;
  int studentBoard;
  int tutorChars;
  int studentChars;

  /// The totals of a lesson from the server (lesson_participation_totals / lesson_report_info).
  factory ParticipationMeter.fromTotals(Object? j) {
    int n(String k) {
      final v = j is Map ? j[k] : null;
      return v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    }

    return ParticipationMeter(
      tutorTalkMs: n('tutor_talk_sec') * 1000,
      studentTalkMs: n('student_talk_sec') * 1000,
      roomMs: n('room_sec') * 1000,
      tutorBoard: n('tutor_board'),
      studentBoard: n('student_board'),
      tutorChars: n('tutor_chars'),
      studentChars: n('student_chars'),
    );
  }

  /// One reading of the two sound levels, [ms] after the last one. Null = not known (no sound yet).
  void tick({double? tutor, double? student, required int ms}) {
    final d = math.max(0, math.min(ms, maxTickMs));
    roomMs += d;
    if ((tutor ?? 0) >= talkLevel) tutorTalkMs += d;
    if ((student ?? 0) >= talkLevel) studentTalkMs += d;
  }

  /// Board operations: each new item ('add') counts once. [student] = they came from the student.
  void boardOps(Iterable<Map<String, dynamic>> ops, {required bool student}) {
    final n = ops.where((o) => o['o'] == 'add').length;
    if (student) {
      studentBoard += n;
    } else {
      tutorBoard += n;
    }
  }

  /// The shared notes changed from [before] to [after]; letters added count (deleting counts nothing).
  void notesChange(String before, String after, {required bool student}) {
    final added = math.max(0, after.length - before.length);
    if (student) {
      studentChars += added;
    } else {
      tutorChars += added;
    }
  }

  bool get isEmpty => roomMs == 0 && tutorBoard == 0 && studentBoard == 0 && tutorChars == 0 && studentChars == 0;

  /// The student's share of the talking (0–100), or null when nobody talked yet.
  int? get studentTalkPercent {
    final all = tutorTalkMs + studentTalkMs;
    if (all < 1000) return null;
    return (studentTalkMs * 100 / all).round();
  }

  /// How much of the room time the student talked (0–100).
  int get studentTalkOfRoom => roomMs < 1000 ? 0 : (studentTalkMs * 100 / roomMs).round().clamp(0, 100);

  /// For the server (whole seconds).
  Map<String, dynamic> toJson() => {
        'tutor_talk_sec': tutorTalkMs ~/ 1000,
        'student_talk_sec': studentTalkMs ~/ 1000,
        'room_sec': roomMs ~/ 1000,
        'tutor_board': tutorBoard,
        'student_board': studentBoard,
        'tutor_chars': tutorChars,
        'student_chars': studentChars,
      };

  /// A colour for the student's share: low (under 20%) amber, otherwise green; null = not known.
  static ParticipationLevel levelOf(int? percent) {
    if (percent == null) return ParticipationLevel.unknown;
    if (percent < 20) return ParticipationLevel.low;
    return ParticipationLevel.good;
  }

  /// One plain line for the lesson report, e.g. «شارك الطالب: تحدّث 35% من الحديث، 7 على اللوح، 90 حرفاً في الملاحظات.»
  String line({required bool ar}) {
    final p = studentTalkPercent;
    final parts = <String>[
      if (p != null) ar ? 'تحدّث $p% من وقت الحديث' : 'talked $p% of the talking time',
      if (studentBoard > 0) ar ? 'أضاف $studentBoard على اللوح' : 'added $studentBoard to the board',
      if (studentChars > 0) ar ? 'كتب $studentChars حرفاً في الملاحظات' : 'wrote $studentChars letters in the notes',
    ];
    if (parts.isEmpty) return '';
    return ar ? 'مشاركة الطالب: ${parts.join('، ')}.' : 'Student participation: ${parts.join(', ')}.';
  }
}

enum ParticipationLevel { unknown, low, good }

/// Minutes and seconds, e.g. 12:05.
String mmss(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Reads the two sound levels from a call's statistics (each report: its type and its values).
///
/// Most phones and browsers give `audioLevel` (0–1) on the microphone ("media-source", kind audio) and on the
/// voice that arrives ("inbound-rtp", kind audio). Some give only `totalAudioEnergy` and
/// `totalSamplesDuration`; then the level is worked out from how both grew since the last reading.
class AudioLevelReader {
  final Map<String, (double energy, double secs)> _last = {};

  ({double? mine, double? peer}) read(Iterable<(String type, Map<dynamic, dynamic> values)> reports) {
    double? mine, peer;
    for (final (type, v) in reports) {
      final kind = '${v['kind'] ?? v['mediaType'] ?? ''}';
      if (kind != 'audio') continue;
      final isMine = type == 'media-source';
      final isPeer = type == 'inbound-rtp';
      if (!isMine && !isPeer) continue;
      var level = _num(v['audioLevel']);
      if (level == null) {
        final e = _num(v['totalAudioEnergy']), s = _num(v['totalSamplesDuration']);
        if (e != null && s != null) {
          final key = isMine ? 'mine' : 'peer';
          final last = _last[key];
          _last[key] = (e, s);
          if (last != null && s > last.$2) {
            // energy is the sum of level² × seconds: the average level over the gap
            final avg = (e - last.$1) / (s - last.$2);
            level = avg <= 0 ? 0 : math.sqrt(avg);
          }
        }
      }
      if (level == null) continue;
      level = level.clamp(0, 1).toDouble();
      if (isMine) {
        mine = math.max(mine ?? 0, level);
      } else {
        peer = math.max(peer ?? 0, level);
      }
    }
    return (mine: mine, peer: peer);
  }

  static double? _num(dynamic v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
}
