import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../services/price_rule.dart';
import '../../services/after_lesson.dart';
import '../../widgets/media.dart';
import '../shared/edit_profile_screen.dart';
import '../shared/chat_screen.dart';
import 'booking_screen.dart';
import '../../premium/premium_backend.dart';
import '../../premium/premium_logic.dart';
import '../../premium/premium_screen.dart' show PremiumBadge;
import '../../data/backend.dart';

class TutorProfileScreen extends StatefulWidget {
  final Tutor tutor;
  const TutorProfileScreen({super.key, required this.tutor});
  @override
  State<TutorProfileScreen> createState() => _TutorProfileScreenState();
}

class _TutorProfileScreenState extends State<TutorProfileScreen> {
  bool _more = false;
  // Build 107 (13): a parent with children starts on the first child's level (the price a child's lesson is charged at).
  late String _level = _startLevel(context.read<AppState>());
  static String _startLevel(AppState app) {
    if (app.role == UserRole.parent && app.childProfiles.isNotEmpty) {
      final c = '${app.childProfiles.first['level_id'] ?? ''}';
      if (c.isNotEmpty) return c;
    }
    return app.levelId;
  }

  // Live app: the full "about" text and the reviews load when the profile opens (Stage 3 B3).
  Tutor? _full;
  TutorSchedule? _schedule; // live: the tutor's real working hours
  Map<String, double>? _prices; // Batch 3-fix2: the server's price for each level he teaches
  double? _quote; // Batch 3-fix2: the price booking charges me (my level)
  List<Review>? _reviews;
  bool _moreReviews = false;
  bool _loadingReviews = false;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    // Feature 9 (22 Dec): a visit to a premium tutor's profile counts for their numbers (once a day)
    if (app.live && widget.tutor.id != app.me.id && PremiumBadges.has(widget.tutor.id)) unawaited(Backend.I.premiumLogView(widget.tutor.id));
    if (app.live && widget.tutor.id != app.me.id) {
      app.tutorDetails(widget.tutor.id).then((t) {
        if (mounted && t != null) setState(() => _full = t);
      });
    } else if (app.live) {
      // 24 Dec (premium test, note 4): my own public profile — the numbers students see (students, rating);
      // my own copy is built from my tutor row, which has no student count. The rest stays my own.
      app.tutorDetails(widget.tutor.id).then((t) {
        if (mounted && t != null) setState(() => _full = widget.tutor.withNumbersFrom(t));
      });
    }
    // Round H3: the tutor opening his own profile sees his reviews too, to answer them.
    if (app.live) WidgetsBinding.instance.addPostFrameCallback((_) => _loadReviews());
    if (app.live) {
      app.scheduleFor(widget.tutor).then((s) {
        if (mounted) setState(() => _schedule = s);
      });
      // Batch 3-fix2: the same prices as the list and the booking steps (server rule).
      app.tutorPrices(widget.tutor).then((p) {
        if (mounted && p != null) setState(() => _prices = p);
      });
      app.priceQuote(widget.tutor).then((q) {
        if (mounted && q != null) setState(() => _quote = q.hourly);
      });
    }
  }

  bool get _mine {
    final app = context.read<AppState>();
    return app.live && app.role == UserRole.tutor && widget.tutor.id == app.me.id;
  }

  /// Round H3: one answer per review, from the tutor's own profile.
  Future<void> _reply(Review r) async {
    final ctl = TextEditingController();
    final ar = context.isAr;
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'ردّ على التقييم' : 'Reply to the review'),
        content: TextField(
          controller: ctl,
          maxLines: 4,
          maxLength: 1000,
          decoration: InputDecoration(hintText: ar ? 'شكراً على رأيك…' : 'Thanks for your feedback…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: Text(ar ? 'نشر (مرة واحدة)' : 'Publish (once)')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    if (await context.read<AppState>().replyToReview(r, text) && mounted) {
      setState(() {
        _reviews = null;
        _moreReviews = false;
      });
      await _loadReviews();
    }
  }

  Future<void> _loadReviews() async {
    if (_loadingReviews) return;
    setState(() => _loadingReviews = true);
    try {
      final page = await context.read<AppState>().tutorReviews(widget.tutor.id, offset: _reviews?.length ?? 0);
      if (!mounted) return;
      setState(() {
        _reviews = [...?_reviews, ...page];
        _moreReviews = page.length == 20;
      });
    } catch (_) {
      _reviews ??= const [];
    } finally {
      if (mounted) setState(() => _loadingReviews = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _full ?? widget.tutor;
    final reviewList = _reviews ?? t.reviews;
    final app = context.watch<AppState>();
    // Batch 3-fix2: one price rule. A signed-in student / parent is charged at their own level (the server's
    // rule), so that level's price is shown; visitors may pick a level.
    // Build 107 (13, T.4): a parent books for children at their levels, so a parent with children picks the level here.
    final ownFixed = app.live && app.loggedIn && app.role != UserRole.tutor && app.levelId.isNotEmpty && widget.tutor.id != app.me.id
        && !(app.role == UserRole.parent && app.childProfiles.isNotEmpty);
    final shownLevel = ownFixed ? app.levelId : _level;
    final level = MockData.levels.firstWhere((l) => l.id == shownLevel, orElse: () => MockData.levels[3]);
    double priceOf(String lv) => hourlyPriceFor(
          level: lv,
          table: _prices,
          ownLevel: app.levelId,
          quote: _quote,
          listPrice: widget.tutor.levelPrice,
          base: t.pricePerHour.toDouble(),
          factor: MockData.levels.firstWhere((l) => l.id == lv, orElse: () => MockData.levels[3]).priceFactor,
        );
    final levelPrice = priceOf(shownLevel);
    final wide = MediaQuery.of(context).size.width >= 900;

    final header = AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(name: t.name, color: t.color, photo: t.photoUrl, size: 84, online: t.available),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              VerifiedName(t.name.of(context), size: 20, verified: !t.stub),
              const SizedBox(height: 4),
              Text(t.headline.of(context), style: const TextStyle(color: AppColors.text2, height: 1.4)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                AvailablePill(t.available),
                if (t.instantBooking) Pill(context.tr('instant_booking'), icon: Icons.flash_on_rounded, bg: AppColors.accentSoft, fg: const Color(0xFFB7791F)),
                if (t.isNew) Pill(context.tr('new_tutor'), bg: AppColors.infoSoft, fg: AppColors.info),
                if (PremiumBadges.has(t.id)) const PremiumBadge(), // Feature 9 (22 Dec)
                // Batch 6 (9.5): switched on by the Dars team after checking the tutor's record
                if (t.recordChecked)
                  Tooltip(
                    message: context.tr('record_checked_b'),
                    child: Pill(context.tr('record_checked'), key: const Key('record-checked'), icon: Icons.verified_user_rounded, bg: AppColors.successSoft, fg: AppColors.success),
                  ),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          _stat(t.rating.toStringAsFixed(1), '${t.reviewCount} ${context.tr('reviews')}', Icons.star_rounded, AppColors.accent),
          _stat('${t.hoursTaught}', context.tr('hours_taught'), Icons.schedule_rounded, AppColors.info),
          _stat('${t.students}', context.tr('students'), Icons.groups_rounded, AppColors.primary),
        ]),
        // Batch 5 (9.1, 9.2): stats with enough behind them, and the badges students gave
        if (app.tutorExtras[t.id] case final x? when x.hasStats || x.badges.isNotEmpty) ...[
          const SizedBox(height: 14),
          TutorExtrasView(extras: x, badges: app.reviewBadges),
        ],
      ]),
    );

    final mine = app.isMe(t);
    final hasVideo = t.videoUrl.isNotEmpty;
    final video = AppCard(
      padding: EdgeInsets.zero,
      onTap: hasVideo
          ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPlayerScreen(stored: t.videoUrl, title: t.name.of(context))))
          : (mine ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen())) : null),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(colors: [t.color.withOpacity(0.85), AppColors.ink], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Stack(alignment: Alignment.center, children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: Icon(hasVideo ? Icons.play_arrow_rounded : (mine ? Icons.video_call_rounded : Icons.videocam_off_rounded), size: 38, color: t.color),
            ),
            PositionedDirectional(
              bottom: 12,
              start: 14,
              end: 14,
              child: Text(
                hasVideo ? context.tr('intro_video') : context.tr(mine ? 'add_intro_video' : 'no_intro_video'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
        ),
      ),
    );

    final about = _section(context.tr('about_tutor'), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(t.about.of(context), maxLines: _more ? null : 4, overflow: _more ? null : TextOverflow.ellipsis, style: const TextStyle(height: 1.7, color: AppColors.text2)),
      TextButton(onPressed: () => setState(() => _more = !_more), child: Text(context.tr(_more ? 'read_less' : 'read_more'))),
      const Divider(),
      // Build 83: no empty "Country" row when the tutor gave none
      if (t.country.of(context).trim().isNotEmpty) _kv(Icons.public_rounded, context.tr('country'), t.country.of(context)),
      _kv(Icons.workspace_premium_outlined, context.tr('experience'), '${t.years} ${context.tr('years_exp')}'),
      _kv(Icons.translate_rounded, context.tr('speaks'), t.languages.map((e) => e.of(context)).join('، ')),
      _kv(Icons.laptop_mac_rounded, context.tr('teaching_mode'),
          [context.tr('online'), if (t.teachesInPerson) context.tr('in_person')].join(' · ')),
    ]));

    // Batch 6 (9.5): the tutor's own words about the first lesson (hidden when he wrote nothing).
    final firstLesson = t.firstLessonText.isEmpty
        ? const SizedBox.shrink()
        : _section(
            context.tr('first_lesson_t'),
            Text(t.firstLessonText, key: const Key('first-lesson-text'), style: const TextStyle(height: 1.7, color: AppColors.text2)),
          );

    final subjects = _section(context.tr('subjects'), Wrap(spacing: 8, runSpacing: 8, children: [
      for (final id in t.subjectIds) Pill(MockData.subject(id).name.of(context), bg: AppColors.infoSoft, fg: AppColors.info, icon: MockData.subject(id).icon),
      for (final tag in t.tags) Pill(tag.of(context)),
    ]));

    final levelsTaught = [for (final l in MockData.levels.skip(1)) if (_prices == null || _prices!.containsKey(l.id)) l];
    final fees = _section(context.tr('fees_by_level'), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (ownFixed) ...[
        // Batch 3-fix2: why my price differs from the list's "base" — each level has its own price; mine is charged.
        Text('${context.tr('price_your_level')}: ${level.name.of(context)}', key: const Key('price-your-level'),
            style: const TextStyle(color: AppColors.text2, fontSize: 13)),
        if (levelPricesDiffer(_prices)) ...[
          const SizedBox(height: 8),
          for (final l in levelsTaught)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(
                    child: Text(l.name.of(context),
                        style: TextStyle(fontSize: 13, fontWeight: l.id == shownLevel ? FontWeight.w800 : FontWeight.w500,
                            color: l.id == shownLevel ? AppColors.primary : AppColors.text2))),
                Text('${money(priceOf(l.id))}${context.tr('per_hour')}',
                    style: TextStyle(fontSize: 13, fontWeight: l.id == shownLevel ? FontWeight.w800 : FontWeight.w500)),
              ]),
            ),
        ],
      ] else ...[
      Text(context.tr('choose_level_price'), style: const TextStyle(color: AppColors.text2, fontSize: 13)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final l in levelsTaught)
          ChoiceChip(
            label: Text(l.name.of(context)),
            selected: _level == l.id,
            showCheckmark: false,
            selectedColor: AppColors.primarySoft,
            side: BorderSide(color: _level == l.id ? AppColors.primary : AppColors.line),
            labelStyle: TextStyle(fontWeight: FontWeight.w600, color: _level == l.id ? AppColors.primary : AppColors.ink),
            onSelected: (_) => setState(() => _level = l.id),
          ),
      ]),
      ],
      const SizedBox(height: 12),
      HourPriceRow(hourly: levelPrice),
      if (t.hasPackages) ...[
        const SizedBox(height: 14),
        Text(context.tr('packages'), style: const TextStyle(fontWeight: FontWeight.w800)),
        Text(context.tr('packages_hint'), style: const TextStyle(color: AppColors.text2, fontSize: 13)),
        const SizedBox(height: 8),
        Row(children: [
          for (final h in [4, 8, 12, 20])
            Expanded(
              child: Container(
                margin: const EdgeInsetsDirectional.only(end: 8),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(14)),
                child: Column(children: [
                  Text('$h ${context.tr('hours')}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Text('-${app.discountFor(t, h)}%', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
              ),
            ),
        ]),
      ],
    ]));

    // Live: the tutor's own working hours (the sample times below showed for a tutor with none: test 26 Nov 2026).
    const dayKeys = ['day_sun', 'day_mon', 'day_tue', 'day_wed', 'day_thu', 'day_fri', 'day_sat'];
    final sched = _schedule;
    final availability = app.live
        ? _section(context.tr('availability'), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (sched == null)
              const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
            else if (sched.periods.isEmpty)
              Text(context.isAr ? 'لم يحدّد المدرس أوقات عمله بعد.' : 'This tutor has not set working hours yet.',
                  key: const Key('profile-no-hours'), style: const TextStyle(color: AppColors.text2))
            else ...[
              for (final day in [6, 0, 1, 2, 3, 4, 5])
                if (sched.periods.any((p) => p.weekday == day))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      SizedBox(width: 80, child: Text(context.tr(dayKeys[day]), style: const TextStyle(fontWeight: FontWeight.w600))),
                      Expanded(
                        child: Wrap(spacing: 6, runSpacing: 4, children: [
                          for (final p in sched.periods.where((p) => p.weekday == day))
                            // Left-to-right inside Arabic text, so 10:00–14:00 isn't drawn as 14:00–10:00 (Round H).
                            Pill('\u2066${WorkPeriod.hm(p.start)}–${WorkPeriod.hm(p.end)}\u2069', bg: AppColors.surface, fg: AppColors.ink),
                        ]),
                      ),
                    ]),
                  ),
              const SizedBox(height: 4),
              Text(context.isAr ? 'بتوقيت المدرس' : "In the tutor's time zone", style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
            ],
          ]))
        : _section(context.tr('availability'), Column(children: [
      for (final d in ['day_sat', 'day_sun', 'day_mon', 'day_tue', 'day_wed'])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 80, child: Text(context.tr(d), style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(
              child: Wrap(spacing: 6, children: [
                for (final s in d == 'day_mon' ? ['10:00', '17:00'] : ['16:00', '18:00', '20:00']) Pill(s, bg: AppColors.surface, fg: AppColors.ink),
              ]),
            ),
          ]),
        ),
      const SizedBox(height: 4),
      Row(children: [
        const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.text3),
        const SizedBox(width: 6),
        Expanded(child: Text(context.tr('tz_note'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5))),
      ]),
    ]));

    final reviews = _section('${context.tr('reviews_title')} (${t.reviewCount})', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(context.tr('reviews_note'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
      const SizedBox(height: 8),
      if (reviewList.isEmpty && !_loadingReviews) Text(context.tr('no_reviews')),
      if (reviewList.isEmpty && _loadingReviews) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
      for (final r in reviewList)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(name: r.author, color: AppColors.text3, size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(r.author.of(context), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const Spacer(),
                  for (int i = 0; i < 5; i++) Icon(Icons.star_rounded, size: 15, color: i < r.stars ? AppColors.accent : AppColors.line),
                ]),
                Text(r.text.of(context), style: const TextStyle(color: AppColors.text2, height: 1.5)),
                Text(
                  r.lessons > 0 ? '${r.date} · ${r.lessons} ${context.isAr ? (r.lessons == 1 ? 'درس' : 'دروس') : (r.lessons == 1 ? 'lesson' : 'lessons')}' : r.date,
                  style: const TextStyle(color: AppColors.text3, fontSize: 12),
                ),
                if (r.reply.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.isAr ? 'ردّ المدرس' : "Tutor's reply", style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                      Text(r.reply, style: const TextStyle(color: AppColors.text2, height: 1.4)),
                    ]),
                  )
                else if (_mine && r.id.isNotEmpty)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: Key('reply-${r.id}'),
                      onPressed: () => _reply(r),
                      icon: const Icon(Icons.reply_rounded, size: 18),
                      label: Text(context.isAr ? 'ردّ' : 'Reply'),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      if (_moreReviews)
        Center(
          child: _loadingReviews
              ? const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)))
              : TextButton(onPressed: _loadReviews, child: Text(context.isAr ? 'المزيد من التقييمات' : 'More reviews')),
        ),
    ]));

    final policies = _section(context.tr('policies'), Column(children: [
      _kv(Icons.event_busy_rounded, context.tr('cancel_policy'), '${t.cancelHours} ${context.tr('hours')} ${context.tr('before_lesson')}'),
      _kv(Icons.workspace_premium_rounded, context.tr('guarantee_t'), context.tr('guarantee_b')),
    ]));

    // Round H4: the tutor's 20-minute trial, offered before the first lesson with him.
    final firstTime = !app.lessons.any((l) => l.tutor.id == t.id && l.status != LessonStatus.cancelled);
    final trialCard = app.live && t.trialPrice != null && firstTime && t.id != app.me.id
        ? Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              key: const Key('trial-card'),
              color: AppColors.accentSoft,
              borderColor: AppColors.accent,
              child: Row(children: [
                const Icon(Icons.emoji_objects_rounded, color: AppColors.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.isAr
                        ? 'درس تجريبي 20 دقيقة بـ ${money(t.trialPrice!)} — لأول درس مع هذا المدرس'
                        : '20-minute trial for ${money(t.trialPrice!)} — for your first lesson with this tutor',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingScreen(tutor: t, hourPrice: levelPrice, trial: true))),
                  child: Text(context.isAr ? 'احجز' : 'Book'),
                ),
              ]),
            ),
          )
        : const SizedBox.shrink();
    final left = [header, const SizedBox(height: 12), trialCard, about, firstLesson, subjects, availability, reviews];
    final right = [video, const SizedBox(height: 12), fees, policies];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        actions: [
          if (mine)
            TextButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen())),
              icon: const Icon(Icons.edit_outlined),
              label: Text(context.tr('edit_profile')),
            ),
          if (!mine)
          IconButton(
            onPressed: () => app.toggleFavorite(t.id),
            icon: Icon(app.favorites.contains(t.id) ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: app.favorites.contains(t.id) ? AppColors.danger : null),
          ),
          // Build 83: "Share" only showed a made-up link; there is no public tutor page yet, so the
          // button copies the tutor's name, subjects and price as text, and says so.
          IconButton(
            key: const Key('copy-tutor'),
            tooltip: context.isAr ? 'نسخ بيانات المدرّس' : "Copy the tutor's details",
            onPressed: () {
              Clipboard.setData(ClipboardData(text: tutorShareText(t, context.isAr)));
              toast(context, context.isAr ? 'نُسخت بيانات المدرّس كنص' : "The tutor's details are copied as text", icon: Icons.copy_rounded);
            },
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
      body: MaxWidth(
        max: 1180,
        child: wide
            ? SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
                ]),
              )
            : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 110), children: [header, const SizedBox(height: 12), trialCard, video, const SizedBox(height: 12), about, firstLesson, subjects, fees, availability, reviews, policies]),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.line))),
          child: MaxWidth(
            max: 1180,
            child: mine
                ? Row(children: [
                    Expanded(
                      child: Text(context.tr('own_profile_note'), style: const TextStyle(color: AppColors.text2, height: 1.4)),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(minimumSize: const Size(0, 50)),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen())),
                      icon: const Icon(Icons.edit_rounded),
                      label: Text(context.tr('edit_profile')),
                    ),
                  ])
                : Row(children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    ...moneySpans(levelPrice, const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.ink)),
                    TextSpan(text: context.tr('per_hour'), style: const TextStyle(fontSize: 12, color: AppColors.text3)),
                  ])),
                  Text(level.name.of(context), style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
                ]),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(50, 50), padding: const EdgeInsets.symmetric(horizontal: 14)),
                onPressed: () {
                  final c = app.conversationFor(t);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: c)));
                },
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.chat_bubble_outline_rounded),
                  if (MediaQuery.of(context).size.width >= 480) ...[const SizedBox(width: 8), Text(context.tr('message_tutor'))],
                ]),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 50)),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingScreen(tutor: t, hourPrice: levelPrice))),
                child: Text(context.tr('book_lesson')),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _section(String title, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );

  Widget _kv(IconData icon, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(width: 10),
          SizedBox(width: 110, child: Text(k, style: const TextStyle(color: AppColors.text3))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  Widget _stat(String v, String label, IconData icon, Color c) => Expanded(
        child: Column(children: [
          Icon(icon, color: c, size: 22),
          const SizedBox(height: 2),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.text3, fontSize: 11.5)),
        ]),
      );
}

