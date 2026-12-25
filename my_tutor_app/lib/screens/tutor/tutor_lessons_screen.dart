import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/lesson_status.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/busy_button.dart';
import '../../widgets/common.dart';
import '../shared/classroom_screen.dart';
import '../student/lessons_screen.dart';
import 'lesson_report_screen.dart';

/// Tutor lessons: add lesson link, start classroom, mark delivered, report student no-show, cancel.
class TutorLessonsScreen extends StatelessWidget {
  const TutorLessonsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    // Session 1 (2): requests waiting for an answer come first.
    // Session 2 leftovers (9): a lesson whose time is over moves to Past (no Join there), and keeps
    // "Mark delivered" and "Student no-show" until the tutor uses one.
    final now = DateTime.now();
    final up = app.tutorLessons.where((l) => lessonAhead(l, now)).toList()
      ..sort((a, b) => a.awaitingTutor != b.awaitingTutor ? (a.awaitingTutor ? -1 : 1) : a.start.compareTo(b.start));
    final past = app.tutorLessons.where((l) => !lessonAhead(l, now)).toList()..sort((a, b) => b.start.compareTo(a.start));

    return DefaultTabController(
      length: 2,
      child: SafeArea(
        child: MaxWidth(
          max: 900,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (MediaQuery.of(context).size.width < 900)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                child: Text(context.tr('lessons_title'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              ),
            // Tester 18 Dec: the lessons could not be updated; the ones shown are the last copy
            if (app.listFailed('lessons') && app.tutorLessons.isNotEmpty) LoadFailedBanner(retry: app.retryLoad),
            TabBar(
              labelColor: AppColors.primary,
              unselectedLabelColor: AppColors.text2,
              indicatorColor: AppColors.primary,
              labelStyle: const TextStyle(fontWeight: FontWeight.w800),
              tabs: [Tab(text: '${context.tr('tab_upcoming')} (${up.length})'), Tab(text: context.tr('tab_past'))],
            ),
            Expanded(
              child: TabBarView(children: [
                up.isEmpty
                    ? ListEmptyOr(
                        failed: app.listFailed('lessons'),
                        waiting: app.listWaiting('lessons'),
                        retry: app.retryLoad,
                        empty: EmptyState(icon: Icons.event_available_rounded, title: context.tr('no_lessons'), body: ''),
                      )
                    : ListView(padding: const EdgeInsets.all(16), children: [
                        for (final l in up)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(children: [
                              LessonCard(lesson: l, tutorView: true),
                              // Session 1 (2): a request waits for Accept / Decline on its card; nothing to join yet.
                              if (!l.awaitingTutor) ...[
                              const SizedBox(height: 6),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                if (lessonButtons(l, now).join)
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
                                    onPressed: () => app.live ? app.joinLesson(l) : Navigator.push(context, MaterialPageRoute(builder: (_) => ClassroomScreen(lesson: l))),
                                    icon: const Icon(Icons.videocam_rounded, size: 18),
                                    label: Text(context.tr('join_lesson')),
                                  ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                                  onPressed: () => _addLink(context, app, l),
                                  icon: Icon((l.link ?? '').isEmpty ? Icons.add_link_rounded : Icons.link_rounded, size: 18),
                                  label: Text((l.link ?? '').isEmpty ? context.tr('add_link') : l.link!.replaceFirst('https://', '')),
                                ),
                                // Build 83: only once the lesson has started (they showed days before).
                                ..._afterButtons(context, app, l),
                                // Build 83: the tutor can cancel a confirmed lesson before it starts (full refund).
                                if (lessonButtons(l, now).cancel)
                                  BusyButton.outlined(
                                    key: Key('tutor-cancel-${l.id}'),
                                    busy: app.isBusy('tcancel:${l.id}'),
                                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.line)),
                                    icon: Icons.event_busy_rounded,
                                    onPressed: () => _tutorCancel(context, app, l),
                                    child: Text(context.isAr ? 'إلغاء الدرس' : 'Cancel lesson'),
                                  ),
                              ]),
                              ],
                            ]),
                          ),
                      ]),
                ListView(padding: const EdgeInsets.all(16), children: [
                  for (final l in past)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        LessonCard(lesson: l, tutorView: true),
                        if (lessonEnded(l, now)) ...[
                          const SizedBox(height: 6),
                          Wrap(spacing: 8, runSpacing: 8, children: _afterButtons(context, app, l)),
                        ],
                        // Round H5: a short summary for the student (and the parent).
                        if (app.live && l.status == LessonStatus.delivered && l.state.isEmpty)
                          TextButton.icon(
                            key: Key('summary-btn-${l.id}'),
                            onPressed: () => _summary(context, app, l),
                            icon: const Icon(Icons.edit_note_rounded, size: 18),
                            label: Text(l.summary.isEmpty
                                ? (context.isAr ? 'اكتب ملخص الدرس' : 'Write a lesson summary')
                                : (context.isAr ? 'تعديل الملخص' : 'Edit the summary')),
                          ),
                      ]),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _summary(BuildContext context, AppState app, Lesson l) async {
    // Batch 10: a full screen with the participation numbers and, when on, the AI draft.
    await Navigator.push(context, MaterialPageRoute(builder: (_) => LessonReportScreen(lesson: l)));
  }

  /// Mark delivered / Student no-show: on a lesson that has started (no-show 15 minutes after the start, like the
  /// server), and on one that has ended but is not marked yet. Build 83: they showed days before the lesson.
  List<Widget> _afterButtons(BuildContext context, AppState app, Lesson l) {
    final b = lessonButtons(l, DateTime.now());
    return [
      if (b.delivered)
        BusyButton.outlined(
          key: Key('mark-delivered-${l.id}'),
          busy: app.isBusy('delivered:${l.id}'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: AppColors.success, side: const BorderSide(color: AppColors.line)),
          onPressed: () => _delivered(context, app, l),
          icon: Icons.task_alt_rounded,
          child: Text(context.tr('mark_delivered')),
        ),
      // Build 107 (17): started but most of the time not passed yet: say from when
      if (!b.delivered && l.status == LessonStatus.upcoming && !l.awaitingTutor && !DateTime.now().isBefore(l.start))
        Padding(
          key: Key('deliver-from-${l.id}'),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(deliverFromText(context, l.start, l.minutes), style: const TextStyle(color: AppColors.text2, fontSize: 12.5)),
        ),
      if (b.noShow)
        BusyButton.outlined(
          key: Key('no-show-${l.id}'),
          busy: app.isBusy('noshow:${l.id}'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.line)),
          onPressed: () => _noShow(context, app, l),
          icon: Icons.person_off_outlined,
          child: Text(context.tr('student_no_show')),
        ),
    ];
  }

