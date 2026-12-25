import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../l10n.dart';
import '../screens/tutor/lesson_report_screen.dart';
import '../services/after_lesson.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';
import 'rate_lesson_sheet.dart';

/// Batch 5 (6.3): after a lesson, the student is asked to rate it (one tap) and the tutor to write the summary.
/// Sits invisibly at the top of the home screens. "Later" on the rating asks again 24 hours after the lesson's end
/// (with the push), the summary card's "Later" waits 24 hours; each lesson is asked at most once per
/// app start.
/// Build 83: the tutor got one summary box per ended lesson, 5–6 in a row, with no date, covering the booking
/// requests' Accept button. The tutor side is now one card in the dashboard (never a box over the screen) that
/// lists the lessons waiting for a summary, each with its date.
/// 3.1: whether the home screen is what the person sees (no sheet, dialog or other screen over it).
bool homeIsOnTop(ModalRoute<dynamic>? route) => route == null || route.isCurrent;

class AfterLessonPrompt extends StatefulWidget {
  final bool tutorSide;
  final DateTime Function() now;
  const AfterLessonPrompt({super.key, this.tutorSide = false, this.now = DateTime.now});

  /// Lessons already asked about since the app started.
  static final Set<String> askedThisRun = {};

  static const _prefix = 'dars.after_lesson.later.';

  static Future<Map<String, DateTime>> loadLater() async {
    try {
      final p = await SharedPreferences.getInstance();
      return {
        for (final k in p.getKeys().where((k) => k.startsWith(_prefix)))
          k.substring(_prefix.length): DateTime.fromMillisecondsSinceEpoch(p.getInt(k) ?? 0),
      };
    } catch (_) {
      return const {};
    }
  }

  static Future<void> putOff(String lessonId, DateTime at) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('$_prefix$lessonId', at.millisecondsSinceEpoch);
    } catch (_) {}
  }

  @override
  State<AfterLessonPrompt> createState() => _AfterLessonPromptState();
}

class _AfterLessonPromptState extends State<AfterLessonPrompt> {
  bool _open = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Session 2 (K.1): a lesson ends while the app stays open; look again every minute.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _check());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  /// Tutor side: the lessons waiting for a summary (newest first), shown in the card.
  List<Lesson> _toSummarize = const [];

  Future<void> _check() async {
    if (!mounted || _open) return;
    final app = context.read<AppState>();
    final later = await AfterLessonPrompt.loadLater();
    if (!mounted || _open) return;
    final now = widget.now();
    if (widget.tutorSide) {
      final list = lessonsToSummarize(app.tutorLessons, now, later: later);
      if (list.map((l) => l.id).join(',') != _toSummarize.map((l) => l.id).join(',')) setState(() => _toSummarize = list);
      return;
    }
    final l = lessonToRate(app.lessons, now, later: later, left: app.leftLessons);
    if (l == null || AfterLessonPrompt.askedThisRun.contains(l.id)) return;
    // Test round 1 (3.1, 23 Dec): the rating box opened over the search filter sheet. It now waits until nothing
    // is open over the home screen (a sheet, a dialog or another screen) and asks at the next check (every minute).
    if (!homeIsOnTop(ModalRoute.of(context))) return;
    AfterLessonPrompt.askedThisRun.add(l.id);
    _open = true;
    try {
      await _askRating(app, l, now);
    } finally {
      _open = false;
    }
  }

  Future<void> _askRating(AppState app, Lesson l, DateTime now) async {
    final ar = context.isAr;
    final done = await showRateLessonSheet(
      context,
      lesson: l,
      badges: app.reviewBadges,
      onRate: (s) => app.rateLesson(l, s),
      onDetails: (s, b, c) async {
        final ok = await app.rateLesson(l, s, badges: b, comment: c);
        if (ok && mounted) toast(context, context.tr('thanks_review'));
        return ok;
      },
    );
    if (!l.reviewed && done != true) await AfterLessonPrompt.putOff(l.id, now);
    if (!mounted) return;
    if (!l.reviewed && done == null) toast(context, rateLaterText(l.start.add(Duration(minutes: l.minutes)), now, ar: ar));
  }

  Future<void> _write(Lesson l) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => LessonReportScreen(lesson: l)));
    if (mounted) _check();
  }

  /// "Later" on the card: every listed lesson waits 24 hours.
  Future<void> _later() async {
    final now = widget.now();
    for (final l in _toSummarize) {
      await AfterLessonPrompt.putOff(l.id, now);
    }
    if (mounted) setState(() => _toSummarize = const []);
  }

  Widget _summaryCard(BuildContext context) {
    final ar = context.isAr;
    final shown = _toSummarize.take(3).toList();
    final more = _toSummarize.length - shown.length;
    return Padding(
      key: const Key('summary-prompt'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: AppCard(
        color: AppColors.accentSoft,
        borderColor: AppColors.accentSoft,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.edit_note_rounded, color: AppColors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                ar ? 'ملخصات دروس بانتظارك (${_toSummarize.length})' : 'Lesson summaries to write (${_toSummarize.length})',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(key: const Key('summary-later'), onPressed: _later, child: Text(ar ? 'لاحقاً' : 'Later')),
          ]),
          Text(
            ar ? 'ملخص قصير يساعد الطالب (وأهله) على تذكّر ما يتدرّب عليه.' : 'A short summary helps the student (and parents) remember what to practise.',
            style: const TextStyle(color: AppColors.text2, fontSize: 12.5),
          ),
          for (final l in shown)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Expanded(
                  child: Text(
                    '${dayOf(context, l.start)} ${timeOf(context, l.start)} · ${l.subject.of(context)} · ${l.studentName.of(context)}',
                    key: Key('summary-row-${l.id}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
                TextButton(key: Key('summary-write-${l.id}'), onPressed: () => _write(l), child: Text(ar ? 'اكتبه' : 'Write')),
              ]),
            ),
          if (more > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: Text(ar ? 'و$more غيرها في «دروسي» ← السابقة' : 'and $more more in Lessons → Past', style: const TextStyle(color: AppColors.text3, fontSize: 12)),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Lessons load after the screen: look again whenever the app changes.
    context.select<AppState, int>((a) => (widget.tutorSide ? a.tutorLessons : a.lessons).length);
    context.select<AppState, int>((a) => a.leftLessons.length); // Session 2 (K.1): left a lesson room
    if (widget.tutorSide) context.select<AppState, int>((a) => a.tutorLessons.where((l) => l.summary.isNotEmpty).length);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    if (widget.tutorSide && _toSummarize.isNotEmpty) return _summaryCard(context);
    return const SizedBox.shrink();
  }
}

/// Build 83: every lesson the tutor should still write a summary for (the rule of [lessonToSummarize]),
/// newest first, so they show together in one card instead of one box after another.
/// Build 107 (F.2): a group lesson shows once (its seats share one summary), not once per student.
List<Lesson> lessonsToSummarize(List<Lesson> lessons, DateTime now, {Map<String, DateTime> later = const {}}) {
  final groups = <String>{};
  return [
    for (final l in lessons)
      if (lessonToSummarize([l], now, later: later) != null && (l.groupId.isEmpty || groups.add(l.groupId))) l
  ]..sort((a, b) => b.start.add(Duration(minutes: b.minutes)).compareTo(a.start.add(Duration(minutes: a.minutes))));
}