/// The big price of the fees section: pounds large, dollars small (owner decision 24 Nov), "/hour", and the
/// 30-minute price. Launch fixes (test 1c: at about 958 px the price stuck out of its card): it wraps onto a
/// second line when the card is narrow, and a very long price shrinks instead of overflowing.
class HourPriceRow extends StatelessWidget {
  final double hourly;
  const HourPriceRow({super.key, required this.hourly});

  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 6,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(moneyMain(hourly), key: const Key('hour-price'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                if (Money.syp) Text(' (${usd(hourly)})', style: const TextStyle(color: AppColors.text3, fontSize: 13)),
                Text(' ${context.tr('per_hour')}', style: const TextStyle(color: AppColors.text3)),
              ]),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Pill('30 ${context.tr('min')}: ${money((hourly / 2 * 100).round() / 100)}', key: const Key('half-hour-price'), bg: AppColors.surface, fg: AppColors.text2),
          ),
        ],
      );
}

/// Batch 5: attendance, lessons per student, reply time (9.1) and the quality badges with their counts (9.2).
class TutorExtrasView extends StatelessWidget {
  final TutorExtras extras;
  final List<ReviewBadge> badges;
  const TutorExtrasView({super.key, required this.extras, this.badges = defaultBadges});

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final x = extras;
    final lps = x.lessonsPerStudent;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (x.hasStats)
        Wrap(key: const Key('tutor-stats'), spacing: 8, runSpacing: 6, children: [
          if (x.attendancePct != null)
            Pill(ar ? 'حضور ${x.attendancePct}٪ من الدروس' : 'Attends ${x.attendancePct}% of lessons', icon: Icons.event_available_rounded, bg: AppColors.infoSoft, fg: AppColors.info),
          if (lps != null)
            Pill(ar ? '${_n(lps)} درس لكل طالب' : '${_n(lps)} lessons per student', icon: Icons.repeat_rounded, bg: AppColors.infoSoft, fg: AppColors.info),
          if (x.responseMinutes != null)
            Pill(responseText(x.responseMinutes!, ar), icon: Icons.chat_bubble_outline_rounded, bg: AppColors.infoSoft, fg: AppColors.info),
        ]),
      if (x.badges.isNotEmpty) ...[
        if (x.hasStats) const SizedBox(height: 10),
        Text(ar ? 'ما يقوله الطلاب' : 'What students say', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
        const SizedBox(height: 6),
        Wrap(key: const Key('tutor-badges'), spacing: 8, runSpacing: 6, children: [
          for (final b in x.badges)
            Pill('${badgeName(b.code, badges).of(context)} · ${b.n}', icon: Icons.workspace_premium_rounded, bg: AppColors.successSoft, fg: AppColors.success),
        ]),
      ],
    ]);
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// Build 83: what "Copy" puts on the clipboard for a tutor: name, subjects and price, as plain text (no link:
/// there is no public tutor page yet).
String tutorShareText(Tutor t, bool ar) {
  final subjects = t.subjectIds.map((id) => ar ? MockData.subject(id).name.ar : MockData.subject(id).name.en).join(ar ? '، ' : ', ');
  final name = ar ? t.name.ar : t.name.en;
  final price = money(t.priceForMe);
  return ar
      ? '$name — مدرّس على تطبيق درس\n$subjects\n$price للساعة'
      : '$name — tutor on the Dars app\n$subjects\n$price per hour';
}
