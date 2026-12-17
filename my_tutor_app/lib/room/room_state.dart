/// Batch 7 (13.1, 13.3, 14.1, 14.2): what both sides of the lesson room share besides the board — which tab
/// is open, which page, the timer and the YouTube video. The tutor leads these (owner question 3, chosen
/// for now): the tutor's app sends them, the student's app follows. The student can still draw and write.
///
/// Times are sent as "how much is left" and "where the video is", never as a clock time, because the two
/// devices' clocks can be minutes apart (the same reason the call board counts clears).
///
/// No Flutter widgets here: tested in test/batch7_test.dart.
library;

import 'dart:ui' show Offset, Size;

/// The tabs of the work area.
/// Batch 9 adds [notes] and batch 11 [game] at the end (an older app maps an unknown tab name to the board).
enum RoomTab { board, file, video, screen, notes, game }

RoomTab tabOf(Object? v) => RoomTab.values.firstWhere((t) => t.name == '$v', orElse: () => RoomTab.board);

/// Owner question 9 (chosen for now): the reactions, each shown for two seconds.
const roomReactions = ['👍', '❤️', '👏', '❓', '✅'];
const reactionShowFor = Duration(seconds: 2);

/// Owner question 10 (chosen for now): a bar of maths symbols on the board's text tool.
const mathSymbols = ['√', 'π', '²', '³', '∫', '≤', '≥', '≠', '÷', '×', '∞', 'θ', '±', '°', 'α', 'β', 'Δ', '∑'];

/// Owner question 5 (chosen for now): file limits.
const maxPdfBytes = 20 * 1024 * 1024;
const maxPdfPages = 60;
const maxImageBytes = 10 * 1024 * 1024;

/// Why a file cannot be used in the room (null when it can). [pages] is known only for PDFs once opened.
String? fileProblem({required bool pdf, required int bytes, int? pages, required bool ar}) {
  if (bytes <= 0) return ar ? 'الملف فارغ.' : 'The file is empty.';
  if (pdf && bytes > maxPdfBytes) return ar ? 'ملف PDF أكبر من 20 ميغابايت.' : 'The PDF is larger than 20 MB.';
  if (!pdf && bytes > maxImageBytes) return ar ? 'الصورة أكبر من 10 ميغابايت.' : 'The picture is larger than 10 MB.';
  if (pdf && pages != null && pages > maxPdfPages) return ar ? 'ملف PDF فيه أكثر من 60 صفحة.' : 'The PDF has more than 60 pages.';
  return null;
}

// ─────────────────────────────────────────────────────────────── timer (14.1)

/// The countdown timer. [leftMs] is what was left when [atMs] (this device's clock) was set.
class RoomTimer {
  const RoomTimer({this.totalMs = 0, this.leftMs = 0, this.running = false, this.atMs = 0});
  final int totalMs;
  final int leftMs;
  final bool running;
  final int atMs;

  bool get isSet => totalMs > 0;

  /// What is left now (never below zero).
  int leftAt(int nowMs) {
    if (!running) return leftMs.clamp(0, totalMs);
    final left = leftMs - (nowMs - atMs);
    return left < 0 ? 0 : left;
  }

  bool doneAt(int nowMs) => isSet && leftAt(nowMs) == 0;

  RoomTimer start(int totalMs, int nowMs) => RoomTimer(totalMs: totalMs, leftMs: totalMs, running: true, atMs: nowMs);
  RoomTimer pause(int nowMs) => RoomTimer(totalMs: totalMs, leftMs: leftAt(nowMs), running: false, atMs: nowMs);
  RoomTimer resume(int nowMs) => RoomTimer(totalMs: totalMs, leftMs: leftAt(nowMs), running: leftAt(nowMs) > 0, atMs: nowMs);
  RoomTimer add(int ms, int nowMs) {
    final left = leftAt(nowMs) + ms;
    return RoomTimer(totalMs: totalMs + ms, leftMs: left, running: running && left > 0, atMs: nowMs);
  }

  static const off = RoomTimer();

  /// What is sent: no clock time, only what is left.
  Map<String, dynamic> toOp(int nowMs) => {'o': 'timer', 'total': totalMs, 'left': leftAt(nowMs), 'run': running};

  /// The timer as received, measured from this device's clock at [nowMs].
  static RoomTimer fromOp(Map<String, dynamic> op, int nowMs) {
    final total = _int(op['total']).clamp(0, 6 * 3600 * 1000);
    final left = _int(op['left']).clamp(0, total);
    return RoomTimer(totalMs: total, leftMs: left, running: op['run'] == true && left > 0, atMs: nowMs);
  }
}

