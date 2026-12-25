import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config.dart';
import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/ai_draft.dart' show aiReportSwitchText;
import '../../services/invite_rules.dart';
import '../../services/platform_caps.dart';
import '../../services/ringer.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/support_whatsapp.dart';
import '../student/tutor_profile_screen.dart';
import '../tutor/my_students_screen.dart';
import '../tutor/tutor_settings_screen.dart';
import '../../widgets/data_saver_ui.dart';
import 'account_security.dart';
import 'report_problem_sheet.dart';
import 'call_setup_screen.dart';
import 'device_check_screen.dart';
import 'edit_profile_screen.dart';
import 'family_screen.dart';
import 'legal_screens.dart';
import 'notifications_screen.dart';
import 'reminder_settings_screen.dart';
import 'wallet_screen.dart';
import 'weekly_report_screen.dart';
import '../../recording/recordings_screen.dart';
import '../../premium/premium_screen.dart';

class AccountScreen extends StatelessWidget {
  final bool embedded;
  const AccountScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final isTutor = app.role == UserRole.tutor;
    final level = MockData.levels.firstWhere((l) => l.id == app.levelId, orElse: () => MockData.levels[3]);

    final content = MaxWidth(
      max: 720,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        AppCard(
          child: Row(children: [
            Avatar(name: L(app.name, app.name), color: AppColors.primary, size: 64, photo: app.avatarUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(isTutor ? app.me.name.of(context) : (app.name.isEmpty ? '—' : app.name),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                // Batch 3-fix2: an e-mail stays on one line (it broke mid-word at 360 px); a long one shrinks.
                AccountContactLine(app.phone.isEmpty ? '+963 9xx xxx xxx' : app.phone),
                const SizedBox(height: 4),
                Pill(accountRoleLine(context, app.role, level.name.of(context)), key: const Key('account-role-line'),
                    bg: AppColors.primarySoft, fg: AppColors.primary),
              ]),
            ),
            IconButton(
              tooltip: context.tr('edit_profile'),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen())),
              icon: const Icon(Icons.edit_outlined),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        if (!isTutor)
          BalanceCard(
            label: context.tr('wallet_balance'),
            amount: money(app.walletBalance),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen())),
          ),
        const SizedBox(height: 12),
        _group([
          if (isTutor) ...[
            MenuRow(icon: Icons.badge_outlined, title: context.tr('public_profile'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TutorProfileScreen(tutor: app.me)))),
            MenuRow(icon: Icons.edit_note_rounded, title: context.tr('edit_profile'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen()))),
            MenuRow(
              icon: Icons.groups_rounded,
              title: context.tr('my_students'),
              trailing: '${app.myStudents.length}',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyStudentsScreen())),
            ),
            MenuRow(icon: Icons.schedule_rounded, title: context.tr('my_availability'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorSettingsScreen()))),
            MenuRow(icon: Icons.card_giftcard_rounded, title: context.tr('my_packages'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TutorSettingsScreen(initialTab: 1)))),
            // Feature 9 (22 Dec): the premium plan (only while Admin has it switched on)
            if (app.premiumOn)
              MenuRow(
                key: const Key('premium-plan'),
                icon: Icons.workspace_premium_rounded,
                title: context.isAr ? 'الاشتراك المميز' : 'Premium plan',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PremiumPlanScreen())),
              ),
          ] else ...[
            MenuRow(icon: Icons.edit_note_rounded, title: context.tr('edit_profile'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditProfileScreen()))),
            MenuRow(icon: Icons.receipt_long_rounded, title: context.tr('wallet'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletScreen()))),
            if (app.role == UserRole.parent)
              MenuRow(
                key: const Key('my-children'),
                icon: Icons.family_restroom_rounded,
                title: context.tr('my_children'),
                trailing: '${app.childAccounts.length + app.childProfiles.length}',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FamilyScreen())),
              ),
            if (app.waitingForParent)
              MenuRow(
                key: const Key('parent-approval-row'),
                icon: Icons.family_restroom_rounded,
                title: context.tr('parent_approval'),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (_) => const SafeArea(child: Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16), child: ParentApprovalCard())),
                ),
              ),
            MenuRow(
              icon: Icons.favorite_border_rounded,
              title: context.tr('favorites'),
              trailing: '${app.favorites.length}',
              onTap: () => _favorites(context, app),
            ),
            // Feature 4 (20 Dec): the student's personal invite code (only while Admin has it switched on).
            if (app.role == UserRole.student && app.inviteOn && app.inviteCode.isNotEmpty)
              MenuRow(
                key: const Key('invite-friends'),
                icon: Icons.redeem_rounded,
                title: context.isAr ? 'ادعُ صديقاً' : 'Invite a friend',
                trailing: app.inviteCode,
                onTap: () => showInviteSheet(context),
              ),
            // Feature 5 (20 Dec): the Friday reports about the children.
            if (app.role == UserRole.parent)
              MenuRow(
                key: const Key('weekly-reports'),
                icon: Icons.summarize_outlined,
                title: context.isAr ? 'التقارير الأسبوعية' : 'Weekly reports',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WeeklyReportsScreen())),
              ),
          ],
          // Feature 7 (21 Dec): lesson recordings (board and voice): mine, or my children's
          if (app.recordingOn)
            MenuRow(
              key: const Key('lesson-recordings'),
              icon: Icons.play_circle_outline_rounded,
              title: context.isAr ? 'تسجيلات الدروس' : 'Lesson recordings',
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecordingsScreen())),
            ),
          MenuRow(
            icon: Icons.notifications_none_rounded,
            title: context.tr('notifications'),
            badge: app.unreadNotifications,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
          ),
          MenuRow(icon: Icons.phone_in_talk_outlined, title: context.tr('call_settings'), trailing: context.tr('call_${app.callPermission}'), onTap: () => _callSettings(context, app)),
          MenuRow(
            key: const Key('notification-settings'),
            icon: Icons.notifications_active_outlined,
            title: context.isAr ? 'إعدادات الإشعارات' : 'Notification settings',
            onTap: () => _notificationSettings(context, app),
          ),
          MenuRow(icon: Icons.language_rounded, title: context.tr('language'), trailing: context.isAr ? 'العربية' : 'English', onTap: app.toggleLocale),
          // 20 Dec (9): data saver for weak internet (this device) and the data the last lesson used
          const DataSaverRows(),
          // Batch 3 (3.2 / 3.3)
          if (app.live)
            MenuRow(
              key: const Key('change-password'),
              icon: Icons.lock_reset_rounded,
              title: context.tr('pw_change_t'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordScreen())),
            ),
          if (app.role == UserRole.parent && app.ageApprovals.isNotEmpty)
            MenuRow(
              key: const Key('age-approvals'),
              icon: Icons.cake_outlined,
              title: context.tr('age_approvals'),
              badge: app.ageApprovals.length,
              onTap: () => showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (_) => const AgeApprovalsSheet()),
            ),
        ]),
        // Feature 4 (20 Dec): the old "Invite & earn 10%" box is gone; "Invite a friend" (above) shows each
        // student's own code.
        const SizedBox(height: 12),
        _group([
          if (!app.live)
            MenuRow(icon: Icons.swap_horiz_rounded, title: context.tr(isTutor ? 'switch_student' : 'switch_tutor'), onTap: () {
              app.switchRole();
              if (Navigator.canPop(context)) Navigator.popUntil(context, (r) => r.isFirst);
            }),
          MenuRow(icon: Icons.support_agent_rounded, title: context.tr('support'), onTap: () => openSupportWhatsApp(context)),
          // 20 Dec (10): a line + optional screenshot, build, device, network and the last error go to Admin
          if (app.live)
            MenuRow(
              key: const Key('report-problem'),
              icon: Icons.bug_report_outlined,
              title: context.isAr ? 'الإبلاغ عن مشكلة' : 'Report a problem',
              onTap: () => showReportProblem(context),
            ),
          if (app.live && app.phoneSignIn && !app.phone.startsWith('+'))
            MenuRow(key: const Key('link-phone'), icon: Icons.phone_android_rounded, title: context.tr('link_phone'), onTap: () => _linkPhone(context, app)),
          MenuRow(key: const Key('open-terms'), icon: Icons.policy_outlined, title: context.tr('terms_title'), onTap: () => openLegal(context, 'terms')),
          MenuRow(key: const Key('open-privacy'), icon: Icons.privacy_tip_outlined, title: context.tr('privacy'), onTap: () => openLegal(context, 'privacy')),
          MenuRow(icon: Icons.logout_rounded, title: context.tr('logout'), color: AppColors.danger, onTap: () {
            if (Navigator.canPop(context)) Navigator.popUntil(context, (r) => r.isFirst);
            app.logout();
          }),
        ]),
        const SizedBox(height: 16),
        Center(child: Text('${context.tr('app_name')} · ${context.tr('version')} ${DarsConfig.versionText()}', key: const Key('app-version'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5))),
        TextButton(
          key: const Key('delete-account'),
          onPressed: () async {
            if (!app.live) {
              toast(context, context.tr('delete_account'), icon: Icons.info_outline);
              return;
            }
            final yes = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: Text(context.tr('delete_account'), style: const TextStyle(fontWeight: FontWeight.w800)),
                content: Text(context.tr('delete_account_q'), style: const TextStyle(height: 1.6)),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('cancel'))),
                  TextButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('delete_account'), style: const TextStyle(color: AppColors.danger))),
                ],
              ),
            );
            if (yes != true || !context.mounted) return;
            if (Navigator.canPop(context)) Navigator.popUntil(context, (r) => r.isFirst);
            await app.requestAccountDeletion();
          },
          child: Text(context.tr('delete_account'), style: const TextStyle(color: AppColors.text3)),
        ),
      ]),
    );

    if (embedded) return SafeArea(child: content);
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.surface, surfaceTintColor: AppColors.surface, title: Text(context.tr('account_title'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: content,
    );
  }

  Widget _group(List<Widget> rows) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.line)),
        child: Column(children: [
          for (int i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) const Divider(height: 1, indent: 68),
          ],
        ]),
      );

  /// Round E5: add a phone number to an e-mail account (only while phone sign-in is switched on).
  Future<void> _linkPhone(BuildContext context, AppState app) async {
    final phone = TextEditingController(text: '+963');
    final code = TextEditingController();
    var sent = false;
    await showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          title: Text(context.tr('link_phone'), style: const TextStyle(fontWeight: FontWeight.w800)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(context.tr('link_phone_b'), style: const TextStyle(color: AppColors.text2, height: 1.5)),
            const SizedBox(height: 10),
            TextField(controller: phone, enabled: !sent, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr),
            if (sent) ...[
              const SizedBox(height: 10),
              TextField(controller: code, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, decoration: InputDecoration(hintText: context.tr('enter_code'))),
            ],
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('cancel'))),
            TextButton(
              onPressed: () async {
                if (!sent) {
                  if (await app.linkPhone(phone.text)) set(() => sent = true);
                } else if (await app.verifyLinkedPhone(phone.text, code.text.trim()) && d.mounted) {
                  Navigator.pop(d);
                }
              },
              child: Text(context.tr(sent ? 'save' : 'send_code')),
            ),
          ],
        ),
      ),
    );
  }

  /// Round D: which push notifications this account gets (all on by default).
  void _notificationSettings(BuildContext context, AppState app) {
    app.loadNotificationPrefs();
    app.loadWeeklyReportPref();
    app.checkFullScreen();
    app.loadAiReport();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Consumer<AppState>(
        builder: (ctx, a, _) {
          final ar = ctx.isAr;
          return SafeArea(
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(ar ? 'إعدادات الإشعارات' : 'Notification settings', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              SwitchListTile(
                key: const Key('notify-messages'),
                value: a.notifyMessages,
                onChanged: (v) => a.setNotificationPref(messages: v),
                title: Text(ar ? 'الرسائل' : 'Messages'),
                subtitle: Text(ar ? 'اسم المرسل وجزء من الرسالة' : 'Sender name and a short preview'),
              ),
              SwitchListTile(
                key: const Key('notify-calls'),
                value: a.notifyCalls,
                onChanged: (v) => a.setNotificationPref(calls: v),
                title: Text(ar ? 'المكالمات' : 'Calls'),
                subtitle: Text(ar ? 'رنين المكالمات الواردة والمكالمات الفائتة' : 'Ringing for incoming calls, and missed calls'),
              ),
              if (!a.callSetup.done)
                ListTile(
                  key: const Key('call-setup-warning'),
                  leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFE5484D)),
                  title: Text(ar ? 'قد لا يرن هاتفك وهو في وضع السكون' : 'Your phone may not ring while asleep'),
                  subtitle: Text(ar ? 'أكمل إعدادات "استقبال المكالمات"' : 'Finish the "Receive calls" settings'),
                  trailing: TextButton(
                    onPressed: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => const CallSetupScreen())),
                    child: Text(ar ? 'فتح' : 'Open'),
                  ),
                )
              else if (a.fullScreenBlocked)
                ListTile(
                  key: const Key('full-screen-warning'),
                  leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFE5484D)),
                  title: Text(ar ? 'المكالمات لا تظهر بملء الشاشة' : 'Calls can\'t fill the screen'),
                  subtitle: Text(a.lockScreenSteps),
                  trailing: TextButton(onPressed: Ringer.openFullScreenSettings, child: Text(ar ? 'فتح' : 'Open')),
                ),
              SwitchListTile(
                key: const Key('notify-reminders'),
                value: a.notifyReminders,
                onChanged: (v) => a.setNotificationPref(reminders: v),
                title: Text(ar ? 'تذكير بالدروس' : 'Lesson reminders'),
                subtitle: Text(ar ? 'قبل الدرس بيوم وبساعة وبعشر دقائق' : '1 day, 1 hour and 10 minutes before'),
              ),
              // Feature 5 (20 Dec): parents only.
              if (a.role == UserRole.parent)
                SwitchListTile(
                  key: const Key('notify-weekly-report'),
                  value: a.notifyWeeklyReport,
                  onChanged: (v) => a.setWeeklyReportPref(v),
                  title: Text(ar ? 'التقرير الأسبوعي' : 'Weekly report'),
                  subtitle: Text(ar
                      ? 'كل جمعة 6 مساءً: دروس الأسبوع والحضور والواجبات وملاحظة المعلّم'
                      : 'Fridays 6 PM: the week\'s lessons, attendance, homework and the tutor\'s note'),
                ),
              // Batch 4 (6.2, 04, 12.5)
              ListTile(
                key: const Key('reminder-settings'),
                leading: const Icon(Icons.alarm),
                title: Text(ar ? 'أوقات التذكير والأصوات والبريد' : 'Reminder times, sounds and emails'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => const ReminderSettingsScreen())),
              ),
              ListTile(
                key: const Key('device-check'),
                leading: const Icon(Icons.videocam_outlined),
                title: Text(ar ? 'فحص الكاميرا والميكروفون' : 'Check camera and microphone'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => const DeviceCheckScreen())),
              ),
              // Batch 10 (14.5): shown only once the AI lesson report is switched on.
              if (a.aiReportEnabled)
                SwitchListTile(
                  key: const Key('ai-report-ok'),
                  value: a.aiReportOk,
                  onChanged: (v) => a.setAiReportOk(v),
                  title: Text(ar ? 'مسودة تقرير الدرس بالذكاء الاصطناعي' : 'AI draft of the lesson report'),
                  // Session 2 leftovers (14): what really goes to Google (no audio)
                  subtitle: Text(aiReportSwitchText(ar: ar)),
                ),
              // Batch 2 (11.1): the Windows app only.
              if (Caps.desktop) ...[
                SwitchListTile(
                  key: const Key('desk-autostart'),
                  value: a.startWithWindows,
                  onChanged: (v) => a.setStartWithWindows(v),
                  title: Text(ar ? 'تشغيل درس عند تشغيل الكمبيوتر' : 'Start Dars when the computer starts'),
                  subtitle: Text(ar ? 'يبقى درس بجانب الساعة ليصلك كل شيء' : 'Dars waits next to the clock, so nothing is missed'),
                ),
                SwitchListTile(
                  key: const Key('desk-dnd'),
                  value: a.deskDnd,
                  onChanged: (v) => a.setDeskDnd(v),
                  title: Text(ar ? 'عدم الإزعاج على هذا الكمبيوتر' : 'Do not disturb on this computer'),
                  subtitle: Text(ar ? 'لا إشعارات ولا رنين؛ المكالمات تظهر كفائتة' : 'No notifications or ringing; calls show as missed'),
                ),
              ],
              const SizedBox(height: 12),
            ])),
          );
        },
      ),
    );
  }

  void _callSettings(BuildContext context, AppState app) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 14),
          Text(context.tr('call_settings'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          for (final v in ['all', 'mine', 'ask'])
            RadioListTile<String>(
              value: v,
              groupValue: app.callPermission,
              activeColor: AppColors.primary,
              title: Text(context.tr('call_$v')),
              onChanged: (x) {
                app.setCallPermission(x!);
                Navigator.pop(sheet);
              },
            ),
          const SizedBox(height: 10),
        ]),
      ),
    );
  }

  void _favorites(BuildContext context, AppState app) {
    final favs = app.tutors.where((t) => app.favorites.contains(t.id)).toList();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('favorites'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (favs.isEmpty) Text(context.tr('no_tutors')),
            for (final t in favs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(name: t.name, color: t.color, photo: t.photoUrl, size: 44),
                title: Text(t.name.of(context), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(t.headline.of(context), maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  Navigator.pop(sheet);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => TutorProfileScreen(tutor: t)));
                },
              ),
          ]),
        ),
      ),
    );
  }
}

