import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/busy_button.dart';
import '../../widgets/common.dart';
import '../../widgets/rate_lesson_sheet.dart';
import '../../services/cancel_rule.dart';
import '../../services/lesson_status.dart';
import '../shared/chat_logic.dart' show directionOf;
import '../shared/chat_screen.dart';
import '../shared/classroom_screen.dart';
import 'booking_screen.dart';
import 'reschedule_sheet.dart';
import '../../data/backend.dart';
import '../../workspace/workspace_backend.dart';
import '../../workspace/workspace_logic.dart' show Homework;
import '../../workspace/workspace_screen.dart';
import '../../group/group_screens.dart' show GroupLessonScreen;

/// My lessons: Upcoming · Pending payment · Past · Packages — with Join / Reschedule / Cancel / Review / Report.
class LessonsScreen extends StatelessWidget {
  const LessonsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    // Session 2 leftovers (9): a confirmed lesson whose time is over leaves Upcoming and shows as ended in Past,
    // even before the server marks it delivered (that happens 24 hours after it ends).
    final now = DateTime.now();
    final up = app.lessons.where((l) => lessonAhead(l, now)).toList()..sort((a, b) => a.start.compareTo(b.start));
    final pending = app.lessons.where((l) => l.status == LessonStatus.pending).toList();
    final past = app.lessons
        .where((l) => l.status == LessonStatus.delivered || l.status == LessonStatus.cancelled || lessonEnded(l, now))
        .toList()
      ..sort((a, b) => b.start.compareTo(a.start));

    return DefaultTabController(
      length: 4,
      child: SafeArea(
        child: MaxWidth(
          max: 900,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
              child: Row(children: [
                if (MediaQuery.of(context).size.width < 900)
                  Text(context.tr('lessons_title'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const Spacer(),
                // Batch 9 (13.7): homework, review cards, and each lesson's notes and board
                TextButton.icon(
                  key: const Key('lessons-workspace'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => WorkspaceScreen(studentId: Backend.I.uid ?? '', studentName: '', mode: WorkspaceMode.student)),
                  ),
                  icon: const Icon(Icons.auto_stories_rounded),
                  label: Text(context.isAr ? 'مساحتي' : 'My workspace'),
                ),
              ]),
            ),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppColors.primary,
              unselectedLabelColor: AppColors.text2,
              indicatorColor: AppColors.primary,
              labelStyle: const TextStyle(fontWeight: FontWeight.w800),
              tabs: [
                Tab(text: '${context.tr('tab_upcoming')} (${up.length})'),
                Tab(text: '${context.tr('tab_pending')} (${pending.length})'),
                Tab(text: context.tr('tab_past')),
                Tab(text: context.tr('tab_packages')),
              ],
            ),
            Expanded(
              child: TabBarView(children: [
                _list(context, up),
                _list(context, pending, note: holdText(context.tr('pending_note'), app.unpaidHoldHours, context.isAr)),
                _list(context, past),
                _packages(context, app),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<Lesson> items, {String? note}) {
    final app = context.read<AppState>();
    if (items.isEmpty) {
      // Tester 18 Dec: «لا توجد دروس هنا» only when the lessons really loaded
      return ListEmptyOr(
        failed: app.listFailed('lessons'),
        waiting: app.listWaiting('lessons'),
        retry: app.retryLoad,
        empty: EmptyState(icon: Icons.event_note_rounded, title: context.tr('no_lessons'), body: context.tr('no_lessons_b')),
      );
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (app.listFailed('lessons')) Padding(padding: const EdgeInsets.only(bottom: 12), child: LoadFailedBanner(retry: app.retryLoad)),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            const Icon(Icons.schedule_rounded, size: 18, color: AppColors.accent),
            const SizedBox(width: 6),
            Expanded(child: Text(note, style: const TextStyle(color: AppColors.text2, fontSize: 13))),
          ]),
        ),
      for (final l in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: LessonCard(lesson: l)),
    ]);
  }

