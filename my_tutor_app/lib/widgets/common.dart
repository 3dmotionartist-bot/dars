import 'package:flutter/material.dart';
import '../data/models.dart';
import '../data/mock_data.dart';
import '../l10n.dart';
import '../theme.dart';
import '../services/desktop_rules.dart' show CallCloseChoice;
import '../premium/premium_logic.dart' show PremiumBadges, premiumBadgeText;

/// Round F: amounts are kept in dollars on the server and shown in Syrian pounds (dollars small) once the admin
/// has set the exchange rate (Settings → usd_to_syp). Rate 0 / display "USD" = dollars as before.
class Money {
  static double sypPerUsd = 0;
  static bool showSyp = true;
  static bool arabic = true;
  static bool get syp => showSyp && sypPerUsd > 0;
}

String usd(num v) => '\$${v % 1 == 0 ? v.toInt() : v.toStringAsFixed(2)}';

String _grouped(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// Round I1b/I1c: the one rounding for pounds, used by every screen (the dashboard's usdToSyp is the same).
/// × rate, then to hundredths of a pound (absorbs float noise and the 6th-decimal remainder of exact pound
/// amounts), then halves away from zero: 24.33 × 150 = 3,649.5 → 3,650; 27.663333 × 150 → 4,150.
int sypOf(num dollars) {
  final x = (dollars * Money.sypPerUsd * 100).round() / 100;
  return (x + (x >= 0 ? 1e-9 : -1e-9)).round();
}

/// Pounds for a dollar amount ("125,000 ل.س"), or dollars when no rate is set.
String moneyMain(num v) => Money.syp ? '${_grouped(sypOf(v))} ${Money.arabic ? 'ل.س' : 'SYP'}' : usd(v);

/// The price as shown everywhere: pounds with the dollar amount small after it ("125,000 ل.س ($10)").
String money(num v) => Money.syp ? '${moneyMain(v)} (${usd(v)})' : usd(v);

/// Build 83: an amount inside a sentence or after a label, without brackets inside brackets:
/// "20,050 ل.س (≈ $133.67)" (it showed "(20,050 ل.س ($133.67))").
String moneyApprox(num v) => Money.syp ? '${moneyMain(v)} (≈ ${usd(v)})' : usd(v);

/// Round G polish: "1–5", "3-4" or "10/12" never split across two lines (the line used to break after the dash).
String keepRangesTogether(String s) =>
    s.replaceAllMapped(RegExp(r'([0-9\u0660-\u0669])\s?([–\-/])\s?(?=[0-9\u0660-\u0669])'), (m) => '${m[1]}\u2060${m[2]}\u2060');

/// A price for big text: the pounds in [big], the dollar amount small and grey after them.
List<TextSpan> moneySpans(num v, TextStyle big) => [
      TextSpan(text: moneyMain(v), style: big),
      if (Money.syp) TextSpan(text: ' (${usd(v)})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.text3)),
    ];

/// Build 107 (6): an amount in a narrow card (Earnings, My students): the pounds big on one line and the dollars
/// small under them, each shrunk to fit. As one wrapping text it broke inside "(\$0.14)" and left ")" alone.
class MoneyAmount extends StatelessWidget {
  final num value;
  final TextStyle style;
  final bool center;
  const MoneyAmount(this.value, {super.key, required this.style, this.center = false});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(moneyMain(value), maxLines: 1, softWrap: false, style: style)),
          if (Money.syp)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('(${usd(value)})', maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.text3)),
            ),
        ],
      );
}

/// An amount the user typed (pounds when pounds are shown) → dollars for the server.
double toUsd(num typed) => Money.syp ? typed / Money.sypPerUsd : typed.toDouble();

/// Batch 3-fix2: dollars kept to the millionth (as the server stores them), so pounds typed come back exactly.
double usdExact(num dollars) => (dollars * 1e6).round() / 1e6;

/// A dollar amount → what the user types (pounds when pounds are shown).
double fromUsd(num dollars) => Money.syp ? sypOf(dollars).toDouble() : dollars.toDouble();

String two(int n) => n.toString().padLeft(2, '0');

String timeOf(BuildContext c, DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final ampm = d.hour < 12 ? (c.isAr ? 'ص' : 'AM') : (c.isAr ? 'م' : 'PM');
  return '$h:${two(d.minute)} $ampm';
}

