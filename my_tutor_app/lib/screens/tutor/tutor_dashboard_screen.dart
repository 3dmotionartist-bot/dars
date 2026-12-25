import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/lesson_status.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/get_ready_card.dart';
import '../../widgets/after_lesson_prompt.dart';
import '../../widgets/busy_button.dart';
import '../../widgets/common.dart';
import '../shared/call_setup_screen.dart';
import '../shared/notifications_screen.dart';
import '../shared/wallet_screen.dart' show WalletTxRow;
import 'my_students_screen.dart';
import '../../room/lesson_room_screen.dart';
import '../../services/duty_hours.dart' as duty;
import '../../teach/teach_screens.dart' show TeachingToolsScreen;
import '../../group/group_screens.dart' show TutorGroupLessonsScreen;
import 'tutor_documents_screen.dart';
import 'tutor_shell.dart';
import '../../widgets/tutor_start.dart';

class TutorDashboardScreen extends StatelessWidget {
  const TutorDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final me = app.me;
    final wide = MediaQuery.of(context).size.width >= 900;
    final upcoming = app.tutorLessons.where((l) => lessonAhead(l, DateTime.now())).toList()..sort((a, b) => a.start.compareTo(b.start));

    return SafeArea(
      child: ListView(padding: EdgeInsets.zero, children: [
        // Batch 4 (12.4): 10 minutes before an online lesson
        if (app.live) GetReadyCard(lessons: app.tutorLessons, tutorSide: true, onJoin: app.joinLesson),
        // Batch 5 (6.3): after a lesson, ask the tutor for the summary
        if (app.live) const AfterLessonPrompt(tutorSide: true),
        MaxWidth(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Avatar(name: me.name, color: me.color, size: 48, online: app.tutorAvailable, photo: app.avatarUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(context.tr('tutor_hello'), style: const TextStyle(color: AppColors.text2)),
                    VerifiedName(me.name.of(context), size: 18, verified: !app.live || app.tutorVerification == 'approved'),
                  ]),
                ),
                if (!wide) ...[
                  IconButton(onPressed: app.toggleLocale, icon: const Icon(Icons.language_rounded)),
                  IconButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
                    icon: const Icon(Icons.notifications_none_rounded),
                  ),
                ],
              ]),
              const SizedBox(height: 16),
              if (app.tutorProfileMissing) ...[
                AppCard(
                  key: const Key('profile-missing'),
                  color: AppColors.dangerSoft,
                  borderColor: AppColors.danger,
                  child: Row(children: [
                    const Icon(Icons.wifi_off_rounded, color: AppColors.danger),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.isAr ? 'تعذّر تحميل ملفك. تحقق من الإنترنت.' : 'Couldn\'t load your profile. Check your internet.',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(onPressed: app.retryProfile, child: Text(context.isAr ? 'إعادة المحاولة' : 'Try again')),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              // 20 Dec (8): the start checklist (hidden once everything is done)
              if (app.live) const TutorChecklistCard(),
              if (!app.callSetup.done) ...[
                AppCard(
                  key: const Key('call-setup-card'),
                  color: AppColors.accentSoft,
                  borderColor: AppColors.accent,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CallSetupScreen())),
                  child: Row(children: [
                    const Icon(Icons.ring_volume_rounded, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.isAr ? 'أكمل إعدادات "استقبال المكالمات" حتى يرن هاتفك عند اتصال الطلاب.' : 'Finish "Receive calls" so your phone rings when students call.',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
                const SizedBox(height: 16),
              ],
              // Batch 9 (13.7): «جرّب الغرفة» — try the lesson room alone before a real lesson
              AppCard(
                key: const Key('practice-room'),
                onTap: () {
                  app.markRoomTried(); // 20 Dec (8): ticks "Try the room" on the start checklist
                  Navigator.push(context, MaterialPageRoute(builder: (c) => LessonRoomScreen.practiceRoom(ar: c.isAr)));
                },
                child: Row(children: [
                  const Icon(Icons.draw_rounded, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.isAr ? 'جرّب الغرفة' : 'Try the room', style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                        context.isAr
                            ? 'جرّب اللوح والملاحظات والمؤقّت وحدك قبل الدرس. لا يراه أحد ولا يُحفظ شيء.'
                            : 'Try the board, notes and timer alone before a lesson. Nobody sees it and nothing is saved.',
                        style: const TextStyle(color: AppColors.text2, fontSize: 12.5),
                      ),
                    ]),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
              const SizedBox(height: 12),
              // 20 Dec (7): "Share my profile" — the public link (approved tutors only: the page shows nobody else)
              if (!app.live || app.tutorVerification == 'approved') ...[
                AppCard(
                  key: const Key('share-profile'),
                  onTap: () => showShareProfileSheet(context),
                  child: Row(children: [
                    const Icon(Icons.share_rounded, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(context.isAr ? 'شارك ملفك' : 'Share my profile', style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          context.isAr ? 'رابط لملفك على واتساب أو فيسبوك، والحجز يتم في درس.' : 'A link to your profile for WhatsApp or Facebook; booking happens in Dars.',
                          style: const TextStyle(color: AppColors.text2, fontSize: 12.5),
                        ),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              // Batch 11 (14.8–14.10): games and tests, lesson plans, materials and the library
              AppCard(
                key: const Key('teaching-tools'),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TeachingToolsScreen())),
                child: Row(children: [
                  const Icon(Icons.extension_rounded, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(context.isAr ? 'أدوات التدريس' : 'Teaching tools', style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                        context.isAr ? 'ألعاب واختبارات، خطط دروس بوقت محدد، موادك، ومكتبة درس.' : 'Games and tests, timed lesson plans, your materials and the Dars library.',
                        style: const TextStyle(color: AppColors.text2, fontSize: 12.5),
                      ),
                    ]),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
              const SizedBox(height: 16),
              if (app.live && app.tutorVerification == 'approved' && app.pendingTutorChanges != null) ...[
                AppCard(
                  color: AppColors.accentSoft,
                  borderColor: AppColors.accent,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.hourglass_top_rounded, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(context.tr('pending_changes_t'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(context.tr('pending_changes_b'), style: const TextStyle(color: AppColors.text2, fontSize: 13.5, height: 1.5)),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              if (app.live && app.tutorVerification != null && app.tutorVerification != 'approved') ...[
                AppCard(
                  color: app.tutorVerification == 'rejected' ? AppColors.dangerSoft : AppColors.accentSoft,
                  borderColor: app.tutorVerification == 'rejected' ? AppColors.danger : AppColors.accent,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(app.tutorVerification == 'rejected' ? Icons.error_outline_rounded : Icons.hourglass_top_rounded,
                        color: app.tutorVerification == 'rejected' ? AppColors.danger : AppColors.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(context.tr(app.tutorVerification == 'rejected' ? 'profile_rejected_t' : 'treg_done_t'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          app.tutorVerification == 'rejected' ? (app.rejectionReason ?? '') : context.tr('profile_pending_b'),
                          style: const TextStyle(color: AppColors.text2, fontSize: 13.5, height: 1.5),
                        ),
                        if (app.tutorVerification == 'rejected' || !app.hasTutorDoc('id') || !app.hasTutorDoc('certificate'))
                          TextButton.icon(
                            key: const Key('fix-docs'),
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorDocumentsScreen())),
                            icon: const Icon(Icons.upload_file_rounded, size: 18),
                            label: Text(context.tr('fix_and_resend')),
                          ),
                      ]),
                    ),
                    IconButton(onPressed: app.refresh, icon: const Icon(Icons.refresh_rounded), tooltip: context.tr('refresh')),
                  ]),
                ),
                const SizedBox(height: 12),
              ],

              // Availability switch — drives live requests
              AppCard(
                color: app.tutorAvailable ? AppColors.primary : Colors.white,
                borderColor: app.tutorAvailable ? AppColors.primary : AppColors.line,
                child: Column(children: [
                  Row(children: [
                    Icon(app.tutorAvailable ? Icons.wifi_tethering_rounded : Icons.wifi_tethering_off_rounded, color: app.tutorAvailable ? Colors.white : AppColors.text3, size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(context.tr('available_toggle'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: app.tutorAvailable ? Colors.white : AppColors.ink)),
                        // Session 2 (O.1): said "you will not receive live requests" while on duty
                        Text(
                            duty.availabilityLine(
                              switchedOn: app.tutorAvailable,
                              onDuty: app.onDutyNow,
                              dutyEnds: duty.dutyEndsAt(app.dutyHours, DateTime.now()),
                              dndUntil: app.dndUntil,
                              now: DateTime.now(),
                              ar: context.isAr,
                              clock: (d) => timeOf(context, d),
                            ),
                            key: const Key('availability-line'),
                            style: TextStyle(color: app.tutorAvailable ? const Color(0xD9FFFFFF) : AppColors.text2, fontSize: 13)),
                      ]),
                    ),
                    // Build 83: a spinner while the server saves it
                    BusySwitch(value: app.tutorAvailable, busy: app.isBusy('available'), activeColor: AppColors.accent, onChanged: app.setAvailable),
                  ]),
                  // Batch 10 (14.7): on duty now (requests come even with the switch off)
                  if (app.onDutyNow)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        Icon(Icons.bolt_rounded, size: 18, color: app.tutorAvailable ? Colors.white : AppColors.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            key: const Key('on-duty-line'),
                            app.liveHelpOn
                                ? (context.isAr
                                    ? 'أنت في ساعات المناوبة حتى ${timeOf(context, duty.dutyEndsAt(app.dutyHours, DateTime.now())!)}: تصلك الطلبات الفورية.'
                                    : 'You are on duty until ${timeOf(context, duty.dutyEndsAt(app.dutyHours, DateTime.now())!)}: live requests reach you.')
                                : (context.isAr ? 'ساعات المناوبة متوقفة الآن بسبب «عدم الإزعاج».' : 'Duty hours are paused by do not disturb.'),
                            style: TextStyle(color: app.tutorAvailable ? Colors.white : AppColors.ink, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  // Build 83: the longer "Do not disturb (calls … are listed)" text gets its own line; the times follow.
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.do_not_disturb_on_outlined, size: 18, color: app.tutorAvailable ? Colors.white : AppColors.text2),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(context.tr('dnd'),
                          key: const Key('dnd-text'), style: TextStyle(color: app.tutorAvailable ? Colors.white : AppColors.text2, fontSize: 13, height: 1.4)),
                    ),
                    if (app.isBusy('dnd'))
                      const Padding(
                        padding: EdgeInsetsDirectional.only(start: 6),
                        child: SizedBox(key: Key('dnd-busy'), width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                  ]),
                  const SizedBox(height: 6),
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 6, children: [
                    Text('${context.isAr ? 'لمدة' : 'For'}:', style: TextStyle(color: app.tutorAvailable ? Colors.white : AppColors.text2, fontSize: 13)),
                    const SizedBox(width: 6),
                    // Round G2: the buttons stay together (they move to the next line as one group). Session 2 (O.3): + 30 minutes.
                    Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final h in duty.dndChoices)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: InkWell(
                          key: Key('dnd-$h'),
                          onTap: app.isBusy('dnd') ? null : () => app.setDnd(app.dndMinutes == h && app.dndUntil != null ? 0 : h),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: app.dndMinutes == h && app.dndUntil != null ? AppColors.accent : (app.tutorAvailable ? const Color(0x26FFFFFF) : AppColors.surface),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(duty.dndLabel(h, ar: context.isAr), softWrap: false, style: TextStyle(fontWeight: FontWeight.w700, color: app.tutorAvailable ? Colors.white : AppColors.ink)),
                          ),
                        ),
                      ),
                    ]),
                  ]),
                ]),
              ),
              const SizedBox(height: 14),

              // Stats
              GridView.count(
                crossAxisCount: wide ? 4 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: wide ? 1.9 : 1.4,
                children: [
                  // Build 83: only lessons delivered this month (it added every confirmed future lesson as well);
                  // what confirmed lessons this month should bring shows below as "expected".
                  _stat(context.tr('stat_earnings'), money(monthEarnings(app.tutorLessons, DateTime.now()).earned), Icons.payments_rounded, AppColors.success,
                      sub: monthEarnings(app.tutorLessons, DateTime.now()).expected > 0
                          ? '${context.isAr ? 'متوقع' : 'Expected'} +${money(monthEarnings(app.tutorLessons, DateTime.now()).expected)}'
                          : null,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EarningsScreen()))),
                  _stat(context.tr('stat_hours'), '${me.hoursTaught}', Icons.schedule_rounded, AppColors.info),
                  _stat(context.tr('stat_rating'), me.rating.toStringAsFixed(1), Icons.star_rounded, AppColors.accent),
                  _stat(context.tr('stat_students_taught'), '${app.live ? app.taughtStudents : me.students}', Icons.groups_rounded, AppColors.lavenderInk,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyStudentsScreen()))),
                ],
              ),

              // Live requests preview
              SectionTitle(context.tr('incoming_requests'), action: context.tr('see_all'), onAction: () => TutorShell.of(context)?.go(1)),
              if (!app.liveHelpOn || app.liveRequests.isEmpty)
                AppCard(child: Row(children: [
                  const Icon(Icons.inbox_outlined, color: AppColors.text3),
                  const SizedBox(width: 10),
                  Expanded(child: Text(app.liveHelpOn ? context.tr('no_requests') : context.tr('no_requests_b'), style: const TextStyle(color: AppColors.text2))),
                ]))
              else
                for (final r in app.liveRequests.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      onTap: () => TutorShell.of(context)?.go(1),
                      child: Row(children: [
                        Avatar(name: r.studentName, color: r.color, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${r.studentName.of(context)} · ${r.subject.of(context)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(r.text.isNotEmpty ? r.text : '🎤 ${context.tr('voice_msg')} 0:${two(r.voiceSeconds)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.text2)),
                          ]),
                        ),
                        const Icon(Icons.bolt_rounded, color: AppColors.accent),
                      ]),
                    ),
                  ),

              // Feature 6 (21 Dec): the tutor's group lessons (when Dars has switched them on)
              if (app.groupLessonsOn) ...[
                AppCard(
                  key: const Key('tutor-group-lessons'),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorGroupLessonsScreen())),
                  child: Row(children: [
                    const Icon(Icons.groups_2_rounded, color: AppColors.primary, size: 28),
                    const SizedBox(width: 12),
                    Expanded(child: Text(context.isAr ? 'دروسي الجماعية' : 'My group lessons', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.text3),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
              // My students
              AppCard(
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyStudentsScreen())),
                child: Row(children: [
                  const Icon(Icons.groups_rounded, color: AppColors.primary, size: 28),
                  const SizedBox(width: 12),
                  Expanded(child: Text(context.tr('my_students'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                  Pill('${app.myStudents.length}', bg: AppColors.primarySoft, fg: AppColors.primary),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.text3),
                ]),
              ),
              const SizedBox(height: 12),

              // Upcoming lessons
              SectionTitle(context.tr('upcoming_lessons'), action: context.tr('see_all'), onAction: () => TutorShell.of(context)?.go(2)),
              for (final l in upcoming.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    child: Row(children: [
                      Avatar(name: l.studentName, color: AppColors.info, size: 44, photo: app.photoOf(l.studentId)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(l.subject.of(context), style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text('${l.studentName.of(context)} · ${dayOf(context, l.start)} ${timeOf(context, l.start)}', style: const TextStyle(color: AppColors.text2, fontSize: 13)),
                        ]),
                      ),
                      Pill(l.online ? context.tr('online') : context.tr('in_person'), bg: AppColors.surface, fg: AppColors.text2),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _stat(String label, String value, IconData icon, Color color, {VoidCallback? onTap, String? sub}) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Icon(icon, color: color),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.text2, fontSize: 12.5)),
            if (sub != null) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.text3, fontSize: 11.5)),
          ]),
        ]),
      );
}