/// "mm:ss" (or "h:mm:ss" past an hour).
String timerText(int ms) {
  final s = (ms / 1000).ceil();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}

/// The quick choices on the timer button, in minutes.
const timerChoices = [1, 3, 5, 10, 15, 20];

// ─────────────────────────────────────────────────────────────── YouTube (14.2)

/// The 11-character video id from a YouTube link (watch, youtu.be, shorts, embed, live, or the id itself).
/// Null when the text is not a YouTube video.
String? youtubeId(String input) {
  final s = input.trim();
  final idRe = RegExp(r'^[A-Za-z0-9_-]{11}$');
  if (idRe.hasMatch(s)) return s;
  Uri? u;
  try {
    u = Uri.parse(s.contains('://') ? s : 'https://$s');
  } catch (_) {
    return null;
  }
  final host = u.host.toLowerCase().replaceFirst(RegExp(r'^(www\.|m\.|music\.)'), '');
  String? id;
  if (host == 'youtu.be') {
    id = u.pathSegments.isNotEmpty ? u.pathSegments.first : null;
  } else if (host == 'youtube.com' || host == 'youtube-nocookie.com') {
    if (u.path == '/watch') {
      id = u.queryParameters['v'];
    } else if (u.pathSegments.length >= 2 && const {'shorts', 'embed', 'live', 'v'}.contains(u.pathSegments.first)) {
      id = u.pathSegments[1];
    }
  }
  return id != null && idRe.hasMatch(id) ? id : null;
}

/// The start second of a YouTube link (t=90, t=1m30s, start=90), 0 if none.
int youtubeStart(String input) {
  Uri? u;
  try {
    u = Uri.parse(input.trim().contains('://') ? input.trim() : 'https://${input.trim()}');
  } catch (_) {
    return 0;
  }
  final t = u.queryParameters['t'] ?? u.queryParameters['start'] ?? '';
  if (t.isEmpty) return 0;
  final plain = int.tryParse(t.replaceAll('s', ''));
  if (plain != null) return plain;
  final m = RegExp(r'^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?$').firstMatch(t);
  if (m == null) return 0;
  return (int.tryParse(m.group(1) ?? '') ?? 0) * 3600 + (int.tryParse(m.group(2) ?? '') ?? 0) * 60 + (int.tryParse(m.group(3) ?? '') ?? 0);
}

/// The shared video: which one, playing or paused, and where it was at [atMs] (this device's clock).
class RoomVideo {
  const RoomVideo({this.id = '', this.playing = false, this.posSec = 0, this.atMs = 0});
  final String id;
  final bool playing;
  final double posSec;
  final int atMs;

  bool get isSet => id.isNotEmpty;

  /// Where the video should be now.
  double posAt(int nowMs) => playing ? posSec + (nowMs - atMs) / 1000 : posSec;

  Map<String, dynamic> toOp(int nowMs) => {'o': 'yt', 'v': id, 'play': playing, 'at': (posAt(nowMs) * 10).round() / 10};

  static RoomVideo fromOp(Map<String, dynamic> op, int nowMs) {
    final id = '${op['v'] ?? ''}';
    final at = op['at'];
    return RoomVideo(
      id: RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ? id : '',
      playing: op['play'] == true,
      posSec: at is num && at >= 0 ? at.toDouble() : 0,
      atMs: nowMs,
    );
  }
}

/// Seconds apart before the follower's player jumps to the leader's position (smaller gaps are left alone,
/// so the video does not stutter on every message).
const videoDriftSeconds = 2.0;

bool needsSeek(double mine, double wanted) => (mine - wanted).abs() > videoDriftSeconds;

// ─────────────────────────────────────────────────────────────── the room's shared view

/// What the tutor's app leads: the open tab, the board page, the file and its page, the timer, the video.
class RoomView {
  RoomTab tab = RoomTab.board;
  String boardPage = 'p1';
  String fileId = '';
  int filePageNo = 1;
  RoomTimer timer = RoomTimer.off;
  RoomVideo video = const RoomVideo();
  bool peerSharing = false;

  /// Batch 11 (14.8): the game the tutor chose for the lesson ('' for none).
  String gameId = '';

