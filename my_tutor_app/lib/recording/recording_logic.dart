import 'dart:convert';

import '../room/board_doc.dart';

/// Feature 7 (21 Dec 2026): lesson recording, board and voice only (no camera video).
///
/// The decisions, kept apart from the screens and the phone so tests can run them:
/// - what the server's state means for the room (who still has to agree, and the words for it),
/// - where each piece goes and when it starts on the recording's own clock,
/// - the board's changes while recording (a small log per piece),
/// - the player: which voice pieces play at a moment and what the board looks like then.

/// Each device closes its piece and starts a new one every 5 minutes, so a phone that dies loses at most this much
/// and the pieces can go up while the lesson goes on (about 1 MB of voice each).
const recordingPieceLength = Duration(minutes: 5);

/// The server's answer to lesson_recording_state.
class RecState {
  RecState({
    required this.enabled,
    required this.iAmTutor,
    required this.tutorOk,
    required this.studentOk,
    required this.parentNeeded,
    required this.parentOk,
    required this.canRecord,
    required this.reason,
    required this.keepDays,
    required this.maxMinutes,
    required this.activeId,
    required this.activeStartedAt,
    required this.skewMs,
  });

  final bool enabled, iAmTutor, tutorOk, studentOk, parentNeeded, parentOk, canRecord;
  final String? reason;
  final int keepDays, maxMinutes;
  final String? activeId;
  final DateTime? activeStartedAt;

  /// The server's clock minus this device's (ms). Phones' clocks can be minutes apart; pieces are placed on the
  /// server's clock so the tutor's and the student's voices line up.
  final int skewMs;

  bool get myOk => iAmTutor ? tutorOk : studentOk;
  bool get otherOk => iAmTutor ? studentOk : tutorOk;
  bool get recording => activeId != null;

  static RecState off({bool iAmTutor = false}) => RecState(
        enabled: false,
        iAmTutor: iAmTutor,
        tutorOk: false,
        studentOk: false,
        parentNeeded: false,
        parentOk: true,
        canRecord: false,
        reason: 'off',
        keepDays: 30,
        maxMinutes: 120,
        activeId: null,
        activeStartedAt: null,
        skewMs: 0,
      );

  /// [sentAtMs] / [gotAtMs]: this device's clock just before the call and when the answer came.
  factory RecState.fromJson(Object? j, {required int sentAtMs, required int gotAtMs}) {
    final m = j is Map ? j : const {};
    bool b(String k, [bool d = false]) => m[k] is bool ? m[k] as bool : d;
    int n(String k, int d) => m[k] is num ? (m[k] as num).toInt() : int.tryParse('${m[k] ?? ''}') ?? d;
    final active = m['active'] is Map ? m['active'] as Map : null;
    final server = DateTime.tryParse('${m['server_now'] ?? ''}');
    return RecState(
      enabled: b('enabled'),
      iAmTutor: m['i_am'] == 'tutor',
      tutorOk: b('tutor_ok'),
      studentOk: b('student_ok'),
      parentNeeded: b('parent_needed'),
      parentOk: b('parent_ok', true),
      canRecord: b('can_record'),
      reason: m['reason'] is String ? m['reason'] as String : null,
      keepDays: n('keep_days', 30),
      maxMinutes: n('max_minutes', 120),
      activeId: active == null ? null : '${active['id']}',
      activeStartedAt: active == null ? null : DateTime.tryParse('${active['started_at'] ?? ''}'),
      skewMs: server == null ? 0 : clockSkewMs(serverNow: server, sentAtMs: sentAtMs, gotAtMs: gotAtMs),
    );
  }
}

/// The server's clock minus mine, taking the server's time as the middle of the round trip.
int clockSkewMs({required DateTime serverNow, required int sentAtMs, required int gotAtMs}) =>
    serverNow.millisecondsSinceEpoch - ((sentAtMs + gotAtMs) ~/ 2);

/// Where a piece starts on the recording's clock (ms after the recording started on the server).
int pieceOffsetMs({required int localStartMs, required int skewMs, required DateTime recordingStart}) =>
    localStartMs + skewMs - recordingStart.millisecondsSinceEpoch;

/// "<recording id>/<my id>/<001>-<kind>.<ext>": the server only takes pieces in my own folder.
String piecePath(String recordingId, String userId, int seq, String kind, String ext) =>
    '$recordingId/$userId/${seq.toString().padLeft(3, '0')}-$kind.$ext';

