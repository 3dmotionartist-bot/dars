/// How often the app reloads chats by itself, as a safety net for live updates (Stage 3 A2).
///
/// - App in the background: never (one reload happens when it comes back).
/// - Live updates connected: every 90 seconds (they bring everything; this only catches a missed one).
/// - Live updates down: every 20 seconds.
Duration? fallbackReloadEvery({required bool foreground, required bool realtimeConnected}) {
  if (!foreground) return null;
  return realtimeConnected ? const Duration(seconds: 90) : const Duration(seconds: 20);
}

/// While live updates are down, every [every]th fallback reload is a full one (picks up "read" ticks).
bool fullReloadDue({required bool realtimeConnected, required int tick, int every = 5}) =>
    !realtimeConnected && tick > 0 && tick % every == 0;

/// The later of two server times (ISO text), used as "loaded up to" for the next fallback reload.
String? laterServerTime(String? a, String? b) {
  if (a == null) return b;
  if (b == null) return a;
  final da = DateTime.tryParse(a), db = DateTime.tryParse(b);
  if (da == null) return b;
  if (db == null) return a;
  return db.isAfter(da) ? b : a;
}

/// Session 2 leftovers (11): the fallback reload also loads lessons (a booking the tutor accepted, a lesson the
/// server marked delivered, a lesson that just ended), at most about every 90 seconds: on each reload while live
/// updates are connected, and on each full one while they are down.
bool lessonsReloadDue({required bool realtimeConnected, required bool fullReload}) => realtimeConnected || fullReload;

/// What a new notification makes the app load again.
enum NoticeReload { everything, lessons, nothing }

/// Session 2 leftovers (11): a notice about money, bookings or reviews reloads everything (as before); any other
/// notice about a lesson (a summary, a task before the lesson, a change of time) reloads the lessons, so the
/// lists stop showing old states until the app is restarted.
NoticeReload noticeReload(String title, Object? data) {
  if (RegExp(r'book|cancel|Payment|Payout|Refund|approved|changes|review|Missed|rescheduled', caseSensitive: false).hasMatch(title)) {
    return NoticeReload.everything;
  }
  final lessonId = data is Map ? '${data['lesson_id'] ?? ''}' : '';
  if (lessonId.isNotEmpty || RegExp(r'lesson', caseSensitive: false).hasMatch(title)) return NoticeReload.lessons;
  return NoticeReload.nothing;
}