String dayOf(BuildContext c, DateTime d) {
  final now = DateTime.now();
  final a = DateTime(now.year, now.month, now.day);
  final b = DateTime(d.year, d.month, d.day);
  final diff = b.difference(a).inDays;
  if (diff == 0) return c.tr('today');
  if (diff == 1) return c.tr('tomorrow');
  const keys = ['day_mon', 'day_tue', 'day_wed', 'day_thu', 'day_fri', 'day_sat', 'day_sun'];
  return '${c.tr(keys[d.weekday - 1])} ${d.day}/${d.month}';
}

String ago(BuildContext c, DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return c.isAr ? 'الآن' : 'now';
  if (m < 60) return c.isAr ? 'منذ $m د' : '${m}m';
  final h = m ~/ 60;
  if (h < 24) return c.isAr ? 'منذ $h س' : '${h}h';
  return c.isAr ? 'منذ ${h ~/ 24} يوم' : '${h ~/ 24}d';
}

/// Batch 2-fix: a message that stays on screen until "OK" (a short bar at the bottom was easy to miss).
Future<void> showNotice(BuildContext context, {required String title, required String text, IconData icon = Icons.info_outline_rounded}) {
  final ar = Directionality.of(context) == TextDirection.rtl;
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      key: const Key('notice-dialog'),
      icon: Icon(icon, color: AppColors.primary, size: 32),
      title: Text(title, textAlign: TextAlign.center),
      content: Text(text, textAlign: TextAlign.center, style: const TextStyle(height: 1.5)),
      actions: [TextButton(key: const Key('notice-ok'), onPressed: () => Navigator.pop(c), child: Text(ar ? 'حسناً' : 'OK'))],
    ),
  );
}

void toast(BuildContext context, String text, {IconData icon = Icons.check_circle_rounded}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      content: Row(children: [
        Icon(icon, color: Colors.white, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle())),
      ]),
    ));
}

/// Centers content and caps its width — makes every screen look right on web/desktop.
class MaxWidth extends StatelessWidget {
  final Widget child;
  final double max;
  const MaxWidth({super.key, required this.child, this.max = 1100});
  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.topCenter, heightFactor: 1, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: max), child: child));
}

class DarsLogo extends StatelessWidget {
  final double size;
  final bool light;
  const DarsLogo({super.key, this.size = 44, this.light = false});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: light ? Colors.white : AppColors.primary,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Stack(alignment: Alignment.center, children: [
        Text('د', style: TextStyle(fontSize: size * 0.58, fontWeight: FontWeight.w800, color: light ? AppColors.primary : Colors.white, height: 1.1)),
        PositionedDirectional(
          top: size * 0.16,
          end: size * 0.16,
          child: Container(width: size * 0.16, height: size * 0.16, decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle)),
        ),
      ]),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;
  final Color? borderColor;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color = Colors.white, this.borderColor});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor ?? AppColors.line),
          ),
          child: child,
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;
  final bool dot;

  /// Build 100 (24 Dec): a long label (e.g. «بانتظار موافقة المعلّم» on the Redmi) wraps inside the pill instead of
  /// running out of it over the next box. Only where the pill's width is bounded (a Wrap or a Column).
  final bool wrap;
  const Pill(this.text, {super.key, this.bg = AppColors.lavender, this.fg = AppColors.lavenderInk, this.icon, this.dot = false, this.wrap = false});
  @override
  Widget build(BuildContext context) {
    final label = Text(text, softWrap: wrap, style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w600));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot) ...[Container(width: 7, height: 7, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)), const SizedBox(width: 6)],
        if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
        if (wrap) Flexible(child: label) else label,
      ]),
    );
  }
}

class AvailablePill extends StatelessWidget {
  final bool available;
  const AvailablePill(this.available, {super.key});
  @override
  Widget build(BuildContext context) => available
      ? Pill(context.tr('available'), bg: AppColors.successSoft, fg: AppColors.success, dot: true)
      : Pill(context.tr('busy'), bg: AppColors.surface, fg: AppColors.text3, dot: true);
}