/// The type Storage is told for a piece (the bucket takes only these).
String pieceMime(String ext) => switch (ext) {
      'm4a' || 'mp4' || 'aac' => 'audio/mp4',
      'ogg' => 'audio/ogg',
      'json' => 'application/json',
      _ => 'audio/webm',
    };

/// The words for what is missing before this lesson can be recorded (null when it can).
String? recReasonText(String? reason, {required bool ar, required bool iAmTutor}) => switch (reason) {
      null => null,
      'off' => ar ? 'تسجيل الدروس غير متاح بعد.' : 'Lesson recording is not available yet.',
      'group' => ar ? 'لا يمكن تسجيل الدروس الجماعية بعد.' : 'Group lessons can\'t be recorded yet.',
      'time' => ar ? 'يمكن تسجيل الدرس في وقته فقط.' : 'A lesson can be recorded only around its time.',
      'parent' => iAmTutor
          ? (ar ? 'وليّ أمر الطالب لم يسمح بتسجيل الدروس بعد.' : 'The student\'s parent hasn\'t allowed lesson recordings yet.')
          : (ar ? 'يجب أن يسمح وليّ أمرك بتسجيل الدروس أولاً، من «العائلة» في حسابه.' : 'Your parent needs to allow lesson recordings first, in Family in their account.'),
      'tutor' => iAmTutor
          ? (ar ? 'وافق أنت أولاً على تسجيل هذا الدرس.' : 'Agree to record this lesson first.')
          : (ar ? 'المعلّم لم يوافق على تسجيل هذا الدرس.' : 'The tutor hasn\'t agreed to record this lesson.'),
      'student' => iAmTutor
          ? (ar ? 'بانتظار موافقة الطالب.' : 'Waiting for the student to agree.')
          : (ar ? 'وافق أنت أولاً على تسجيل هذا الدرس.' : 'Agree to record this lesson first.'),
      _ => ar ? 'لا يمكن التسجيل الآن.' : 'Recording isn\'t possible now.',
    };

/// What the person agrees to, shown before the yes (both sides read the same facts).
String recConsentText({required bool ar, required int keepDays}) => ar
    ? 'يُسجَّل اللوح والصوت فقط، بلا فيديو. يحفظ كل جهاز صوت صاحبه ويرفعه إلى درس. '
        'يستطيع التشغيل فقط الطالب ووليّ أمره والمعلّم، داخل التطبيق. يُحذف بعد $keepDays يوماً، '
        'ويمكن لأي منكم إيقافه في أي لحظة أو حذفه.'
    : 'Only the board and voices are recorded, no video. Each device keeps its own voice and uploads it to Dars. '
        'Only the student, the student\'s parent and the tutor can play it, inside the app. It is deleted after '
        '$keepDays days, and any of you can stop it at any moment or delete it.';

/// Room operations about recording (sent on the room's channel; older apps ignore them).
///   {'o': 'rec', 'on': true, 'id': <recording id>}   the recording started: start my own voice
///   {'o': 'rec', 'on': false, 'id': <recording id>}  it stopped
///   {'o': 'rec-ask'}                                  the tutor asks the student to agree
///   {'o': 'rec-cap', 'own': false}                    this side can't record its own voice (Windows app)
///   {'o': 'rec-state'}                                consent changed: ask the server again
const recOps = {'rec', 'rec-ask', 'rec-cap', 'rec-state'};

/// Board operations worth keeping for the replay (the rest, like the laser, is not drawn later).
const _boardLogOps = {'add', 'pts', 'del', 'clear', 'pages', 'bpage', 'tab', 'file'};
bool isBoardLogOp(Map<String, dynamic> op) => _boardLogOps.contains('${op['o']}');

/// The board's changes during one piece: the board as it was at the piece's start, then each change with its time
/// (ms after the piece started). Kept as JSON in Storage next to the voice.
class BoardLog {
  BoardLog(this.snapshot, {this.page = 'p1'});

  final List<Map<String, dynamic>> snapshot;
  final String page;
  final List<(int, Map<String, dynamic>)> ops = [];

  void add(int tMs, Map<String, dynamic> op) {
    if (isBoardLogOp(op)) ops.add((tMs < 0 ? 0 : tMs, op));
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'page': page,
        'snapshot': snapshot,
        'ops': [for (final (t, op) in ops) [t, op]],
      };

  String encode() => jsonEncode(toJson());

  static BoardLog? fromJson(Object? j) {
    if (j is! Map) return null;
    final snap = [for (final x in (j['snapshot'] is List ? j['snapshot'] as List : const [])) if (x is Map) Map<String, dynamic>.from(x)];
    final log = BoardLog(snap, page: '${j['page'] ?? 'p1'}');
    for (final x in (j['ops'] is List ? j['ops'] as List : const [])) {
      if (x is List && x.length == 2 && x[0] is num && x[1] is Map) log.add((x[0] as num).toInt(), Map<String, dynamic>.from(x[1] as Map));
    }
    return log;
  }