  Widget _packages(BuildContext context, AppState app) {
    if (app.packages.isEmpty) {
      return EmptyState(icon: Icons.card_giftcard_rounded, title: context.tr('packages'), body: context.tr('packages_hint'));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final p in app.packages)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Avatar(name: p.tutor.name, color: p.tutor.color, size: 46, photo: p.tutor.photoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    VerifiedName(p.tutor.name.of(context), size: 15, verified: !p.tutor.stub),
                    Text('#${p.id} · ${p.totalHours} ${context.tr('hours')} · -${p.discount}%', style: const TextStyle(color: AppColors.text3, fontSize: 13)),
                  ]),
                ),
                Pill(p.active && p.remaining > 0 ? context.tr('pkg_active') : context.tr('pkg_expired'),
                    bg: p.active && p.remaining > 0 ? AppColors.successSoft : AppColors.surface, fg: p.active && p.remaining > 0 ? AppColors.success : AppColors.text3),
              ]),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(value: p.usedHours / p.totalHours, minHeight: 9, backgroundColor: AppColors.primarySoft, color: AppColors.primary),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Text('${p.remaining.toStringAsFixed(p.remaining % 1 == 0 ? 0 : 1)} ${context.tr('pkg_remaining')}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(money(p.price), style: const TextStyle(color: AppColors.text2)),
              ]),
              if (p.active && p.remaining > 0) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () async {
                      if (!app.live) {
                        app.usePackageHour(p, 1);
                        toast(context, '${context.tr('success_t')} · ${p.tutor.name.of(context)}');
                        return;
                      }
                      // Round F: only the tutor's free times, like a normal booking
                      final start = await pickPackageTime(context, app, p.tutor);
                      if (start == null) return;
                      app.usePackageHour(p, 1, start: start);
                    },
                    icon: const Icon(Icons.event_available_rounded),
                    label: Text(context.tr('pkg_book_from')),
                  ),
                ),
              ],
            ]),
          ),
        ),
    ]);
  }
}

/// 24 Dec (B.5): how early a group lesson seat shows Join.
const groupJoinLeadMinutes = 15;

/// Build 83: minutes after the start before "Student no-show" may be reported (the server's rule).
const noShowAfterMinutes = 15;

/// Build 83: which buttons a lesson shows at [now]. "Mark delivered" and "No-show" showed days before the
/// lesson, and old lessons still offered Join / Reschedule / Cancel.
/// - join: a confirmed lesson that has not ended (it is on now or ahead);
/// - reschedule / cancel: a confirmed lesson that has not started yet (a request can be cancelled until then);
/// - pay: a booking waiting for payment whose time has not come;
/// - delivered: a confirmed lesson that has started; noShow: 15 minutes after the start.
({bool join, bool reschedule, bool cancel, bool pay, bool delivered, bool noShow}) lessonButtons(Lesson l, DateTime now) {
  final started = !now.isBefore(l.start);
  final confirmed = l.status == LessonStatus.upcoming && !l.awaitingTutor;
  return (
    // 24 Dec (B.5): a group seat opens the room 15 minutes before the start, like the group screen
    join: confirmed && !lessonEnded(l, now) && (l.groupId.isEmpty || !now.isBefore(l.start.subtract(const Duration(minutes: groupJoinLeadMinutes)))),
    reschedule: confirmed && !started,
    cancel: l.status == LessonStatus.upcoming && !started,
    pay: l.status == LessonStatus.pending && !started,
    delivered: confirmed && !now.isBefore(deliverOpensAt(l.start, l.minutes)), // build 107 (17): as the server
    noShow: confirmed && !now.isBefore(l.start.add(const Duration(minutes: noShowAfterMinutes))),
  );
}

/// Build 107 (17): a lesson can be marked delivered once most of its time has passed (the server's
/// deliver_after_pct, 75%), and an online one only after the student came into the room (the server checks that).
const deliverAfterShare = 0.75;
DateTime deliverOpensAt(DateTime start, int minutes) => start.add(Duration(seconds: (minutes * 60 * deliverAfterShare).round()));