/// Build 83: the dashboard's "This month". [earned]: the tutor's share (price minus commission) of lessons
/// delivered this month, a student no-show included (the student pays for it), a lesson under review not yet.
/// [expected]: confirmed lessons this month that are not delivered yet (a request waiting for an answer is not
/// counted). It used to add every pending and confirmed future lesson.
({double earned, double expected}) monthEarnings(Iterable<Lesson> lessons, DateTime now) {
  var earned = 0.0, expected = 0.0;
  for (final l in lessons) {
    if (l.start.year != now.year || l.start.month != now.month) continue;
    final net = l.price - l.commission;
    if (l.status == LessonStatus.delivered && l.state != 'disputed') {
      earned += net;
    } else if (l.status == LessonStatus.upcoming && !l.awaitingTutor) {
      expected += net;
    }
  }
  return (earned: earned, expected: expected);
}

/// Tutor balance: pending / confirmed, commission breakdown, payout request.
class EarningsScreen extends StatefulWidget {
  const EarningsScreen({super.key});
  @override
  State<EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<EarningsScreen> {
  static const _prefsKey = 'dars.payout_details';
  String _method = 'sham_cash';
  final _holder = TextEditingController();
  final _account = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    _holder.dispose();
    _account.dispose();
    super.dispose();
  }