  /// Build 107 (17): the server's reason in a box when it refuses (too early, or the student never joined).
  Future<void> _delivered(BuildContext context, AppState app, Lesson l) async {
    final refused = await app.markDelivered(l);
    if (refused == null || !context.mounted) return;
    final ar = context.isAr;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        key: const Key('delivered-refused'),
        title: Text(ar ? 'لم يُسجَّل الدرس كمكتمل' : 'Not marked delivered', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(refused),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('close')))],
      ),
    );
  }

  /// Build 83: asks first (the student loses this lesson's money), then shows the server's refusal in a box
  /// (e.g. the student was in the lesson room), not only in a passing message.
  Future<void> _noShow(BuildContext context, AppState app, Lesson l) async {
    final ar = context.isAr;
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        key: const Key('no-show-confirm'),
        title: Text(ar ? 'الطالب لم يحضر؟' : 'Student did not come?', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(noShowConfirmText(ar)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ar ? 'تراجع' : 'Back')),
          TextButton(
            key: const Key('no-show-yes'),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(d, true),
            child: Text(ar ? 'نعم، لم يحضر' : 'Yes, report it'),
          ),
        ],
      ),
    );
    if (go != true) return;
    final refused = await app.reportStudentNoShow(l);
    if (!context.mounted) return;
    if (refused == null) {
      if (!app.live) toast(context, context.tr('report_sent'));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        key: const Key('no-show-refused'),
        title: Text(ar ? 'لم يُسجَّل الغياب' : 'No-show not recorded', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(noShowRefusedText(refused, ar)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('close')))],
      ),
    );
  }

  /// Build 83: the tutor cancels a confirmed lesson, with a reason the student sees.
  Future<void> _tutorCancel(BuildContext context, AppState app, Lesson l) async {
    final ar = context.isAr;
    final reason = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          key: const Key('tutor-cancel-dialog'),
          title: Text(ar ? 'إلغاء هذا الدرس؟' : 'Cancel this lesson?', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tutorCancelText(ar)),
            const SizedBox(height: 10),
            TextField(
              key: const Key('tutor-cancel-reason'),
              controller: reason,
              maxLength: 300,
              maxLines: 2,
              onChanged: (_) => setD(() {}),
              decoration: InputDecoration(hintText: ar ? 'السبب (يراه الطالب)' : 'Reason (the student sees it)'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ar ? 'تراجع' : 'Back')),
            TextButton(
              key: const Key('tutor-cancel-yes'),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: reason.text.trim().isEmpty ? null : () => Navigator.pop(d, true),
              child: Text(ar ? 'إلغاء الدرس' : 'Cancel lesson'),
            ),
          ],
        ),
      ),
    );
    if (go == true) await app.tutorCancelLesson(l, reason.text);
  }

  void _addLink(BuildContext context, AppState app, Lesson l) {
    // Build 83: no made-up Dars meeting address (that site does not exist); the tutor pastes their own meeting link.
    final ctrl = TextEditingController(text: l.link ?? '');
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.tr('add_link'), style: const TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            hintText: 'https://…',
            helperText: context.isAr ? 'الصق رابط الاجتماع (مثل Zoom أو Google Meet). يظهر للطالب على بطاقة الدرس.' : 'Paste your meeting link (e.g. Zoom or Google Meet). The student sees it on the lesson card.',
            helperMaxLines: 3,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel'))),
          TextButton(
            onPressed: () async {
              final v = ctrl.text.trim();
              final u = Uri.tryParse(v);
              if (u == null || !(u.scheme == 'https' || u.scheme == 'http') || u.host.isEmpty) return;
              Navigator.pop(d);
              if (await app.setLessonLink(l, v) && context.mounted) toast(context, context.tr('link_saved'));
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
  }
}

/// Build 83: the question before "Student no-show". 18 Dec (review 2): only a real stay in the lesson time counts.
String noShowConfirmText(bool ar) => ar
    ? 'هل أنت متأكد؟ سيخسر الطالب مبلغ هذا الدرس. إذا بقي الطالب في غرفة الدرس دقيقتين على الأقل خلال وقت الدرس فسيُرفض البلاغ.'
    : "Are you sure? The student will lose this lesson's money. If the student stayed in the lesson room for at least 2 minutes during the lesson time, it will be refused.";

/// Build 83: the server's refusal of a no-show report, in the user's language when it is the known one.
String noShowRefusedText(String serverText, bool ar) {
  if (serverText.contains('The student joined this lesson')) {
    return ar
        ? 'دخل الطالب هذا الدرس وبقي فيه دقيقتين على الأقل، لذلك لا يمكن تسجيله غائباً. إذا كانت هناك مشكلة أخرى فتواصل مع فريق درس.'
        : 'The student was in this lesson for at least 2 minutes, so it cannot be recorded as a no-show. If something else went wrong, contact the Dars team.';
  }
  return serverText;
}

/// Build 83: what cancelling as the tutor does.
String tutorCancelText(bool ar) => ar
    ? 'يستردّ الطالب المبلغ كاملاً ويصله سببك. يُحتسب هذا الإلغاء في سجلّك كمدرّس.'
    : 'The student gets a full refund and sees your reason. This cancellation counts in your record as a tutor.';
