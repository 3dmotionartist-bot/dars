// Feature 9 (22 Dec 2026): the premium tutor plan («الاشتراك المميز») — the plain logic, no Flutter widgets.
// A tutor pays a monthly fee from their Dars balance and gets a «مميز» badge, a small lift in search, profile view
// and booking numbers, more room for their items and more AI drafts. Admin has three separate switches (the whole
// plan, the search lift, wallet charges); while the whole plan is off the server says enabled = false and the app
// shows nothing of it. Old servers have none of this: also nothing shown.

String _s(Object? v) => v == null ? '' : '$v';
int _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v)) ?? 0;
double _d(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v)) ?? 0;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse(_s(v))?.toLocal();

/// One charge of the plan, as the tutor sees it.
class PremiumCharge {
  const PremiumCharge({required this.amount, required this.at, this.periodEnd, this.refunded = false});
  final double amount;
  final DateTime? at;
  final DateTime? periodEnd;
  final bool refunded;
}

/// What the plan gives, with the numbers Admin set.
class PremiumExtras {
  const PremiumExtras({
    this.searchLift = false,
    this.liftMinRating = 4.5,
    this.liftMinReviews = 3,
    this.itemLimit = 1000,
    this.aiAccess = false,
    this.aiExtraDaily = 0,
    this.commission,
  });
  final bool searchLift;
  final double liftMinRating;
  final int liftMinReviews;
  final int itemLimit;
  final bool aiAccess;
  final int aiExtraDaily;

  /// The lower commission (0.10 = 10%), or null when the plan does not change it.
  final double? commission;

  static PremiumExtras fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    final c = m['commission'];
    return PremiumExtras(
      searchLift: m['search_lift'] == true,
      liftMinRating: m['lift_min_rating'] == null ? 4.5 : _d(m['lift_min_rating']),
      liftMinReviews: m['lift_min_reviews'] == null ? 3 : _i(m['lift_min_reviews']),
      itemLimit: m['item_limit'] == null ? 1000 : _i(m['item_limit']),
      aiAccess: m['ai_access'] == true,
      aiExtraDaily: _i(m['ai_extra_daily']),
      commission: c == null || _d(c) <= 0 ? null : _d(c),
    );
  }
}

/// What the tutor's plan screen shows (server premium_info).
class PremiumInfo {
  const PremiumInfo({
    this.enabled = false,
    this.chargesOn = false,
    this.canJoin = false,
    this.priceUsd = 0,
    this.periodDays = 30,
    this.graceDays = 3,
    this.balanceUsd = 0,
    this.extras = const PremiumExtras(),
    this.premium = false,
    this.status = 'none',
    this.autoRenew = false,
    this.periodEnd,
    this.graceUntil,
    this.granted = false,
    this.views30d,
    this.bookings30d,
    this.students30d,
    this.charges = const [],
  });

  final bool enabled;
  final bool chargesOn;
  final bool canJoin;
  final double priceUsd;
  final int periodDays;
  final int graceDays;
  final double balanceUsd;
  final PremiumExtras extras;
  final bool premium;

  /// none, active, grace, expired
  final String status;
  final bool autoRenew;
  final DateTime? periodEnd;
  final DateTime? graceUntil;

  /// The last period was given by the Dars team (no charge).
  final bool granted;
  final int? views30d;
  final int? bookings30d;
  final int? students30d;
  final List<PremiumCharge> charges;