/// Build 107 (17): the line under a started lesson that cannot be marked delivered yet.
String deliverFromText(BuildContext context, DateTime start, int minutes) => context.isAr
    ? 'يمكنك تأكيد إتمام الدرس من ${timeOf(context, deliverOpensAt(start, minutes))}، إن دخل الطالب الدرس.'
    : 'You can mark it delivered from ${timeOf(context, deliverOpensAt(start, minutes))}, if the student joined.';

/// 24 Dec (owner session, build 103): the Join button on the home "next lesson" card shows from 15 minutes before
/// the start until the lesson ends, for every lesson (1:1 and group), and opens the lesson itself.
const homeJoinLeadMinutes = 15;
bool homeJoinOpen(Lesson l, DateTime now) =>
    lessonButtons(l, now).join && !now.isBefore(l.start.subtract(const Duration(minutes: homeJoinLeadMinutes)));

/// Build 83: the tutor's reason on a declined or cancelled lesson ('' = none to show).
String cancelReasonOf(Lesson l) => l.status == LessonStatus.cancelled ? l.cancelReason.trim() : '';

/// Build 83: the lesson link the tutor added, when it can be opened (http or https), else null.
Uri? lessonLinkUri(Lesson l) {
  final v = (l.link ?? '').trim();
  if (v.isEmpty) return null;
  final u = Uri.tryParse(v);
  return u != null && (u.scheme == 'https' || u.scheme == 'http') && u.host.isNotEmpty ? u : null;
}

/// Session 1 (2): the label of a booking the tutor has not answered yet.
String awaitingLabel(bool ar, {required bool tutorView}) => tutorView
    ? (ar ? 'طلب حجز: بانتظار ردّك' : 'Booking request: waiting for you')
    : (ar ? 'بانتظار موافقة المعلّم' : 'Waiting for the tutor to accept');

