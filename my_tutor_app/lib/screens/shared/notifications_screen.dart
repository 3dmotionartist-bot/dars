import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../data/models.dart';
import '../student/lessons_screen.dart' show homeJoinOpen;

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text(context.tr('notifications'), style: const TextStyle(fontWeight: FontWeight.w800)),
        // Batch 3-fix (E.12): an icon on narrow phones / large system text, so the title is not cut ("الإشعا…").
        actions: [
          if (app.unreadNotifications > 0)
            MediaQuery.of(context).size.width < 420 || MediaQuery.textScalerOf(context).scale(10) > 11
                ? IconButton(
                    key: const Key('mark-read'),
                    tooltip: context.tr('mark_read'),
                    onPressed: app.markAllNotificationsRead,
                    icon: const Icon(Icons.done_all_rounded))
                : TextButton(key: const Key('mark-read'), onPressed: app.markAllNotificationsRead, child: Text(context.tr('mark_read'))),
        ],
      ),
      body: app.notifications.isEmpty
          // Tester 18 Dec: «لا توجد إشعارات» only when the notifications really loaded
          ? ListEmptyOr(
              failed: app.listFailed('notifications'),
              waiting: app.listWaiting('notifications'),
              retry: app.retryLoad,
              empty: EmptyState(icon: Icons.notifications_off_outlined, title: context.tr('no_notifications'), body: ''),
            )
          : MaxWidth(
              max: 720,
              child: Column(children: [
                if (app.listFailed('notifications')) LoadFailedBanner(retry: app.retryLoad),
                Expanded(
                    child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: app.notifications.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final n = app.notifications[i];
                    return AppCard(
                      onTap: () => app.openNotification(n),
                      color: n.read ? Colors.white : AppColors.primarySoft,
                      borderColor: n.read ? AppColors.line : AppColors.primarySoft,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(color: n.color.withOpacity(0.14), borderRadius: BorderRadius.circular(14)),
                          child: Icon(n.icon, color: n.color),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(n.title.of(context), style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(n.body.of(context), style: const TextStyle(color: AppColors.text2)),
                            // Build 107 (11): a notice about a lesson that can be joined now has its own Join here,
                            // the same rule as Home (it showed only after going back to Home).
                            NoticeJoin(notice: n),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(ago(context, n.time), style: const TextStyle(color: AppColors.text3, fontSize: 12)),
                          const SizedBox(height: 6),
                          const Icon(Icons.chevron_right_rounded, color: AppColors.text3),
                        ]),
                      ]),
                    );
                  },
                )),
              ]),
            ),
    );
  }
}

/// Build 107 (11): the lesson a notice is about, when it can be joined now (from 15 minutes before the start until
/// the end, the Home rule), else null.
Lesson? joinableLessonOf(AppNotification n, Iterable<Lesson> lessons, DateTime now) {
  final id = '${n.data['lesson_id'] ?? ''}';
  if (id.isEmpty) return null;
  for (final l in lessons) {
    if (l.id == id) return homeJoinOpen(l, now) ? l : null;
  }
  return null;
}

/// Build 107 (11): Join on a lesson notice; looks again every 20 seconds, so it appears when the time comes.
class NoticeJoin extends StatefulWidget {
  final AppNotification notice;
  const NoticeJoin({super.key, required this.notice});
  @override
  State<NoticeJoin> createState() => _NoticeJoinState();
}

class _NoticeJoinState extends State<NoticeJoin> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final l = joinableLessonOf(widget.notice, [...app.lessons, ...app.tutorLessons], DateTime.now());
    if (l == null || !app.live) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ElevatedButton.icon(
        key: Key('notice-join-${l.id}'),
        style: ElevatedButton.styleFrom(backgroundColor: AppColors.accent, foregroundColor: AppColors.ink, minimumSize: const Size(0, 40)),
        onPressed: () => app.joinLesson(l),
        icon: const Icon(Icons.videocam_rounded, size: 18),
        label: Text(context.tr('join')),
      ),
    );
  }
}
