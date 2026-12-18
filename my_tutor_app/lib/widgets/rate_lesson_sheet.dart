import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n.dart';
import '../services/after_lesson.dart';
import '../theme.dart';
import 'common.dart';

/// Batch 5 (6.3): rate a lesson in one tap. A tap on a star sends the rating at once; then the student can add up to
/// 3 badges and a comment, now or later (the sheet opens again from the lesson).
class RateLessonSheet extends StatefulWidget {
  final Lesson lesson;
  final List<ReviewBadge> badges;

  /// Sends the stars (one tap). Returns false when it could not be sent.
  final Future<bool> Function(int stars) onRate;

  /// Sends the badges and the comment with the stars.
  final Future<bool> Function(int stars, List<String> badges, String comment) onDetails;

  /// Already rated: start on the second step with what was given.
  final int? initialStars;
  final List<String> initialBadges;
  final String initialComment;

  const RateLessonSheet({
    super.key,
    required this.lesson,
    required this.onRate,
    required this.onDetails,
    this.badges = defaultBadges,
    this.initialStars,
    this.initialBadges = const [],
    this.initialComment = '',
  });

  @override
  State<RateLessonSheet> createState() => _RateLessonSheetState();
}

class _RateLessonSheetState extends State<RateLessonSheet> {
  int _stars = 0;
  final Set<String> _picked = {};
  late final TextEditingController _comment = TextEditingController(text: widget.initialComment);
  bool _busy = false;
  bool _tooMany = false; // Session 2 (K.2): a 4th badge was tapped (said inside the sheet, not behind it)

  @override
  void initState() {
    super.initState();
    _stars = widget.initialStars ?? 0;
    _picked.addAll(widget.initialBadges);
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _tapStar(int s) async {
    if (_busy) return;
    final first = _stars == 0;
    setState(() {
      _stars = s;
      _busy = true;
    });
    final ok = await widget.onRate(s);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok && first) _stars = 0;
    });
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final ok = await widget.onDetails(_stars, _picked.toList(), _comment.text.trim());
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final l = widget.lesson;
    final rated = _stars > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Avatar(name: l.tutor.name, color: l.tutor.color, size: 56, photo: l.tutor.photoUrl),
          const SizedBox(height: 8),
          Text(
            rated ? (ar ? 'شكراً! تم إرسال تقييمك' : 'Thanks! Your rating is sent') : (ar ? 'كيف كان الدرس؟' : 'How was the lesson?'),
            key: const Key('rate-title'),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          // Session 2 (K.1): the lesson's day and time, so the student knows which lesson this is
          Text('${l.subject.of(context)} · ${l.tutor.name.of(context)}', style: const TextStyle(color: AppColors.text2)),
          Text('${dayOf(context, l.start)} · ${timeOf(context, l.start)}',
              key: const Key('rate-when'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                key: Key('rate-star-$i'),
                onPressed: _busy ? null : () => _tapStar(i),
                icon: Icon(Icons.star_rounded, size: 40, color: i <= _stars ? AppColors.accent : AppColors.line),
              ),
          ]),
          if (!rated)
            Text(ar ? 'اضغط على نجمة، ويصل تقييمك فوراً' : 'Tap a star and your rating is sent at once',
                style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
          if (rated) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(ar ? 'ما الذي أعجبك؟ (حتى 3، اختياري)' : 'What stood out? (up to 3, optional)',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text2)),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final b in widget.badges)
                FilterChip(
                  key: Key('badge-${b.code}'),
                  label: Text(b.name.of(context)),
                  selected: _picked.contains(b.code),
                  onSelected: (v) => setState(() {
                    _tooMany = false;
                    if (!v) {
                      _picked.remove(b.code);
                    } else if (_picked.length < maxBadges) {
                      _picked.add(b.code);
                    } else {
                      _tooMany = true;
                    }
                  }),
                ),
            ]),
            if (_tooMany)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(ar ? 'اختر 3 صفات على الأكثر. ألغِ واحدة لتختار غيرها.' : 'Pick at most 3 badges. Untick one to choose another.',
                    key: const Key('badge-limit'), style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('rate-comment'),
              controller: _comment,
              maxLines: 3,
              maxLength: 1000,
              decoration: InputDecoration(hintText: context.tr('review_hint')),
            ),
            Row(children: [
              TextButton(
                key: const Key('rate-later'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                child: Text(ar ? 'لاحقاً' : 'Later'),
              ),
              const Spacer(),
              ElevatedButton(key: const Key('rate-send'), onPressed: _busy ? null : _send, child: Text(context.tr('send'))),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Build 83: tells whether a call or lesson room is open on this device now (set by the app state).
bool Function() rateSheetInCall = () => false;

/// Opens the sheet for [lesson]. [rated] tells whether the stars reached the server.
/// Build 83: never during a call (it waits until the call on this device has ended) and never before the
/// lesson's end time (then it does not open; null comes back).
Future<bool?> showRateLessonSheet(
  BuildContext context, {
  required Lesson lesson,
  required List<ReviewBadge> badges,
  required Future<bool> Function(int stars) onRate,
  required Future<bool> Function(int stars, List<String> badges, String comment) onDetails,
  int? initialStars,
  List<String> initialBadges = const [],
  String initialComment = '',
  DateTime Function() now = DateTime.now,
}) async {
  while (rateSheetInCall()) {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!context.mounted) return null;
  }
  if (!context.mounted) return null;
  if (!mayAskRating(lesson, now(), inCall: false)) {
    final ar = context.isAr;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(ar ? 'يمكنك تقييم الدرس بعد انتهاء وقته.' : 'You can rate the lesson once its time is over.'),
    ));
    return null;
  }
  return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => RateLessonSheet(
        lesson: lesson,
        badges: badges,
        onRate: onRate,
        onDetails: onDetails,
        initialStars: initialStars,
        initialBadges: initialBadges,
        initialComment: initialComment,
      ),
    );
}