class LessonCard extends StatelessWidget {
  final Lesson lesson;
  final bool tutorView;
  const LessonCard({super.key, required this.lesson, this.tutorView = false});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final l = lesson;
    final (String statusText, Color fg, Color bg) = switch (l.status) {
      LessonStatus.upcoming => (context.tr('status_confirmed'), AppColors.info, AppColors.infoSoft),
      LessonStatus.pending => (context.tr('status_pending'), const Color(0xFFB7791F), AppColors.accentSoft),
      LessonStatus.delivered => (context.tr('status_delivered'), AppColors.success, AppColors.successSoft),
      LessonStatus.cancelled => (context.tr('status_cancelled'), AppColors.danger, AppColors.dangerSoft),
    };
    // Round F: no-show and disputed lessons have their own labels
    final (String st, Color sfg, Color sbg) = switch (l.state) {
      'no_show' => (context.isAr ? 'غياب' : 'No-show', AppColors.danger, AppColors.dangerSoft),
      'disputed' => (context.isAr ? 'قيد المراجعة' : 'Under review', const Color(0xFFB7791F), AppColors.accentSoft),
      // Session 1 (2): a request the tutor has not answered yet
      _ when l.awaitingTutor => (awaitingLabel(context.isAr, tutorView: tutorView), const Color(0xFFB7791F), AppColors.accentSoft),
      // Session 2 leftovers (9): its time is over, so no "Confirmed" and no Join
      _ when lessonEnded(l, DateTime.now()) => (endedLabel(context.isAr), AppColors.text2, AppColors.surface),
      _ => (statusText, fg, bg),
    };
    final ended = lessonEnded(l, DateTime.now());
    final soon = l.status == LessonStatus.upcoming && !ended && l.start.difference(DateTime.now()).inMinutes < 60 * 6;
    final who = tutorView ? l.studentName : l.tutor.name;

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 56,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              Text('${l.start.day}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.1)),
              Text(timeOf(context, l.start), style: const TextStyle(fontSize: 10.5, color: AppColors.text2)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.subject.of(context), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
              Text('${context.tr('with')} ${who.of(context)}', style: const TextStyle(color: AppColors.text2, fontSize: 13)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                Pill(st, key: Key('lesson-status-${l.id}'), bg: sbg, fg: sfg, wrap: true), // build 100: never over the date box
                Pill('${l.minutes} ${context.tr('min')}', bg: AppColors.surface, fg: AppColors.text2, icon: Icons.timer_outlined),
                Pill(l.online ? context.tr('online') : context.tr('in_person'), bg: AppColors.surface, fg: AppColors.text2, icon: l.online ? Icons.videocam_outlined : Icons.home_outlined),
                if (l.childName.isNotEmpty) Pill('${context.tr('for_child')} ${l.childName}', bg: AppColors.accentSoft, fg: AppColors.accent, icon: Icons.child_care_rounded),
                if (l.isTrial) Pill(context.isAr ? 'درس تجريبي' : 'Trial', bg: AppColors.accentSoft, fg: AppColors.accent, icon: Icons.emoji_objects_rounded),
                // Feature 6 (21 Dec): a seat in a group lesson
                if (l.groupId.isNotEmpty) Pill(context.isAr ? 'درس جماعي' : 'Group lesson', bg: AppColors.primarySoft, fg: AppColors.primary, icon: Icons.groups_rounded),
              ]),
            ]),
          ),
          // Build 107 (6, 5, 18): on a narrow phone with large text a long price took the width, so the text beside it
          // broke letter by letter; the price now keeps to a third of the screen and wraps.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.3),
            child: Text(money(l.price), key: Key('lesson-price-${l.id}'), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
        // Build 107 (5, 18): the summary, the reason and the link use the card's whole width, under the date box.
        // Round H5: the tutor's short summary of the lesson.
        if (l.summary.isNotEmpty)
          Container(
            key: Key('summary-${l.id}'),
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.isAr ? 'ملخص الدرس' : 'Lesson summary', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              Text(keepRangesTogether(l.summary), textDirection: directionOf(l.summary), style: const TextStyle(color: AppColors.text2, height: 1.4)),
            ]),
          ),
        // Build 83: the tutor's reason for declining or cancelling reaches the student.
        if (cancelReasonOf(l).isNotEmpty)
          Container(
            key: Key('cancel-reason-${l.id}'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.isAr ? 'سبب الإلغاء' : 'Reason given', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              Text(cancelReasonOf(l), textDirection: directionOf(cancelReasonOf(l)), style: const TextStyle(color: AppColors.text2, height: 1.4)),
            ]),
          ),
        // Build 83: the link the tutor added (the student never saw it).
        if (!tutorView && lessonLinkUri(l) != null && lessonButtons(l, DateTime.now()).join)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: InkWell(
              key: Key('lesson-link-${l.id}'),
              onTap: () => launchUrl(lessonLinkUri(l)!, mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank'),
              child: Row(children: [
                const Icon(Icons.link_rounded, size: 18, color: AppColors.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '${context.isAr ? 'رابط الدرس' : 'Lesson link'}: ${lessonLinkUri(l)!.host}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                  ),
                ),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: _actions(context, app, soon)),
        // Batch 9 (14.4): the task the tutor gave for before this lesson
        if (l.status == LessonStatus.upcoming && !ended && !tutorView && app.live) _BeforeLessonTask(key: Key('before-task-${l.id}'), lessonId: l.id),
      ]),
    );
  }

  List<Widget> _actions(BuildContext context, AppState app, bool soon) {
    final l = lesson;
    Widget btn(String label, IconData icon, VoidCallback onTap, {bool primary = false, Color? color}) => primary
        ? ElevatedButton.icon(style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: onTap, icon: Icon(icon, size: 18), label: Text(label))
        : OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: color ?? AppColors.ink, side: BorderSide(color: color ?? AppColors.line)),
            onPressed: onTap,
            icon: Icon(icon, size: 18),
            label: Text(label),
          );

    void chat() {
      final c = app.conversationFor(l.tutor);
      Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(conversation: c)));
    }

    final b = lessonButtons(l, DateTime.now());
    switch (l.status) {
      case LessonStatus.upcoming when l.awaitingTutor:
        // Session 1 (2): nothing to join yet. The tutor accepts or declines; the student can wait, write or cancel.
        if (tutorView) {
          // Build 83: a spinner until the server answers (3–10 s with nothing on screen before).
          final busy = app.isBusy('booking:${l.id}');
          return [
            BusyButton(
              key: Key('accept-booking-${l.id}'),
              busy: busy,
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
              icon: Icons.check_rounded,
              onPressed: () => app.answerBookingRequest(l, accept: true),
              child: Text(context.isAr ? 'قبول الحجز' : 'Accept'),
            ),
            BusyButton.outlined(
              key: Key('decline-booking-${l.id}'),
              busy: busy,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.danger)),
              icon: Icons.close_rounded,
              onPressed: () => _decline(context, app),
              child: Text(context.isAr ? 'رفض' : 'Decline'),
            ),
          ];
        }
        return [
          btn(context.tr('message_tutor'), Icons.chat_bubble_outline_rounded, chat),
          if (b.cancel) btn(context.tr('cancel_lesson'), Icons.close_rounded, () => _confirmCancel(context, app), color: AppColors.danger),
        ];
      case LessonStatus.upcoming when lessonEnded(l, DateTime.now()):
        // Session 2 leftovers (9): the lesson is over. No Join, Reschedule or Cancel; the student can rate it,
        // write to the tutor or book again (the server lets a lesson be rated once it ends).
        if (tutorView) return [];
        return [
          if (!l.reviewed) btn(context.tr('rate_lesson'), Icons.star_outline_rounded, () => _review(context, app), primary: true),
          btn(context.tr('message_tutor'), Icons.chat_bubble_outline_rounded, chat),
          btn(context.tr('book_again'), Icons.replay_rounded, () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingScreen(tutor: l.tutor, hourPrice: l.tutor.pricePerHour.toDouble(), subjectId: l.subjectId)))),
        ];
      case LessonStatus.upcoming:
        if (tutorView) {
          // Batch 9 (14.4): a task for the student to do before this lesson (one per lesson; giving it again changes it)
          return [
            // Feature 6: the group lesson's page (students, cancel, summary, the room)
            if (l.groupId.isNotEmpty) btn(context.isAr ? 'الدرس الجماعي' : 'Group lesson', Icons.groups_rounded, () => Navigator.push(context, MaterialPageRoute(builder: (_) => GroupLessonScreen(groupId: l.groupId))), primary: true),
            if (b.reschedule)
            btn(context.isAr ? 'مهمة قبل الدرس' : 'Task before the lesson', Icons.event_note_rounded, () async {
              if (!app.live) {
                toast(context, context.isAr ? 'تعمل في الحساب الحقيقي فقط.' : 'Works with a real account only.', icon: Icons.info_outline);
                return;
              }
              Homework? current;
              try {
                current = await Backend.I.taskBeforeLesson(l.id);
              } catch (_) {}
              if (context.mounted) await assignHomeworkDialog(context, lessonId: l.id, beforeLesson: true, current: current);
            }),
          ];
        }
        return [
          if (b.join)
            btn(context.tr('join_lesson'), Icons.videocam_rounded, () => app.live ? app.joinLesson(l) : Navigator.push(context, MaterialPageRoute(builder: (_) => ClassroomScreen(lesson: l))), primary: soon),
          btn(context.tr('message_tutor'), Icons.chat_bubble_outline_rounded, chat),
          // Round I1 (1.4): another day AND time, from the tutor's free times (it used to keep the old hour).
          // Build 83: only before the lesson starts.
          // Feature 6: a group lesson keeps the group's time (the seat can be cancelled, not moved).
          if (b.reschedule && l.groupId.isEmpty) btn(context.tr('reschedule'), Icons.edit_calendar_rounded, () => showRescheduleSheet(context, l)),
          if (l.groupId.isNotEmpty) btn(context.isAr ? 'الدرس الجماعي' : 'Group lesson', Icons.groups_rounded, () => Navigator.push(context, MaterialPageRoute(builder: (_) => GroupLessonScreen(groupId: l.groupId)))),
          if (b.cancel) btn(context.tr('cancel_lesson'), Icons.close_rounded, () => _confirmCancel(context, app), color: AppColors.danger),
        ];
      case LessonStatus.pending:
        // Build 83: a booking whose time has passed can no longer be paid (the server releases it).
        if (!b.pay) return [];
        return [
          btn(context.tr('complete_payment'), Icons.payments_rounded, () => app.payPending(l), primary: true),
          btn(context.tr('cancel'), Icons.close_rounded, () => app.cancelLesson(l), color: AppColors.danger),
        ];
      case LessonStatus.delivered:
        if (tutorView) return [];
        if (l.state == 'disputed') {
          return [Pill(context.isAr ? 'أبلغت عن هذا الدرس، وسيراجعه فريق درس' : 'You reported this lesson; Dars will review it',
              icon: Icons.hourglass_top_rounded, bg: AppColors.accentSoft, fg: const Color(0xFFB7791F))];
        }
        if (l.state == 'no_show') {
          // Round F: the student may dispute a no-show within 48 hours
          return [
            btn(context.isAr ? 'كنت حاضراً — أبلغ' : 'I was there — report', Icons.flag_outlined, () {
              app.disputeLesson(l, 'Marked as no-show, but the student says they attended');
              toast(context, context.tr('report_sent'));
            }),
            btn(context.tr('book_again'), Icons.replay_rounded, () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingScreen(tutor: l.tutor, hourPrice: l.tutor.pricePerHour.toDouble(), subjectId: l.subjectId)))),
          ];
        }
        return [
          l.reviewed
              // Batch 5: tap "Rated" to add badges or a comment later.
              ? InkWell(
                  key: Key('rated-${l.id}'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _review(context, app, again: true),
                  child: Pill(context.tr('rated'), icon: Icons.check_rounded, bg: AppColors.successSoft, fg: AppColors.success),
                )
              : btn(context.tr('rate_lesson'), Icons.star_outline_rounded, () => _review(context, app), primary: true),
          btn(context.tr('book_again'), Icons.replay_rounded, () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingScreen(tutor: l.tutor, hourPrice: l.tutor.pricePerHour.toDouble(), subjectId: l.subjectId)))),
          // Round H4: "first lesson not right" — the whole amount back, within 24 h, once per tutor.
          if (app.canAskFirstRefund(l))
            btn(context.isAr ? 'الدرس الأول لم يناسبني — استرداد' : 'First lesson not right — refund', Icons.undo_rounded,
                () => _confirmFirstRefund(context, app), color: AppColors.danger),
          if (!l.reviewed || !app.live) ...[
            btn(context.tr('not_satisfied'), Icons.sentiment_dissatisfied_outlined, () {
              app.disputeLesson(l, 'Student not satisfied with the lesson (first-hour guarantee)');
              toast(context, context.tr('report_sent'));
            }),
            btn(context.tr('no_show'), Icons.person_off_outlined, () {
              app.disputeLesson(l, 'Tutor did not show up');
              toast(context, context.tr('report_sent'));
            }),
          ],
        ];
      case LessonStatus.cancelled:
        if (tutorView) return []; // "book again" is for students (build 46 test)
        return [btn(context.tr('book_again'), Icons.replay_rounded, () => Navigator.push(context, MaterialPageRoute(builder: (_) => BookingScreen(tutor: l.tutor, hourPrice: l.tutor.pricePerHour.toDouble(), subjectId: l.subjectId))))];
    }
  }

  void _confirmFirstRefund(BuildContext context, AppState app) {
    final ar = context.isAr;
    showDialog(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(ar ? 'استرداد الدرس الأول' : 'First-lesson refund'),
        content: Text(ar
            ? 'سيُعاد كامل مبلغ هذا الدرس إلى رصيدك في درس. يمكنك طلب ذلك مرة واحدة فقط مع هذا المدرس.'
            : 'The whole amount of this lesson goes back to your Dars balance. You can ask for it once with this tutor.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(ar ? 'تراجع' : 'Back')),
          FilledButton(
            key: const Key('first-refund-ok'),
            onPressed: () {
              Navigator.pop(d);
              app.firstLessonRefund(lesson);
            },
            child: Text(ar ? 'استرداد' : 'Refund'),
          ),
        ],
      ),
    );
  }

  /// Session 1 (2): the tutor says no, with an optional reason the student sees.
  Future<void> _decline(BuildContext context, AppState app) async {
    final ar = context.isAr;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(ar ? 'رفض الحجز؟' : 'Decline this booking?', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(ar ? 'يعود المبلغ كاملاً إلى رصيد الطالب.' : 'The student gets all their money back.'),
          const SizedBox(height: 10),
          TextField(
            key: const Key('decline-reason'),
            controller: reason,
            maxLength: 300,
            decoration: InputDecoration(hintText: ar ? 'السبب (اختياري)' : 'Reason (optional)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(d, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: Text(ar ? 'رفض' : 'Decline'),
          ),
        ],
      ),
    );
    if (ok == true) await app.answerBookingRequest(lesson, accept: false, reason: reason.text);
  }

  void _confirmCancel(BuildContext context, AppState app) {
    // Launch fixes (test 1c): the box shows what the server will really do before the student confirms.
    final preview = app.live ? app.cancelPreview(lesson) : null;
    showDialog(
      context: context,
      builder: (d) => CancelLessonDialog(
        preview: preview,
        demoText: context.tr('cancel_lesson_q'),
        onConfirm: () => app.cancelLesson(lesson),
      ),
    );
  }

  /// Batch 5 (6.3): one tap on a star rates the lesson; badges and a comment can follow now or later.
  Future<void> _review(BuildContext context, AppState app, {bool again = false}) async {
    final before = again ? await app.myLessonReview(lesson) : null;
    if (!context.mounted) return;
    await showRateLessonSheet(
      context,
      lesson: lesson,
      badges: app.reviewBadges,
      initialStars: (before?['stars'] as num?)?.toInt() ?? (again ? 5 : null),
      initialBadges: [for (final b in (before?['badges'] as List? ?? const [])) '$b'],
      initialComment: (before?['comment'] as String?) ?? '',
      onRate: (s) => app.rateLesson(lesson, s),
      onDetails: (s, b, c) async {
        final ok = await app.rateLesson(lesson, s, badges: b, comment: c);
        if (ok && context.mounted) toast(context, context.tr('thanks_review'));
        return ok;
      },
    );
  }
}