  static BoardLog? decode(String s) {
    try {
      return fromJson(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }
}

/// One piece as the server lists it for the player.
class RecPiece {
  RecPiece({required this.kind, required this.role, required this.seq, required this.path, required this.offsetMs, required this.durationMs, required this.mime});
  final String kind; // voice, peer_voice, board
  final String role; // who uploaded it: tutor / student
  final int seq;
  final String path;
  final int offsetMs, durationMs;
  final String mime;

  int get endMs => offsetMs + durationMs;

  /// Whose voice is in it: my own voice, or (peer_voice) the other side's.
  String get speaker => kind == 'peer_voice' ? (role == 'tutor' ? 'student' : 'tutor') : role;

  static RecPiece? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k) => j[k] is num ? (j[k] as num).toInt() : int.tryParse('${j[k] ?? ''}') ?? 0;
    final path = '${j['path'] ?? ''}';
    if (path.isEmpty) return null;
    return RecPiece(
      kind: '${j['kind'] ?? ''}',
      role: '${j['role'] ?? ''}',
      seq: n('seq'),
      path: path,
      offsetMs: n('offset_ms'),
      durationMs: n('duration_ms'),
      mime: '${j['mime'] ?? ''}',
    );
  }
}

bool _overlap(RecPiece a, RecPiece b) => a.offsetMs < b.endMs && b.offsetMs < a.endMs;

/// The voice pieces to play: every own-voice piece, plus a peer_voice piece only where that speaker has no own
/// voice piece (their device couldn't record, e.g. the Windows app). Sorted by start.
List<RecPiece> voicesToPlay(List<RecPiece> all) {
  final own = all.where((p) => p.kind == 'voice' && p.durationMs > 0).toList();
  final out = [...own];
  for (final p in all.where((p) => p.kind == 'peer_voice' && p.durationMs > 0)) {
    if (!own.any((o) => o.speaker == p.speaker && _overlap(o, p))) out.add(p);
  }
  out.sort((a, b) => a.offsetMs.compareTo(b.offsetMs));
  return out;
}

/// The board pieces to replay: the tutor's (their app leads the board), or the student's where the tutor has none.
List<RecPiece> boardsToPlay(List<RecPiece> all) {
  final tutor = all.where((p) => p.kind == 'board' && p.role == 'tutor').toList();
  final student = all.where((p) => p.kind == 'board' && p.role == 'student');
  final out = [...tutor];
  for (final p in student) {
    if (!tutor.any((t) => _overlap(t, p))) out.add(p);
  }
  out.sort((a, b) => a.offsetMs.compareTo(b.offsetMs));
  return out;
}

/// The recording's length: from its start to the end of the last piece (at least the server's start-stop time).
int recordingLengthMs(List<RecPiece> all, {int serverMs = 0}) {
  var end = serverMs;
  for (final p in all) {
    if (p.endMs > end) end = p.endMs;
  }
  return end < 0 ? 0 : end;
}

/// Pieces that play at [tMs] and where in them (ms).
List<(RecPiece, int)> playingAt(List<RecPiece> voices, int tMs) =>
    [for (final p in voices) if (tMs >= p.offsetMs && tMs < p.endMs) (p, tMs - p.offsetMs)];

/// A piece should be jumped back in line when it drifts more than this from where it should be.
const voiceDriftMs = 400;
bool needsResync(int expectedMs, int actualMs) => (expectedMs - actualMs).abs() > voiceDriftMs;

/// The board at a moment of the replay, built from the board logs. Moving forward applies only the new changes;
/// moving back starts again from the snapshot of the piece the moment falls in.
class BoardReplay {
  BoardReplay(List<(RecPiece, BoardLog)> logs) : _logs = [...logs]..sort((a, b) => a.$1.offsetMs.compareTo(b.$1.offsetMs));

  final List<(RecPiece, BoardLog)> _logs;
  BoardDoc doc = BoardDoc();
  int _log = -1; // the piece the doc was built from
  int _next = 0; // the next change of that piece to apply
  int _at = -1;

  // what the room showed: the tab, its board page and its file page
  String _tab = 'board';
  String _boardPage = 'p1';
  String _filePage = '';

  bool get isEmpty => _logs.isEmpty;

