/// What a tapped phone notification opens (Batch 3-fix, E.6).
enum PushOpenTarget { chat, ageApprovals, notifications }

/// [o] is what the phone passed with the tap: {'open': 'chat' | 'notifications' | 'lessons',
/// 'conversation_id': …, 'notification_id': the server notification's id}. Older phone code sends no id.
/// [typeOf] gives the type saved with that notification ('age_change', …), or null when it is not known.
PushOpenTarget pushOpenTarget(Map<String, String> o, String? Function(String notificationId) typeOf) {
  if (o['open'] == 'chat' && (o['conversation_id'] ?? '').isNotEmpty) return PushOpenTarget.chat;
  final id = o['notification_id'] ?? '';
  if (id.isNotEmpty && typeOf(id) == 'age_change') return PushOpenTarget.ageApprovals;
  return PushOpenTarget.notifications;
}