/// The next two weeks of the tutor's free one-hour times; returns the chosen start (null = closed).
Future<DateTime?> pickPackageTime(BuildContext context, AppState app, Tutor tutor) async {
  final ar = context.isAr;
  final schedule = await app.scheduleFor(tutor);
  if (!context.mounted) return null;
  final now = DateTime.now();
  final days = [
    for (var i = 0; i < 14; i++)
      (day: DateTime(now.year, now.month, now.day + i), times: freeStartsOn(schedule, DateTime(now.year, now.month, now.day + i), 60).where((x) => !x.taken).toList()),
  ].where((d) => d.times.isNotEmpty).toList();
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SizedBox(
        height: MediaQuery.of(sheet).size.height * .7,
        child: schedule.periods.isEmpty || days.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                    schedule.periods.isEmpty
                        ? (ar ? 'هذا المدرس لم يحدد ساعات عمله بعد.' : 'This tutor has not set working hours yet.')
                        : (ar ? 'لا توجد أوقات متاحة خلال الأسبوعين القادمين.' : 'No free times in the next two weeks.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.text2, fontWeight: FontWeight.w700)),
              )
            : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
                Text(ar ? 'اختر وقت الدرس' : 'Choose the lesson time', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 8),
                for (final d in days) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 6),
                    child: Text(dayOf(sheet, d.day), style: const TextStyle(color: AppColors.text2, fontWeight: FontWeight.w700)),
                  ),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final x in d.times) ActionChip(label: Text(timeOf(sheet, x.time)), onPressed: () => Navigator.pop(sheet, x.time)),
                  ]),
                ],
              ]),
      ),
    ),
  );
}

