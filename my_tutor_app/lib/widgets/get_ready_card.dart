import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../l10n.dart';
import '../screens/shared/device_check_screen.dart';
import '../services/reminder_plan.dart';
import '../theme.dart';

/// Batch 4 (12.4): from 10 minutes before an online lesson until it ends, a card at the top of the home screen
/// (Android, Windows and the web): who and when, "Check camera and mic" and "Join".
class GetReadyCard extends StatefulWidget {
  final List<Lesson> lessons;
  final bool tutorSide;
  final void Function(Lesson) onJoin;
  final DateTime Function() now;
  const GetReadyCard({super.key, required this.lessons, required this.onJoin, this.tutorSide = false, this.now = DateTime.now});

  @override
  State<GetReadyCard> createState() => _GetReadyCardState();
}

class _GetReadyCardState extends State<GetReadyCard> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final l = getReadyLesson(widget.lessons, now);
    if (l == null) return const SizedBox.shrink();
    final ar = context.isAr;
    final who = widget.tutorSide ? l.studentName.of(context) : l.tutor.name.of(context);
    final left = l.start.difference(now);
    final when = left.isNegative ? (ar ? 'بدأ الدرس' : 'Started') : (ar ? 'يبدأ ${countdown(left, true)}' : 'Starts ${countdown(left, false)}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        key: const Key('get-ready-card'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.alarm_on_rounded, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(ar ? 'استعد لدرسك' : 'Get ready for your lesson',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            Text(when, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          Text('${l.subject.of(context)} · $who', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              key: const Key('get-ready-check'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DeviceCheckScreen())),
              icon: const Icon(Icons.mic_external_on_outlined),
              label: Text(ar ? 'فحص الكاميرا والميكروفون' : 'Check camera and mic'),
            ),
            FilledButton.icon(
              key: const Key('get-ready-join'),
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.primaryDark),
              onPressed: () => widget.onJoin(l),
              icon: const Icon(Icons.videocam_rounded),
              label: Text(ar ? 'دخول الدرس' : 'Join lesson'),
            ),
          ]),
        ]),
      ),
    );
  }
}