class Avatar extends StatelessWidget {
  final L name;
  final Color color;
  final double size;
  final bool online;
  final bool verified;
  final String photo; // profile photo link ('' = initials)
  const Avatar({super.key, required this.name, required this.color, this.size = 56, this.online = false, this.verified = false, this.photo = ''});
  @override
  Widget build(BuildContext context) {
    final n = name.of(context).replaceAll(RegExp(r'^(م\.|أ\.|د\.|الشيخ|Dr\.)\s*'), '');
    final initial = n.isEmpty ? '?' : n.substring(0, 1);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.32),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withOpacity(0.85), color]),
          ),
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          child: photo.isEmpty
              ? Text(initial, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.42, height: 1.2))
              : Image.network(
                  photo,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Text(initial, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.42, height: 1.2)),
                ),
        ),
        if (online)
          PositionedDirectional(
            bottom: -1,
            end: -1,
            child: Container(
              width: size * 0.26,
              height: size * 0.26,
              decoration: BoxDecoration(color: AppColors.success, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
            ),
          ),
      ]),
    );
  }
}

/// A name with the blue "verified" badge — only for tutors the Dars team approved (Round E2).
class VerifiedName extends StatelessWidget {
  final String text;
  final double size;
  final bool verified;
  const VerifiedName(this.text, {super.key, this.size = 16, this.verified = true});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800))),
        if (verified) ...[
          const SizedBox(width: 4),
          Icon(Icons.verified_rounded, color: AppColors.info, size: size + 2),
        ],
      ]);
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Row(children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ]),
    );
  }
}

class RatingRow extends StatelessWidget {
  final double rating;
  final int count;
  const RatingRow(this.rating, this.count, {super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.star_rounded, color: AppColors.accent, size: 18),
        const SizedBox(width: 2),
        Text(rating.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(width: 4),
        Text('($count)', style: const TextStyle(color: AppColors.text3, fontSize: 13)),
      ]);
}

/// Width ÷ height of a subject tile: 62 px icon + 6 + two lines of 12.5 px text (height 1.2) fit in a
/// 74 px-wide tile on a 360 px phone (74 / 0.7 = 105 px ≥ 62 + 6 + 30 + 2).
const subjectTileAspect = 0.7;

class SubjectTile extends StatelessWidget {
  final Subject subject;
  final VoidCallback onTap;
  const SubjectTile(this.subject, {super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 62,
          height: 62,
          decoration: BoxDecoration(
            color: subject.color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(subject.icon, color: subject.color, size: 30),
        ),
        const SizedBox(height: 6),
        // Batch 3-fix (E.12): long names ("اللغة الإنجليزية", "اختبارات دولية") take two lines instead of "…".
        Text(subject.name.of(context),
            key: const Key('subject-name'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.2)),
      ]),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action});
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
            child: Icon(icon, size: 40, color: AppColors.primary),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.text2)),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      ),
    );
  }
}

// ---- Tester 18 Dec: a list that could not load (no internet, a VPN) never says "nothing here" ----

String loadFailedTitle(bool ar) => ar ? 'تعذّر التحميل' : 'Could not load';
String loadFailedBody(bool ar) =>
    ar ? 'تحقّق من اتصالك بالإنترنت ثم حاول مجدداً.' : 'Check your internet connection, then try again.';
String loadRetryText(bool ar) => ar ? 'حاول مجدداً' : 'Try again';
String loadStaleText(bool ar) =>
    ar ? 'تعذّر تحديث القائمة، وهذه آخر نسخة محفوظة.' : 'Could not update the list. This is the last saved copy.';

/// What an empty list shows: [empty] only when the list really loaded; "could not load, try again" when the
/// load failed; a spinner while the first load is still running.
class ListEmptyOr extends StatelessWidget {
  final bool failed;
  final bool waiting;
  final Future<void> Function() retry;
  final Widget empty;
  const ListEmptyOr({super.key, required this.failed, required this.waiting, required this.retry, required this.empty});
  @override
  Widget build(BuildContext context) {
    final ar = Directionality.of(context) == TextDirection.rtl;
    if (failed) {
      return EmptyState(
        key: const Key('load-failed'),
        icon: Icons.cloud_off_rounded,
        title: loadFailedTitle(ar),
        body: loadFailedBody(ar),
        action: FilledButton.icon(key: const Key('load-retry'), onPressed: retry, icon: const Icon(Icons.refresh_rounded), label: Text(loadRetryText(ar))),
      );
    }
    if (waiting) return const Center(child: CircularProgressIndicator());
    return empty;
  }
}