  /// The page the room showed at this moment (a board page, or "f:<file>:<n>" for a file's page).
  String get page {
    final p = _tab == 'file' && _filePage.isNotEmpty ? _filePage : _boardPage;
    return doc.hasPage(p) ? p : doc.pages.first.id;
  }

  /// Moves the board to [tMs]; returns whether it changed.
  bool seek(int tMs) {
    if (_logs.isEmpty) return false;
    var li = 0;
    for (var i = 0; i < _logs.length; i++) {
      if (_logs[i].$1.offsetMs <= tMs) li = i;
    }
    final before = page;
    var changed = false;
    if (li != _log || tMs < _at) {
      final log = _logs[li].$2;
      doc = BoardDoc();
      _tab = 'board';
      _boardPage = log.page.startsWith('f:') ? 'p1' : log.page;
      _filePage = log.page.startsWith('f:') ? log.page : '';
      if (_filePage.isNotEmpty) _tab = 'file';
      for (final op in log.snapshot) {
        _take(op);
      }
      _log = li;
      _next = 0;
      changed = true;
    }
    final (piece, log) = _logs[_log];
    final local = tMs - piece.offsetMs;
    while (_next < log.ops.length && log.ops[_next].$1 <= local) {
      if (_take(log.ops[_next].$2)) changed = true;
      _next++;
    }
    _at = tMs;
    return changed || page != before;
  }

  bool _take(Map<String, dynamic> op) {
    switch ('${op['o']}') {
      case 'tab':
        final t = '${op['t'] ?? 'board'}';
        if (t == 'board' || t == 'file') _tab = t;
        return true;
      case 'bpage':
        final p = '${op['p'] ?? ''}';
        if (p.isNotEmpty) _boardPage = p;
        return true;
      case 'file':
        final id = '${op['id'] ?? ''}';
        final n = op['page'] is num ? (op['page'] as num).toInt() : 1;
        if (id.isNotEmpty) _filePage = filePage(id, n < 1 ? 1 : n);
        return true;
      default:
        return doc.apply(op);
    }
  }
}

/// Test round 1 (Z.14, 23 Dec): the photos to show on a replayed page (placed ones with a stored file).
List<BoardItem> replayImages(Iterable<BoardItem> items) =>
    [for (final it in items) if (it.kind == ItemKind.image && it.pts.length > 1 && it.src.isNotEmpty) it];

/// "12:05" / "1:02:05" for the player.
String clockText(int ms) {
  final s = (ms < 0 ? 0 : ms) ~/ 1000;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// A piece waiting to go up (kept on the phone until the server has it).
class PendingPiece {
  PendingPiece({
    required this.recordingId,
    required this.userId,
    required this.kind,
    required this.seq,
    required this.ext,
    required this.offsetMs,
    required this.durationMs,
    this.file = '',
    this.tries = 0,
    this.createdAtMs = 0,
  });

  final String recordingId, userId, kind, ext;
  final int seq, offsetMs, durationMs;

  /// The file on this phone (Android). Empty on the web, where the bytes stay in memory.
  final String file;
  int tries;
  final int createdAtMs;

  String get path => piecePath(recordingId, userId, seq, kind, ext);
  String get mime => pieceMime(ext);

  Map<String, dynamic> toJson() => {
        'r': recordingId, 'u': userId, 'k': kind, 's': seq, 'e': ext, 'o': offsetMs, 'd': durationMs, 'f': file, 't': tries, 'c': createdAtMs,
      };

  static PendingPiece? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k) => j[k] is num ? (j[k] as num).toInt() : 0;
    final r = '${j['r'] ?? ''}', u = '${j['u'] ?? ''}';
    if (r.isEmpty || u.isEmpty) return null;
    return PendingPiece(
      recordingId: r, userId: u, kind: '${j['k'] ?? 'voice'}', seq: n('s'), ext: '${j['e'] ?? 'm4a'}',
      offsetMs: n('o'), durationMs: n('d'), file: '${j['f'] ?? ''}', tries: n('t'), createdAtMs: n('c'),
    );
  }
}

/// The server takes pieces up to a day after a recording stops; older pieces on the phone are dropped.
const pieceKeepOnPhone = Duration(hours: 23);
bool pieceTooOld(PendingPiece p, int nowMs) => p.createdAtMs > 0 && nowMs - p.createdAtMs > pieceKeepOnPhone.inMilliseconds;

/// Wait before the next try: 5 s, 15 s, 45 s ... at most 10 minutes.
Duration retryAfter(int tries) {
  var s = 5;
  for (var i = 0; i < tries && s < 600; i++) {
    s *= 3;
  }
  return Duration(seconds: s > 600 ? 600 : s);
}
