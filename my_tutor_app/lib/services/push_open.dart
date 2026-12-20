/// What a tapped phone notification opens (Batch 3-fix, E.6).
/// Session 2 (I.6): joinLesson is the Join button on the "lesson starts now" notification.
enum PushOpenTarget { chat, ageApprovals, notifications, joinLesson }

/// [o] is what the phone passed with the tap: {'open': 'chat' | 'notifications' | 'lessons' | 'join_lesson',
/// 'lesson_id': the lesson to join (join_lesson),
/// 'conversation_id': …, 'notification_id': the server notification's id}. Older phone code sends no id.
/// [typeOf] gives the type saved with that notification ('age_change', …), or null when it is not known.
PushOpenTarget pushOpenTarget(Map<String, String> o, String? Function(String notificationId) typeOf) {
  if (o['open'] == 'chat' && (o['conversation_id'] ?? '').isNotEmpty) return PushOpenTarget.chat;
  if (o['open'] == 'join_lesson' && (o['lesson_id'] ?? '').isNotEmpty) return PushOpenTarget.joinLesson;
  final id = o['notification_id'] ?? '';
  if (id.isNotEmpty && typeOf(id) == 'age_change') return PushOpenTarget.ageApprovals;
  return PushOpenTarget.notifications;
}

/// Session 2 (P.3, Q.4): where a notice in the bell opens, before the older tab rules.
enum NoticeOpen { teachingTools, homework, lesson, weeklyReport, other }

/// [d] is the notice's saved data. A library answer opens the tutor's teaching tools (where the item and its
/// reason are); a notice about one lesson opens that lesson.
NoticeOpen noticeOpens(Map<String, dynamic> d, {required bool tutor}) {
  if (d['type'] == 'library' && tutor) return NoticeOpen.teachingTools;
  // Session 2 leftovers (13): a homework notice (new, answered, reviewed, a task before a lesson) carries only
  // the homework's id; it opens that homework in the workspace (it used to open nothing).
  if ('${d['homework_id'] ?? ''}'.isNotEmpty) return NoticeOpen.homework;
  // Feature 5 (20 Dec): the Friday report for parents opens the report itself.
  if (d['type'] == 'weekly_report' && '${d['report_id'] ?? ''}'.isNotEmpty) return NoticeOpen.weeklyReport;
  if ('${d['lesson_id'] ?? ''}'.isNotEmpty) return NoticeOpen.lesson;
  return NoticeOpen.other;
}