/// Above a list that is shown but could not be updated (the copy kept on the device).
class LoadFailedBanner extends StatelessWidget {
  final Future<void> Function() retry;
  const LoadFailedBanner({super.key, required this.retry});
  @override
  Widget build(BuildContext context) {
    final ar = Directionality.of(context) == TextDirection.rtl;
    return Container(
      key: const Key('load-stale'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        const Icon(Icons.cloud_off_rounded, size: 18, color: Color(0xFFB26A00)),
        const SizedBox(width: 8),
        Expanded(child: Text(loadStaleText(ar), style: const TextStyle(fontSize: 13))),
        TextButton(onPressed: retry, child: Text(loadRetryText(ar))),
      ]),
    );
  }
}

/// Tutor result card (list & grid). Mirrors Modarby's card: photo, verified name, availability,
/// headline, subject tags, rating, AI match, price and package discount.
class TutorCard extends StatelessWidget {
  final Tutor tutor;
  final VoidCallback onTap;
  final bool favorite;
  final VoidCallback? onFavorite;
  /// Batch 5 (9.2): the tutor's top quality badges, already named (at most 2 shown).
  final List<String> badges;
  const TutorCard({super.key, required this.tutor, required this.onTap, this.favorite = false, this.onFavorite, this.badges = const []});

  @override
  Widget build(BuildContext context) {
    final t = tutor;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(name: t.name, color: t.color, photo: t.photoUrl, size: 64, online: t.available),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: VerifiedName(t.name.of(context), verified: !t.stub)),
                if (onFavorite != null)
                  InkWell(
                    onTap: onFavorite,
                    child: Icon(favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: favorite ? AppColors.danger : AppColors.text3, size: 22),
                  ),
              ]),
              const SizedBox(height: 2),
              Text(t.headline.of(context), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.text2, fontSize: 13.5, height: 1.4)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                RatingRow(t.rating, t.reviewCount),
                AvailablePill(t.available),
                if (t.isNew) Pill(context.tr('new_tutor'), bg: AppColors.accentSoft, fg: const Color(0xFFB7791F)),
                // Feature 9 (22 Dec): the premium plan's badge (empty list while Admin has the plan off)
                if (PremiumBadges.has(t.id))
                  Pill(premiumBadgeText(ar: context.isAr), key: const Key('premium-badge'), icon: Icons.workspace_premium_rounded, bg: AppColors.accentSoft, fg: const Color(0xFFB7791F)),
                for (final b in badges.take(2)) Pill(b, icon: Icons.workspace_premium_rounded, bg: AppColors.successSoft, fg: AppColors.success),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 28,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final id in t.subjectIds)
              Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Pill(MockData.subject(id).name.of(context), bg: AppColors.infoSoft, fg: AppColors.info)),
            for (final tag in t.tags.take(3)) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Pill(tag.of(context))),
          ]),
        ),
        const Divider(height: 22),
        Row(children: [
          if (t.instantBooking) ...[
            const Icon(Icons.flash_on_rounded, size: 16, color: AppColors.accent),
            Text(context.tr('instant_booking'), style: const TextStyle(fontSize: 12.5, color: AppColors.text2)),
          ],
          const Spacer(),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text.rich(TextSpan(children: [
              // Batch 3-fix2: my level's price (what booking charges); "from" only for the base price of an older server.
              if (t.levelPrice == null) TextSpan(text: '${context.tr('from')} ', style: const TextStyle(fontSize: 12, color: AppColors.text3)),
              ...moneySpans(t.priceForMe, const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
              TextSpan(text: context.tr('per_hour'), style: const TextStyle(fontSize: 12, color: AppColors.text3)),
            ])),
            if (t.hasPackages)
              Text('${context.tr('pkg_off')} ${t.maxDiscount}% ${context.tr('off')}', style: const TextStyle(fontSize: 11.5, color: AppColors.primary, fontWeight: FontWeight.w700)),
          ]),
        ]),
      ]),
    );
  }
}

