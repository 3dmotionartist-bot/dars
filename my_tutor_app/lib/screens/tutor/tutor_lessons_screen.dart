import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/lesson_status.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../shared/classroom_screen.dart';
import '../student/lessons_screen.dart';
import 'lesson_report_screen.dart';

/// Tutor lessons: add lesson link, start classroom, mark delivered, report student no-show.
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
                    ? EmptyState(icon: Icons.event_available_rounded, title: context.tr('no_lessons'), body: '')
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
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
                                  onPressed: () => app.live ? app.joinLesson(l) : Navigator.push(context, MaterialPageRoute(builder: (_) => ClassroomScreen(lesson: l))),
                                  icon: const Icon(Icons.videocam_rounded, size: 18),
                                  label: Text(context.tr('join_lesson')),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                                  onPressed: () => _addLink(context, app, l),
                                  icon: Icon(l.link == null ? Icons.add_link_rounded : Icons.link_rounded, size: 18),
                                  label: Text(l.link == null ? context.tr('add_link') : l.link!.replaceFirst('https://', '')),
                                ),
                                ..._afterButtons(context, app, l),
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

  /// Mark delivered / Student no-show: on a lesson that is on now, and on one that has ended but is not marked yet.
  List<Widget> _afterButtons(BuildContext context, AppState app, Lesson l) => [
        OutlinedButton.icon(
          key: Key('mark-delivered-${l.id}'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: AppColors.success, side: const BorderSide(color: AppColors.line)),
          onPressed: () => app.markDelivered(l),
          icon: const Icon(Icons.task_alt_rounded, size: 18),
          label: Text(context.tr('mark_delivered')),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.line)),
          onPressed: () {
            app.reportStudentNoShow(l);
            if (!app.live) toast(context, context.tr('report_sent'));
          },
          icon: const Icon(Icons.person_off_outlined, size: 18),
          label: Text(context.tr('student_no_show')),
        ),
      ];

  void _addLink(BuildContext context, AppState app, Lesson l) {
    final ctrl = TextEditingController(text: l.link ?? 'https://meet.dars.app/${l.id}');
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.tr('add_link'), style: const TextStyle(fontWeight: FontWeight.w800)),
        content: TextField(controller: ctrl, keyboardType: TextInputType.url, textDirection: TextDirection.ltr),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel'))),
          TextButton(
            onPressed: () {
              final v = ctrl.text.trim();
              if (Uri.tryParse(v)?.hasScheme ?? false) {
                app.setLessonLink(l, v);
                Navigator.pop(d);
                toast(context, context.tr('link_saved'));
              }
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
  }
}
