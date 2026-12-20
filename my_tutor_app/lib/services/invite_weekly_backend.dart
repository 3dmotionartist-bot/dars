import '../data/backend.dart';

/// Features 4 and 5 (20 Dec 2026): server calls for the invite code and the weekly parent report,
/// kept here so backend.dart does not grow.
extension InviteWeeklyBackend on Backend {
  /// {enabled, pct, max_syp, cap_usd, monthly_cap, code?, invited?, rewarded_this_month?, rewards_total?,
  ///  my_discount?: {pct, cap_usd}}
  Future<Map<String, dynamic>> myInvite() async => Map<String, dynamic>.from((await db.rpc('my_invite')) as Map);

  /// {ok, discount, reason ('phone' when no discount), pct, cap_usd}
  Future<Map<String, dynamic>> redeemInviteCode(String code, String? device) async =>
      Map<String, dynamic>.from((await db.rpc('redeem_invite_code', params: {'p_code': code, 'p_device': device})) as Map);

  Future<void> noteDevice(String device) => db.rpc('note_device', params: {'p_device': device});

  Future<List<Map<String, dynamic>>> myWeeklyReports() async =>
      [for (final r in ((await db.rpc('my_weekly_reports')) as List? ?? const [])) Map<String, dynamic>.from(r as Map)];

  Future<Map<String, dynamic>> weeklyReport(String id) async =>
      Map<String, dynamic>.from((await db.rpc('weekly_report', params: {'p_id': id})) as Map);

  Future<bool> weeklyReportPref() async => (await db.rpc('my_weekly_report_pref')) != false;

  Future<void> setWeeklyReportPref(bool on) => db.rpc('set_weekly_report_pref', params: {'p_on': on});
}