/// Selectable option card used by wizards.
class ChoiceTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  /// Build 83: the choice is being saved: a small spinner instead of the tick, and taps wait.
  final bool busy;
  const ChoiceTile({super.key, required this.title, this.subtitle, this.icon, this.color = AppColors.primary, required this.selected, required this.onTap, this.busy = false});
  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: busy ? null : onTap,
      color: selected ? AppColors.primarySoft : Colors.white,
      borderColor: selected ? AppColors.primary : AppColors.line,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        if (icon != null) ...[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
            if (subtitle != null) Text(subtitle!, style: const TextStyle(color: AppColors.text2, fontSize: 13)),
          ]),
        ),
        if (busy)
          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))
        else
          Icon(selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: selected ? AppColors.primary : AppColors.line),
      ]),
    );
  }
}

class StepDots extends StatelessWidget {
  final int count;
  final int index;
  const StepDots({super.key, required this.count, required this.index});
  @override
  Widget build(BuildContext context) => Row(children: [
        for (int i = 0; i < count; i++)
          Expanded(
            child: Container(
              height: 5,
              margin: const EdgeInsetsDirectional.only(end: 6),
              decoration: BoxDecoration(color: i <= index ? AppColors.primary : AppColors.line, borderRadius: BorderRadius.circular(4)),
            ),
          ),
      ]);
}

class MenuRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? trailing;
  final Color color;
  final VoidCallback onTap;
  final int badge;
  const MenuRow({super.key, required this.icon, required this.title, required this.onTap, this.trailing, this.color = AppColors.ink, this.badge = 0});
  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: color == AppColors.ink ? AppColors.primary : color, size: 21),
      ),
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (badge > 0) Badge(label: Text('$badge')),
        if (trailing != null) Text(trailing!, style: const TextStyle(color: AppColors.text3)),
        const SizedBox(width: 4),
        Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: AppColors.text3),
      ]),
    );
  }
}


/// Batch 3-fix2 (test 1b, 360 px): the balance card — the label on its own line above the amount, so neither
/// breaks mid-word («رصي / دك / الحا / لي» with IBM Plex); a very large amount shrinks to fit.
class BalanceCard extends StatelessWidget {
  final String label;
  final String amount;
  final VoidCallback? onTap;
  const BalanceCard({super.key, required this.label, required this.amount, this.onTap});

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        color: AppColors.ink,
        borderColor: AppColors.ink,
        child: Row(children: [
          const Icon(Icons.account_balance_wallet_rounded, color: AppColors.accent, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, key: const Key('balance-label'), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xCCFFFFFF))),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(amount, key: const Key('balance-amount'), maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ]),
      );
}

/// Batch 3-fix2: a phone number or e-mail under the name — one line, left to right; a long one shrinks.
class AccountContactLine extends StatelessWidget {
  final String text;
  const AccountContactLine(this.text, {super.key});

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(text, key: const Key('account-contact'), maxLines: 1, softWrap: false, textDirection: TextDirection.ltr,
            style: const TextStyle(color: AppColors.text2)),
      );
}


/// Launch fixes (test 1c): the Windows app's X during a call or lesson. "Keep in the background" leaves the
/// call on with Dars in the tray (green dot); "Leave" ends it.
class LeaveCallDialog extends StatelessWidget {
  const LeaveCallDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return AlertDialog(
      key: const Key('leave-call-dialog'),
      title: Text(ar ? 'مغادرة الدرس؟' : 'Leave the lesson?', style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(ar
          ? 'إذا أبقيت الدرس في الخلفية تبقى الكاميرا والميكروفون يعملان، ويظهر ذلك على أيقونة درس بجانب الساعة.'
          : 'If you keep it in the background, your camera and microphone stay on; the Dars icon by the clock shows it.'),
      actions: [
        TextButton(key: const Key('leave-call-cancel'), onPressed: () => Navigator.pop(context, CallCloseChoice.cancel), child: Text(ar ? 'رجوع' : 'Back')),
        TextButton(
            key: const Key('leave-call-keep'),
            onPressed: () => Navigator.pop(context, CallCloseChoice.keepInBackground),
            child: Text(ar ? 'إبقاؤه في الخلفية' : 'Keep in the background')),
        FilledButton(
          key: const Key('leave-call-leave'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(context, CallCloseChoice.leave),
          child: Text(ar ? 'مغادرة' : 'Leave'),
        ),
      ],
    );
  }
}
