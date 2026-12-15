import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config.dart';
import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/platform_caps.dart';
import '../../services/ringer.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../student/tutor_profile_screen.dart';
import '../tutor/my_students_screen.dart';
import '../tutor/tutor_settings_screen.dart';
import 'account_security.dart';
import 'call_setup_screen.dart';
import 'device_check_screen.dart';
import 'edit_profile_screen.dart';
import 'family_screen.dart';
import 'legal_screens.dart';
import 'notifications_screen.dart';
import 'reminder_settings_screen.dart';
import 'wallet_screen.dart';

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
                Pill(isTutor ? context.tr('role_tutor') : '${context.tr(app.role == UserRole.parent ? 'role_parent' : 'role_student')} · ${level.name.of(context)}',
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
          ],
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
        const SizedBox(height: 12),
        AppCard(
          color: AppColors.accentSoft,
          borderColor: AppColors.accentSoft,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.redeem_rounded, color: AppColors.accent, size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text(context.tr('referral'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            ]),
            const SizedBox(height: 4),
            Text(context.tr('referral_b'), style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Expanded(child: Text('dars.app/r/MOH2026', textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w700))),
                TextButton(
                  onPressed: () {
                    Clipboard.setData(const ClipboardData(text: 'https://dars.app/r/MOH2026'));
                    toast(context, context.tr('copied'));
                  },
                  child: Text(context.tr('copy_link')),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _group([
          if (!app.live)
            MenuRow(icon: Icons.swap_horiz_rounded, title: context.tr(isTutor ? 'switch_student' : 'switch_tutor'), onTap: () {
              app.switchRole();
              if (Navigator.canPop(context)) Navigator.popUntil(context, (r) => r.isFirst);
            }),
          MenuRow(icon: Icons.support_agent_rounded, title: context.tr('support'), onTap: () => toast(context, 'wa.me/963000000000', icon: Icons.chat_rounded)),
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
                  subtitle: Text(ar
                      ? 'يُستخدم صوت الدرس فقط ثم يُحذف؛ يجب أن يوافق الطرفان، والمعلّم يراجع قبل الإرسال'
                      : 'Uses the lesson audio only, deleted afterwards; both sides must agree, and the tutor edits before sending'),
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
