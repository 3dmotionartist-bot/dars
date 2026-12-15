import '../data/backend.dart';
import 'reminder_plan.dart';

/// Batch 4: server calls for reminder settings (6.2), emails (04) and the nudge (12.1), kept here so backend.dart
/// does not grow.
extension Batch4Backend on Backend {
  Future<ReminderSettings> myReminderSettings() async =>
      ReminderSettings.fromJson(Map<String, dynamic>.from((await db.rpc('my_reminder_settings')) as Map));

  Future<ReminderSettings> setReminderSettings(Map<String, dynamic> changes) async => ReminderSettings.fromJson(
      Map<String, dynamic>.from((await db.rpc('set_reminder_settings', params: {'p': changes})) as Map));

  /// Rings the other person of a chat. Returns whether their phone rings (false: a quiet notice).
  Future<bool> nudge(String toUserId) async {
    final r = await db.rpc('nudge', params: {'p_to': toUserId});
    return r is Map && r['rings'] == true;
  }
}