/// Feature 4 (20 Dec 2026): the student's invite code, what the friend and the student get, copy and share.
Future<void> showInviteSheet(BuildContext context) {
  final app = context.read<AppState>();
  app.loadInvite();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => Consumer<AppState>(builder: (ctx, a, _) {
      final ar = ctx.isAr;
      final inv = a.invite ?? const {};
      final pct = (inv['pct'] as num?) ?? 0.2;
      final cap = ((inv['cap_usd'] as num?) ?? 0).toDouble();
      final monthly = (inv['monthly_cap'] as num?)?.toInt() ?? 5;
      final code = a.inviteCode;
      final share = inviteShareText(code: code, ar: ar, pct: pct, link: DarsConfig.webAppUrl);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ar ? 'ادعُ صديقاً' : 'Invite a friend', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
              child: SelectableText(code, key: const Key('invite-code'), textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 30, letterSpacing: 6, fontWeight: FontWeight.w800, color: AppColors.primary)),
            ),
            const SizedBox(height: 12),
            Text(
              ar
                  ? 'يكتب صديقك الرمز عند إنشاء حسابه، فيحصل على خصم ${pctText(pct)} على درسه الأول${cap > 0 ? ' (حتى ${moneyApprox(cap)})' : ''}. '
                      'وتحصل أنت على المبلغ نفسه في رصيدك بعد أن يُعطى درسه الأول ويُدفع. حتى $monthly أصدقاء مكافأين في الشهر.'
                  : 'Your friend types the code when creating their account and gets ${pctText(pct)} off their first lesson${cap > 0 ? ' (up to ${moneyApprox(cap)})' : ''}. '
                      'You get the same amount in your balance once their first lesson is delivered and paid. Up to $monthly rewarded friends a month.',
              style: const TextStyle(color: AppColors.text2, height: 1.6),
            ),
            if (inv['invited'] != null) ...[
              const SizedBox(height: 8),
              Text(
                ar
                    ? 'أصدقاء استخدموا رمزك: ${inv['invited']} · مكافآت هذا الشهر: ${inv['rewarded_this_month'] ?? 0} من $monthly'
                    : 'Friends who used your code: ${inv['invited']} · rewarded this month: ${inv['rewarded_this_month'] ?? 0} of $monthly',
                key: const Key('invite-counts'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('invite-copy'),
                  onPressed: code.isEmpty
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: share));
                          if (ctx.mounted) toast(ctx, ar ? 'تم نسخ الدعوة' : 'Invite copied');
                        },
                  icon: const Icon(Icons.copy_rounded),
                  label: Text(ar ? 'نسخ' : 'Copy'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('invite-share'),
                  onPressed: code.isEmpty
                      ? null
                      : () => launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(share)}'), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.share_rounded),
                  label: Text(ar ? 'مشاركة' : 'Share'),
                ),
              ),
            ]),
          ]),
        ),
      );
    }),
  );
}

/// Build 107 (15): the line under the name: a parent has no school level (it showed "Parent · Secondary").
String accountRoleLine(BuildContext context, UserRole role, String levelName) => switch (role) {
      UserRole.tutor => context.tr('role_tutor'),
      UserRole.parent => context.tr('role_parent'),
      _ => '${context.tr('role_student')} · $levelName',
    };