  /// Applies a view operation. Returns whether anything changed.
  bool apply(Map<String, dynamic> op, int nowMs) {
    switch (op['o']) {
      case 'tab':
        final t = tabOf(op['t']);
        if (t == tab) return false;
        tab = t;
        return true;
      case 'bpage':
        final p = '${op['p'] ?? ''}';
        if (p.isEmpty || p == boardPage) return false;
        boardPage = p;
        return true;
      case 'file':
        fileId = '${op['id'] ?? ''}';
        filePageNo = _int(op['page']).clamp(1, maxPdfPages);
        return true;
      case 'timer':
        timer = RoomTimer.fromOp(op, nowMs);
        return true;
      case 'yt':
        video = RoomVideo.fromOp(op, nowMs);
        return true;
      case 'share':
        peerSharing = op['on'] == true;
        return true;
      case 'game':
        final id = '${op['id'] ?? ''}';
        if (id == gameId) return false;
        gameId = id;
        return true;
    }
    return false;
  }

  /// The whole view as operations, for a person who joins late.
  List<Map<String, dynamic>> snapshot(int nowMs) => [
        {'o': 'tab', 't': tab.name},
        {'o': 'bpage', 'p': boardPage},
        if (fileId.isNotEmpty) {'o': 'file', 'id': fileId, 'page': filePageNo},
        if (timer.isSet) timer.toOp(nowMs),
        if (video.isSet) video.toOp(nowMs),
        if (gameId.isNotEmpty) {'o': 'game', 'id': gameId},
      ];
}

/// Operations that only the tutor's app may send (the student's app ignores them from the student side).
const leaderOps = {'tab', 'bpage', 'file', 'timer', 'yt', 'game'};

/// Whether an operation from the other side is taken. The student follows the tutor; the tutor's app never
/// takes view operations from the student (an older or changed student app cannot drive the room).
bool acceptOp(String op, {required bool fromTutor}) => fromTutor || !leaderOps.contains(op);

// ─────────────────────────────────────────────────────────────── the saved board (session 1, item 5)

/// Whether the saved board comes back: nothing is drawn here yet and the saved one has drawings.
bool shouldRestoreBoard({required int itemsHere, required List<Map<String, dynamic>> saved}) =>
    itemsHere == 0 && saved.any((op) => op['o'] == 'add');

/// Whether the board may be saved now: something is drawn, or the saved one was already looked at (so a board
/// cleared on purpose is still saved, but a fresh empty one never replaces the saved drawings).
bool canSaveBoard({required int items, required bool checked}) => items > 0 || checked;

// ─────────────────────────────────────────────────────────────── when the room opens

/// Owner question 1 (chosen for now): the room opens only for a booked lesson, from its Join button (call
/// rooms named "lesson-…"); chat calls, phone-to-phone calls and live help keep the normal call. The Dars
/// team can turn the room off for everyone with the setting "lesson_room" (anything but false keeps it on).
bool useLessonRoom(String room, {required Object? setting}) {
  if (!room.startsWith('lesson-')) return false;
  final s = '${setting ?? ''}'.toLowerCase().replaceAll('"', '').trim();
  return s != 'false' && s != 'off' && s != '0';
}

/// Owner question 4 (chosen for now): camera and screen share at the same time on computers only (the
/// Windows app and the web app on a computer). Phones keep one or the other, as in the normal call.
bool camAndScreenTogether({required bool desktopApp, required bool web, required bool mobileBrowser}) => desktopApp || (web && !mobileBrowser);

/// Phones get the work area full screen with a small video bubble; wider screens get video and chat at
/// the side.
bool wideRoom(double width) => width >= 840;

/// Session 1 (9): the phone's video bubble.
const bubbleSize = Size(112, 160);

/// Where the video bubble is drawn: [want] (where it was dragged) kept inside the screen, or its usual place
/// (top corner on the reading end, under the room's top bar) when it was never moved.
Offset bubbleSpot(Offset? want, Size screen, {double top = 0, double bottom = 0, required bool rtl}) {
  final maxX = (screen.width - bubbleSize.width - 8).clamp(8.0, double.infinity);
  final maxY = (screen.height - bubbleSize.height - bottom - 8).clamp(top + 8, double.infinity);
  final w = want ?? Offset(rtl ? 8 : maxX, top + 104);
  return Offset(w.dx.clamp(8.0, maxX), w.dy.clamp(top + 8, maxY));
}

/// Session 2 (J.16): one step of dragging the bubble. It moves from where the bubble is now ([dragged], or
/// [shown] before the first drag), not from where the last frame drew it, so no finger movement is lost
/// when several moves arrive before the room is drawn again.
Offset dragBubble(Offset? dragged, Offset shown, Offset delta, Size screen, {double top = 0, double bottom = 0}) =>
    bubbleSpot((dragged ?? shown) + delta, screen, top: top, bottom: bottom, rtl: false);

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
