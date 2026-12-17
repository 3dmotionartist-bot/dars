import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../l10n.dart';
import '../screens/tutor/lesson_report_screen.dart';
import '../services/after_lesson.dart';
import '../state/app_state.dart';
import 'common.dart';
import 'rate_lesson_sheet.dart';

/// Batch 5 (6.3): after a lesson, the student is asked to rate it (one tap) and the tutor to write the summary.
/// Sits invisibly at the top of the home screens. "Later" waits 24 hours; each lesson is asked at most once per
/// app start.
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

  Future<void> _check() async {
    if (!mounted || _open) return;
    final app = context.read<AppState>();
    final later = await AfterLessonPrompt.loadLater();
    if (!mounted || _open) return;
    final now = widget.now();
    final list = widget.tutorSide ? app.tutorLessons : app.lessons;
    final l = widget.tutorSide ? lessonToSummarize(list, now, later: later) : lessonToRate(list, now, later: later, left: app.leftLessons);
    if (l == null || AfterLessonPrompt.askedThisRun.contains(l.id)) return;
    AfterLessonPrompt.askedThisRun.add(l.id);
    _open = true;
    try {
      if (widget.tutorSide) {
        await _askSummary(app, l, now);
      } else {
        await _askRating(app, l, now);
      }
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
    if (!l.reviewed && done == null) toast(context, ar ? 'سنذكّرك لاحقاً بتقييم الدرس' : 'We will remind you to rate it later');
  }

  Future<void> _askSummary(AppState app, Lesson l, DateTime now) async {
    final ar = context.isAr;
    final who = l.studentName.of(context);
    final write = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        key: const Key('summary-prompt'),
        title: Text(ar ? 'اكتب ملخص الدرس' : 'Write the lesson summary'),
        content: Text(ar
            ? 'درس ${l.subject.ar} مع $who انتهى. ملخص قصير يساعد الطالب (وأهله) على تذكّر ما يتدرّب عليه.'
            : 'Your ${l.subject.en} lesson with $who has ended. A short summary helps the student (and parents) remember what to practise.'),
        actions: [
          TextButton(key: const Key('summary-later'), onPressed: () => Navigator.pop(d, false), child: Text(ar ? 'لاحقاً' : 'Later')),
          FilledButton(key: const Key('summary-write'), onPressed: () => Navigator.pop(d, true), child: Text(ar ? 'اكتبه الآن' : 'Write it now')),
        ],
      ),
    );
    if (write == true && mounted) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LessonReportScreen(lesson: l)));
    } else {
      await AfterLessonPrompt.putOff(l.id, now);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Lessons load after the screen: look again whenever the app changes.
    context.select<AppState, int>((a) => (widget.tutorSide ? a.tutorLessons : a.lessons).length);
    context.select<AppState, int>((a) => a.leftLessons.length); // Session 2 (K.1): left a lesson room
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    return const SizedBox.shrink();
  }
}