/// Launch fixes (test 1c): "Cancel this lesson?" with the server's real result — full refund, no refund (and why),
/// or what goes back to a package. While it loads, the confirm button waits. [preview] null = demo mode.
class CancelLessonDialog extends StatelessWidget {
  final Future<Map<String, dynamic>?>? preview;
  final String demoText;
  final VoidCallback onConfirm;
  const CancelLessonDialog({super.key, required this.preview, required this.demoText, required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return FutureBuilder<Map<String, dynamic>?>(
      future: preview,
      builder: (context, snap) {
        final loading = preview != null && snap.connectionState != ConnectionState.done;
        final p = snap.data;
        final lose = cancelLosesMoney(p);
        return AlertDialog(
          title: Text(context.tr('cancel_lesson'), style: const TextStyle(fontWeight: FontWeight.w800)),
          content: loading
              ? const SizedBox(height: 48, child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)))
              : Text(preview == null ? demoText : cancelPreviewText(p, ar: ar, money: money),
                  key: const Key('cancel-result'), style: TextStyle(color: lose ? AppColors.danger : null, fontWeight: lose ? FontWeight.w700 : null)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('no'))),
            TextButton(
              key: const Key('cancel-confirm'),
              onPressed: loading
                  ? null
                  : () {
                      onConfirm();
                      Navigator.pop(context);
                    },
              child: Text(lose ? (ar ? 'إلغاء بدون استرداد' : 'Cancel without refund') : context.tr('yes'),
                  style: const TextStyle(color: AppColors.danger)),
            ),
          ],
        );
      },
    );
  }
}


