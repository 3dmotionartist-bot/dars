import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../l10n.dart';
import '../screens/shared/wallet_screen.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'premium_backend.dart';
import 'premium_logic.dart';

// Feature 9 (22 Dec 2026): the tutor's premium plan screen — what it gives, the price, switch on, stop renewal,
// the numbers of the last 30 days and the charges. Opened from Account only while Admin has the plan on.

bool _live(BuildContext c) {
  try {
    return c.read<AppState>().live;
  } on ProviderNotFoundException {
    return false;
  }
}

String premiumDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

class PremiumPlanScreen extends StatefulWidget {
  const PremiumPlanScreen({super.key, this.initial});

  /// For the tests and the demo: start from this instead of asking the server.
  final PremiumInfo? initial;

  @override
  State<PremiumPlanScreen> createState() => _PremiumPlanScreenState();
}

class _PremiumPlanScreenState extends State<PremiumPlanScreen> {
  PremiumInfo? _info;
  String? _error;

  /// A server call is running (the buttons wait; the confirmation dialog itself is not "busy").
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _info = widget.initial;
    if (_info == null) unawaited(_load());
  }

  Future<void> _load() async {
    if (!_live(context)) {
      setState(() => _info = PremiumInfo.demo);
      return;
    }
    try {
      final i = await Backend.I.premiumInfo();
      if (mounted) {
        setState(() {
          _info = i;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = Backend.errorText(e));
    }
  }

  Future<void> _afterChange(PremiumInfo i) async {
    setState(() => _info = i);
    if (_live(context)) {
      final app = context.read<AppState>();
      unawaited(app.loadPremium());
      unawaited(app.refresh().catchError((_) {})); // the wallet shows the charge
    }
  }

  Future<void> _main() async {
    final i = _info!;
    final ar = context.isAr;
    final problem = i.blocked(ar: ar);
    if (problem != null) {
      toast(context, problem, icon: Icons.info_outline);
      return;
    }
    if (i.action == PremiumAction.stop) return _stop();
    final now = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'تشغيل الاشتراك المميز' : 'Switch on the premium plan'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            i.chargesNow
                ? (ar
                    ? 'يُخصم ${moneyApprox(i.priceUsd)} من رصيدك في درس الآن، ثم كل ${i.periodDays} يوماً.'
                    : '${moneyApprox(i.priceUsd)} is taken from your Dars balance now, then every ${i.periodDays} days.')
                : (ar
                    ? 'لا يُخصم شيء الآن. يُخصم ${moneyApprox(i.priceUsd)} من رصيدك عند التجديد.'
                    : 'Nothing is taken now. ${moneyApprox(i.priceUsd)} is taken from your balance at renewal.'),
            style: const TextStyle(height: 1.5),
          ),
          const SizedBox(height: 8),
          Text(ar ? 'التجديد القادم: ${premiumDate(i.nextRenewal(now))}' : 'Next renewal: ${premiumDate(i.nextRenewal(now))}',
              key: const Key('premium-confirm-date'), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(ar ? 'يمكنك إيقاف التجديد في أي وقت، وتبقى الأيام المدفوعة.' : 'You can stop renewal any time; the paid days stay.',
              style: const TextStyle(color: AppColors.text2, height: 1.5)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.tr('cancel'))),
          FilledButton(key: const Key('premium-confirm'), onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'تشغيل' : 'Switch on')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (!_live(context)) {
      // demo: as the server would answer
      return _afterChange(PremiumInfo(
        enabled: true,
        chargesOn: true,
        canJoin: true,
        priceUsd: i.priceUsd,
        balanceUsd: i.chargesNow ? i.balanceUsd - i.priceUsd : i.balanceUsd,
        extras: i.extras,
        premium: true,
        status: 'active',
        autoRenew: true,
        periodEnd: i.nextRenewal(now),
        views30d: 0,
        bookings30d: 0,
        students30d: 0,
        charges: [if (i.chargesNow) PremiumCharge(amount: i.priceUsd, at: now), ...i.charges],
      ));
    }
    setState(() => _busy = true);
    try {
      final n = await Backend.I.premiumSubscribe(i.priceUsd);
      if (!mounted) return;
      toast(context, ar ? 'اشتراكك المميز شغّال' : 'Your premium plan is on');
      await _afterChange(n);
    } catch (e) {
      if (!mounted) return;
      toast(context, Backend.errorText(e), icon: Icons.error_outline);
      unawaited(_load()); // e.g. the price changed: show the new one
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    final i = _info!;
    final ar = context.isAr;
    final grace = i.status == 'grace';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'إيقاف التجديد' : 'Stop renewal'),
        content: Text(
          grace
              ? (ar ? 'ينتهي اشتراكك المميز الآن ولا يُخصم شيء.' : 'Your premium plan ends now and nothing is taken.')
              : (ar
                  ? 'يبقى اشتراكك المميز حتى ${premiumDate(i.periodEnd ?? DateTime.now())}، ثم ينتهي ولا يُخصم شيء بعدها.'
                  : 'Your premium plan stays until ${premiumDate(i.periodEnd ?? DateTime.now())}, then ends. Nothing more is taken.'),
          style: const TextStyle(height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'رجوع' : 'Back')),
          FilledButton(key: const Key('premium-stop-confirm'), style: FilledButton.styleFrom(backgroundColor: AppColors.danger), onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'إيقاف التجديد' : 'Stop renewal')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (!_live(context)) {
      return _afterChange(PremiumInfo(
        enabled: true,
        chargesOn: i.chargesOn,
        canJoin: i.canJoin,
        priceUsd: i.priceUsd,
        balanceUsd: i.balanceUsd,
        extras: i.extras,
        premium: !grace,
        status: grace ? 'expired' : 'active',
        autoRenew: false,
        periodEnd: i.periodEnd,
        charges: i.charges,
      ));
    }
    setState(() => _busy = true);
    try {
      final n = await Backend.I.premiumCancel();
      if (!mounted) return;
      await _afterChange(n);
    } catch (e) {
      if (mounted) toast(context, Backend.errorText(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final i = _info;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text(ar ? 'الاشتراك المميز' : 'Premium plan', style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: i == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      TextButton(onPressed: _load, child: Text(ar ? 'أعد المحاولة' : 'Try again')),
                    ]),
            )
          : !i.enabled
              ? Center(child: Text(ar ? 'الاشتراك المميز غير متاح الآن.' : 'The premium plan is not available now.', key: const Key('premium-off')))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: MaxWidth(
                    max: 720,
                    child: ListView(padding: const EdgeInsets.all(16), children: [
                      _statusCard(context, i),
                      if (i.premium && i.views30d != null) ...[const SizedBox(height: 12), _stats(context, i)],
                      const SizedBox(height: 16),
                      SectionTitle(ar ? 'ماذا يعطيك' : 'What you get'),
                      _extras(context, i),
                      if (i.charges.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        SectionTitle(ar ? 'الخصومات' : 'Charges'),
                        AppCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(children: [
                            for (final c in i.charges)
                              ListTile(
                                dense: true,
                                leading: Icon(c.refunded ? Icons.undo_rounded : Icons.receipt_long_rounded, color: AppColors.text3),
                                title: Text(money(c.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(c.at == null ? '' : premiumDate(c.at!)),
                                trailing: c.refunded ? Pill(ar ? 'أُعيد' : 'Refunded', bg: AppColors.surface, fg: AppColors.text2) : null,
                              ),
                          ]),
                        ),
                      ],
                    ]),
                  ),
                ),
    );
  }

  Widget _statusCard(BuildContext context, PremiumInfo i) {
    final ar = context.isAr;
    final problem = i.blocked(ar: ar);
    final String head;
    final String line;
    switch (i.status) {
      case 'grace':
        head = ar ? 'اشحن رصيدك لتحافظ على اشتراكك' : 'Top up to keep your plan';
        line = ar
            ? 'رصيدك لم يكفِ للتجديد. تبقى المزايا حتى ${premiumDate(i.graceUntil ?? DateTime.now())}، ونجدّد وحدنا عندما يكفي رصيدك.'
            : 'Your balance was not enough to renew. The extras stay until ${premiumDate(i.graceUntil ?? DateTime.now())}, and we renew by ourselves once your balance is enough.';
      // 24 Dec (premium test, note 2): wallet charges switched off by Dars = renewal paused, before or after the end date
      case 'active' when i.premium && i.autoRenew && (!i.chargesOn || (i.periodEnd != null && i.periodEnd!.isBefore(DateTime.now()))):
        head = ar ? 'اشتراكك المميز شغّال' : 'Your premium plan is on';
        line = ar ? 'التجديد متوقف مؤقتاً من درس، ولا يُخصم شيء الآن. يبقى اشتراكك شغّالاً.' : 'Renewal is paused by Dars and nothing is taken now. Your plan keeps working.';
      case 'active' when i.premium && i.autoRenew:
        head = ar ? 'اشتراكك المميز شغّال' : 'Your premium plan is on';
        line = ar
            ? 'يتجدد في ${premiumDate(i.periodEnd!)} بـ ${moneyApprox(i.priceUsd)} من رصيدك.'
            : 'Renews on ${premiumDate(i.periodEnd!)} for ${moneyApprox(i.priceUsd)} from your balance.';
      case 'active' when i.premium:
        head = ar ? (i.granted ? 'أيام مميزة من درس' : 'اشتراكك المميز شغّال') : (i.granted ? 'Premium days from Dars' : 'Your premium plan is on');
        line = ar
            ? 'ينتهي في ${premiumDate(i.periodEnd!)} ولن يتجدد. يمكنك تشغيل التجديد متى شئت.'
            : 'Ends on ${premiumDate(i.periodEnd!)} and won\'t renew. You can switch renewal on any time.';
      default:
        head = ar ? 'تميّز عن غيرك بـ ${moneyApprox(i.priceUsd)} كل ${i.periodDays} يوماً' : 'Stand out for ${moneyApprox(i.priceUsd)} every ${i.periodDays} days';
        line = ar
            ? 'يُخصم من رصيدك في درس (أرباحك أو شحن بإيصال). رصيدك المتاح: ${moneyApprox(i.balanceUsd)}.'
            : 'Taken from your Dars balance (your earnings or a top-up by receipt). Available balance: ${moneyApprox(i.balanceUsd)}.';
    }
    final label = switch (i.action) {
      PremiumAction.stop => ar ? 'إيقاف التجديد' : 'Stop renewal',
      PremiumAction.resume => ar ? 'تشغيل التجديد' : 'Switch renewal on',
      PremiumAction.renewNow => ar ? 'جدّد الآن' : 'Renew now',
      _ => ar ? 'شغّل الاشتراك المميز' : 'Switch on premium',
    };
    return AppCard(
      key: const Key('premium-status'),
      borderColor: i.premium ? AppColors.accent : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.workspace_premium_rounded, color: AppColors.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(head, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          if (i.premium) const PremiumBadge(),
        ]),
        const SizedBox(height: 8),
        Text(line, style: const TextStyle(color: AppColors.text2, height: 1.5)),
        if (problem != null) ...[
          const SizedBox(height: 8),
          Text(problem, key: const Key('premium-blocked'), style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (i.action == PremiumAction.stop)
            OutlinedButton(key: const Key('premium-main'), onPressed: _busy ? null : _main, child: Text(label))
          else
            FilledButton.icon(
              key: const Key('premium-main'),
              onPressed: problem == null && !_busy ? _main : null,
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Icon(Icons.workspace_premium_rounded),
              label: Text(label),
            ),
          if (i.status == 'grace') TextButton(key: const Key('premium-grace-stop'), onPressed: _busy ? null : _stop, child: Text(ar ? 'إنهاء الاشتراك' : 'End the plan')),
          if (i.chargesNow && !i.canAfford)
            TextButton.icon(
              key: const Key('premium-top-up'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen())),
              icon: const Icon(Icons.account_balance_wallet_outlined),
              label: Text(ar ? 'اشحن رصيدك' : 'Top up'),
            ),
        ]),
      ]),
    );
  }

  Widget _stats(BuildContext context, PremiumInfo i) {
    final ar = context.isAr;
    Widget n(String v, String label, Key key) => Expanded(
          child: Column(key: key, children: [
            Text(v, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: AppColors.primary)),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.text2, fontSize: 12.5)),
          ]),
        );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ar ? 'آخر 30 يوماً' : 'Last 30 days', style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Row(children: [
          n('${i.views30d ?? 0}', ar ? 'زيارة لملفك' : 'profile views', const Key('premium-views')),
          n('${i.bookings30d ?? 0}', ar ? 'حجز' : 'bookings', const Key('premium-bookings')),
          n('${i.students30d ?? 0}', ar ? 'طالب' : 'students', const Key('premium-students')),
        ]),
        const SizedBox(height: 8),
        Text(ar ? 'الزيارات تُحسب منذ أن صار اشتراكك مميزاً، مرة واحدة يومياً لكل زائر.' : 'Views count since your plan started, once a day per visitor.',
            style: const TextStyle(color: AppColors.text3, fontSize: 12)),
      ]),
    );
  }

  Widget _extras(BuildContext context, PremiumInfo i) {
    final ar = context.isAr;
    final e = i.extras;
    Widget row(IconData icon, String title, String sub) => ListTile(
          leading: Icon(icon, color: AppColors.primary),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(sub, style: const TextStyle(height: 1.4)),
        );
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: [
        row(Icons.workspace_premium_rounded, ar ? 'شارة «مميز»' : 'A «مميز» badge',
            ar ? 'تظهر على بطاقتك وملفك للطلاب.' : 'Shown on your card and profile to students.'),
        if (e.searchLift)
          row(Icons.trending_up_rounded, ar ? 'رفع بسيط في البحث' : 'A small lift in search',
              ar
                  ? 'في ترتيب «الأنسب» فقط، بين المعلمين المناسبين لبحث الطالب، إذا كان تقييمك ${e.liftMinRating} أو أكثر ولديك ${e.liftMinReviews} تقييمات على الأقل.'
                  : 'Only in the best-match order, among tutors who match the student\'s search, if your rating is ${e.liftMinRating} or more with at least ${e.liftMinReviews} reviews.'),
        row(Icons.insights_rounded, ar ? 'أرقام ملفك' : 'Your numbers',
            ar ? 'زيارات ملفك وحجوزاتك في آخر 30 يوماً.' : 'Profile views and bookings of the last 30 days.'),
        row(Icons.folder_copy_outlined, ar ? 'مساحة أكبر لموادك' : 'More room for your items',
            ar ? 'حتى ${e.itemLimit} مادة ولعبة وقالب خطة (500 لغيرك).' : 'Up to ${e.itemLimit} materials, games and plan templates (500 for others).'),
        if (e.aiAccess)
          row(Icons.auto_awesome_rounded, ar ? 'مساعد الذكاء الاصطناعي' : 'The AI assistant',
              ar
                  ? 'عندما يكون شغّالاً في درس${e.aiExtraDaily > 0 ? '، مع ${e.aiExtraDaily} مسودة إضافية يومياً' : ''}.'
                  : 'When it is on in Dars${e.aiExtraDaily > 0 ? ', with ${e.aiExtraDaily} extra drafts a day' : ''}.'),
        if (e.commission != null)
          row(Icons.percent_rounded, ar ? 'عمولة أقل' : 'Lower commission',
              ar ? 'عمولة درس على دروسك ${(e.commission! * 100).round()}%.' : 'Dars\'s commission on your lessons is ${(e.commission! * 100).round()}%.'),
      ]),
    );
  }
}

/// The «مميز» badge on a tutor's card and profile.
class PremiumBadge extends StatelessWidget {
  const PremiumBadge({super.key});
  @override
  Widget build(BuildContext context) => Pill(premiumBadgeText(ar: context.isAr),
      key: const Key('premium-badge'), icon: Icons.workspace_premium_rounded, bg: AppColors.accentSoft, fg: const Color(0xFFB7791F));
}
