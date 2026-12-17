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
enum NoticeOpen { teachingTools, lesson, other }

/// [d] is the notice's saved data. A library answer opens the tutor's teaching tools (where the item and its
/// reason are); a notice about one lesson opens that lesson.
NoticeOpen noticeOpens(Map<String, dynamic> d, {required bool tutor}) {
  if (d['type'] == 'library' && tutor) return NoticeOpen.teachingTools;
  if ('${d['lesson_id'] ?? ''}'.isNotEmpty) return NoticeOpen.lesson;
  return NoticeOpen.other;
}