  /// The details used last time, remembered on this device.
  Future<void> _loadSaved() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw == null || !mounted) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        _method = '${m['method'] ?? _method}';
        _holder.text = '${m['holder'] ?? ''}';
        _account.text = '${m['account'] ?? ''}';
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance())
          .setString(_prefsKey, jsonEncode({'method': _method, 'holder': _holder.text.trim(), 'account': _account.text.trim()}));
    } catch (_) {}
  }

  String _methodName(String k, bool ar) => switch (k) {
        'sham_cash' => ar ? 'شام كاش' : 'Sham Cash',
        'syriatel_cash' => ar ? 'سيريتل كاش' : 'Syriatel Cash',
        'mtn_cash' => ar ? 'MTN كاش' : 'MTN Cash',
        'bank' => ar ? 'تحويل بنكي' : 'Bank transfer',
        'paypal' => 'PayPal',
        _ => 'Western Union',
      };

  Future<void> _request(AppState app) async {
    final ar = context.isAr;
    final holder = _holder.text.trim();
    final account = _account.text.trim();
    if (holder.isEmpty || account.isEmpty) {
      toast(context, ar ? 'اكتب اسم صاحب الحساب ورقم الحساب أو المحفظة' : 'Enter the account holder name and the account or wallet number', icon: Icons.info_outline);
      return;
    }
    final amount = double.parse(app.tutorConfirmed.toStringAsFixed(2));
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(ar ? 'تأكيد طلب التحويل' : 'Confirm payout'),
        content: Text(
          ar
              ? 'سنحوّل ${money(amount)} إلى:\n${_methodName(_method, ar)}\n$holder\n$account'
              : 'We will send ${money(amount)} to:\n${_methodName(_method, ar)}\n$holder\n$account',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ar ? 'تعديل' : 'Edit')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ar ? 'تأكيد' : 'Confirm')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _busy = true);
    await _save();
    final ok = await app.requestPayout(method: _method, amount: amount, holderName: holder, account: account);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) toast(context, context.tr('payout_sent'));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.surface, surfaceTintColor: AppColors.surface, title: Text(context.tr('earnings'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: MaxWidth(
        max: 720,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: _box(context.tr('pending_amount'), app.tutorPending, AppColors.accent)),
            const SizedBox(width: 10),
            Expanded(child: _box(context.tr('confirmed_amount'), app.tutorConfirmed, AppColors.success)),
          ]),
          if (app.tutorHeld > 0) ...[
            const SizedBox(height: 8),
            Text(
              context.isAr
                  ? 'قيد الانتظار ${money(app.tutorHeld)}: تصبح أرباح الدرس قابلة للسحب بعد ${app.earningsHoldHours} ساعة، أو بعد قرار الإدارة إذا أبلغ الطالب عن مشكلة.'
                  : 'On hold ${money(app.tutorHeld)}: lesson earnings can be withdrawn ${app.earningsHoldHours} hours after the lesson, or after Dars decides if the student reported a problem.',
              style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.5),
            ),
          ],
          const SizedBox(height: 12),
          AppCard(
            child: Column(children: [
              _row(context.isAr ? 'رسوم الدروس المكتملة' : 'Delivered lesson fees', money(app.tutorGross)),
              _row(context.tr('commission'), '-${money(app.tutorCommission)}'),
              const Divider(),
              _row(context.isAr ? 'الصافي' : 'Net', money(app.tutorGross - app.tutorCommission), bold: true),
            ]),
          ),
          SectionTitle(context.tr('payout_method')),
          for (final k in const ['sham_cash', 'syriatel_cash', 'mtn_cash', 'bank', 'paypal', 'wu'])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ChoiceTile(
                title: _methodName(k, context.isAr),
                icon: k == 'bank' ? Icons.account_balance_rounded : (k == 'paypal' || k == 'wu' ? Icons.public_rounded : Icons.phone_android_rounded),
                selected: _method == k,
                onTap: () => setState(() => _method = k),
              ),
            ),
          const SizedBox(height: 6),
          TextField(
            controller: _holder,
            maxLength: 120,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: context.isAr ? 'اسم صاحب الحساب' : 'Account holder name', counterText: ''),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _account,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: _method == 'paypal'
                  ? (context.isAr ? 'بريد PayPal' : 'PayPal email')
                  : (_method == 'bank' ? (context.isAr ? 'رقم الحساب / IBAN' : 'Account number / IBAN') : (context.isAr ? 'رقم الحساب أو المحفظة' : 'Account or wallet number')),
              counterText: '',
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: app.tutorConfirmed <= 0 || _busy ? null : () => _request(app),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : const Icon(Icons.send_rounded),
            label: Text('${context.tr('pay_me')} · ${money(app.tutorConfirmed)}'),
          ),
          // 24 Dec (premium test, note 1): tutors have no wallet screen, so every line that changed the balance
          // (lesson earnings, payouts, premium plan charges and refunds, Dars adjustments) is listed here.
          const SizedBox(height: 18),
          SectionTitle(context.isAr ? 'سجل الرصيد' : 'Balance history'),
          if (app.transactions.isEmpty)
            Padding(
              key: const Key('balance-history-empty'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(context.isAr ? 'لا حركات بعد.' : 'Nothing yet.', style: const TextStyle(color: AppColors.text3)),
            )
          else
            for (final tx in app.transactions) WalletTxRow(tx),
        ]),
      ),
    );
  }

  Widget _box(String label, double v, Color c) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: AppColors.text2)),
          const SizedBox(height: 4),
          MoneyAmount(v, key: Key('earn-box-$label'), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: c)), // build 107 (6)
        ]),
      );

  Widget _row(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Text(k, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
          const Spacer(),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ]),
      );
}