  static PremiumInfo fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    if (m['enabled'] != true) return const PremiumInfo();
    final st = m['stats'] is Map ? m['stats'] as Map : null;
    return PremiumInfo(
      enabled: true,
      chargesOn: m['charges_on'] == true,
      canJoin: m['can_join'] == true,
      priceUsd: _d(m['price_usd']),
      periodDays: m['period_days'] == null ? 30 : _i(m['period_days']),
      graceDays: m['grace_days'] == null ? 3 : _i(m['grace_days']),
      balanceUsd: _d(m['balance_usd']),
      extras: PremiumExtras.fromJson(m['extras']),
      premium: m['premium'] == true,
      status: _s(m['status']).isEmpty ? 'none' : _s(m['status']),
      autoRenew: m['auto_renew'] == true,
      periodEnd: _t(m['period_end']),
      graceUntil: _t(m['grace_until']),
      granted: m['granted'] == true,
      views30d: st == null ? null : _i(st['views_30d']),
      bookings30d: st == null ? null : _i(st['bookings_30d']),
      students30d: st == null ? null : _i(st['students_30d']),
      charges: [
        for (final c in (m['charges'] is List ? m['charges'] as List : const []))
          if (c is Map)
            PremiumCharge(amount: _d(c['amount']), at: _t(c['at']), periodEnd: _t(c['period_end']), refunded: c['refunded'] == true),
      ],
    );
  }

  /// Demo mode (no server): on, not joined yet, so every part of the screen can be tried.
  static const demo = PremiumInfo(
    enabled: true,
    chargesOn: true,
    canJoin: true,
    priceUsd: 5,
    balanceUsd: 42,
    extras: PremiumExtras(searchLift: true, aiAccess: true, aiExtraDaily: 10),
  );

  /// Can the tutor afford a charge now (held earnings are not counted by the server either).
  bool get canAfford => balanceUsd + 1e-9 >= priceUsd;

  /// The one main action the screen offers.
  PremiumAction get action {
    if (!enabled) return PremiumAction.none;
    if (status == 'grace') return PremiumAction.renewNow;
    if (status == 'active' && premium && autoRenew) return PremiumAction.stop;
    if (status == 'active' && premium && !autoRenew) return PremiumAction.resume;
    return PremiumAction.join;
  }

  /// Does that action take money now (join, or renew in grace). Resuming renewal charges at the end of the days.
  bool get chargesNow => action == PremiumAction.join || action == PremiumAction.renewNow;

  /// Why the main action can't be done now, or null.
  String? blocked({required bool ar}) {
    if (action == PremiumAction.stop || action == PremiumAction.none) return null;
    if (!canJoin) return ar ? 'الاشتراك المميز للمعلمين المقبولين فقط.' : 'The premium plan is for approved tutors.';
    if (!chargesOn) return ar ? 'الاشتراك المميز متوقف مؤقتاً. جرّب لاحقاً.' : 'Premium sign-up is paused for now. Try again later.';
    if (chargesNow && !canAfford) return ar ? 'رصيدك لا يكفي. اشحن محفظتك أولاً.' : 'Your balance is not enough. Top up your wallet first.';
    return null;
  }

  /// When the next charge would happen after the action (for the confirmation).
  DateTime nextRenewal(DateTime now) => switch (action) {
        PremiumAction.resume => periodEnd ?? now.add(Duration(days: periodDays)),
        PremiumAction.renewNow => (periodEnd != null && periodEnd!.isAfter(now.subtract(Duration(days: graceDays))) ? periodEnd! : now)
            .add(Duration(days: periodDays)),
        _ => now.add(Duration(days: periodDays)),
      };
}

enum PremiumAction { none, join, renewNow, resume, stop }

/// The tutors who have the badge now (server premium_tutor_ids). Kept here so the shared tutor card, which has
/// no AppState above it in some tests, can show the badge. Empty while the plan is off.
class PremiumBadges {
  PremiumBadges._();
  static Set<String> _ids = const {};
  static Set<String> get ids => _ids;
  static bool has(String tutorId) => _ids.contains(tutorId);

  /// Replaces the list; true when it changed.
  static bool set(Iterable<String> ids) {
    final next = ids.toSet();
    if (next.length == _ids.length && next.containsAll(_ids)) return false;
    _ids = Set.unmodifiable(next);
    return true;
  }

  static List<String> parse(Object? raw) => [for (final x in (raw is List ? raw : const [])) if (_s(x).isNotEmpty) _s(x)];
}

/// The badge's words.
String premiumBadgeText({required bool ar}) => ar ? 'مميز' : 'Premium';
