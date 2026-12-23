import '../data/backend.dart';
import 'premium_logic.dart';

/// Feature 9 (22 Dec 2026): server calls for the premium tutor plan, kept here so backend.dart does not grow.
extension PremiumBackend on Backend {
  /// The whole plan's switch (Admin → Settings). Old servers have no such setting: off.
  Future<bool> premiumEnabled() async {
    final v = await setting('premium_enabled');
    return v == true || v == 'true';
  }

  /// Who has the badge now (empty while the plan is off, or on an old server).
  Future<List<String>> premiumTutorIds() async {
    try {
      return PremiumBadges.parse(await db.rpc('premium_tutor_ids'));
    } catch (_) {
      return const [];
    }
  }

  Future<PremiumInfo> premiumInfo() async => PremiumInfo.fromJson(await db.rpc('premium_info'));

  /// [priceUsd] is the price the tutor saw; the server refuses a price that changed.
  Future<PremiumInfo> premiumSubscribe(double priceUsd) async =>
      PremiumInfo.fromJson(await db.rpc('premium_subscribe', params: {'p_price': priceUsd}));

  Future<PremiumInfo> premiumCancel() async => PremiumInfo.fromJson(await db.rpc('premium_cancel'));

  /// A student or parent opened a premium tutor's profile (counted once a day; nothing while the plan is off).
  Future<void> premiumLogView(String tutorId) async {
    try {
      await db.rpc('premium_log_view', params: {'p_tutor': tutorId});
    } catch (_) {/* only a number on the tutor's screen */}
  }
}