/// Batch 9 (14.4): the student sees the task before the lesson on the lesson's card.
class _BeforeLessonTask extends StatefulWidget {
  const _BeforeLessonTask({super.key, required this.lessonId});
  final String lessonId;
  @override
  State<_BeforeLessonTask> createState() => _BeforeLessonTaskState();
}

class _BeforeLessonTaskState extends State<_BeforeLessonTask> {
  late Future<Homework?> _task = _get();

  Future<Homework?> _get() => Backend.I.taskBeforeLesson(widget.lessonId).catchError((_) => null);

  @override
  Widget build(BuildContext context) => FutureBuilder<Homework?>(
        future: _task,
        builder: (context, snap) {
          final h = snap.data;
          if (h == null) return const SizedBox.shrink();
          final ar = context.isAr;
          final done = h.answeredAt != null;
          return InkWell(
            onTap: () async {
              if (await showHomeworkSheet(context, h, mode: WorkspaceMode.student) && mounted) setState(() => _task = _get());
            },
            child: Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: done ? AppColors.successSoft : AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Icon(done ? Icons.check_circle_rounded : Icons.event_note_rounded, color: done ? AppColors.success : const Color(0xFF9A6200)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(ar ? 'مهمة قبل الدرس' : 'Task before the lesson', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                    Text(h.title, style: const TextStyle(height: 1.4)),
                  ]),
                ),
                const Icon(Icons.chevron_right_rounded),
              ]),
            ),
          );
        },
      );
}

/// Session 2 (Q.4): one lesson on its own page, opened from a notice about it (its summary, a change, a request).
class OneLessonScreen extends StatelessWidget {
  final String lessonId;
  final bool tutorView;
  const OneLessonScreen({super.key, required this.lessonId, this.tutorView = false});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    Lesson? l;
    for (final x in [...app.lessons, ...app.tutorLessons]) {
      if (x.id == lessonId) l = x;
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('lessons_title'))),
      body: l == null
          ? EmptyState(icon: Icons.event_note_rounded, title: context.tr('no_lessons'), body: '')
          : ListView(padding: const EdgeInsets.all(16), children: [
              MaxWidth(max: 700, child: LessonCard(key: Key('one-lesson-${l.id}'), lesson: l, tutorView: tutorView)),
            ]),
    );
  }
}
