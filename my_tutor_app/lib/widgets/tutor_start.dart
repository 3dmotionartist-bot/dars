// 20 Dec 2026: "Share my profile" (item 7) and the tutor start checklist (item 8) on the tutor's home.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/mock_data.dart';
import '../l10n.dart';
import '../room/lesson_room_screen.dart';
import '../screens/shared/edit_profile_screen.dart';
import '../screens/tutor/tutor_documents_screen.dart';
import '../screens/tutor/working_hours_screen.dart';
import '../services/tutor_link.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';

/// The checklist's steps, in order: key, Arabic, English.
const tutorStartSteps = [
  ('photo', 'صورة شخصية', 'Profile photo'),
  ('bio', 'نبذة عنك', 'About you'),
  ('subjects', 'المواد والأسعار', 'Subjects and prices'),
  ('documents', 'الوثائق', 'Documents'),
  ('hours', 'ساعات العمل', 'Working hours'),
  ('room', 'جرّب الغرفة', 'Try the room'),
];

/// The progress card: % done and a row for each step still missing (a tap opens that step). Hidden at 100%.
class TutorChecklistCard extends StatefulWidget {
  const TutorChecklistCard({super.key});
  @override
  State<TutorChecklistCard> createState() => _TutorChecklistCardState();
}

class _TutorChecklistCardState extends State<TutorChecklistCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadTutorChecklist();
    });
  }

  Future<void> _open(String step) async {
    final app = context.read<AppState>();
    final Widget page = switch (step) {
      'documents' => const TutorDocumentsScreen(),
      'hours' => const WorkingHoursScreen(),
      'room' => LessonRoomScreen.practiceRoom(ar: context.isAr),
      _ => const EditProfileScreen(),
    };
    if (step == 'room') app.markRoomTried();
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) await app.loadTutorChecklist();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppState>().tutorChecklist;
    if (c == null) return const SizedBox.shrink();
    final pct = (c['pct'] as num?)?.toInt() ?? 0;
    if (pct >= 100) return const SizedBox.shrink();
    final ar = context.isAr;
    final missing = [for (final s in tutorStartSteps) if (c[s.$1] != true) s];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        key: const Key('tutor-checklist'),
        borderColor: AppColors.primary,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(ar ? 'جهّز ملفك للطلاب' : 'Get your profile ready',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            Text('$pct%', key: const Key('tutor-checklist-pct'), style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary, fontSize: 16)),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: pct / 100, minHeight: 8, color: AppColors.primary, backgroundColor: AppColors.primarySoft),
          ),
          const SizedBox(height: 6),
          for (final s in missing)
            ListTile(
              key: Key('checklist-${s.$1}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.radio_button_unchecked_rounded, color: AppColors.text2),
              title: Text(ar ? s.$2 : s.$3, style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _open(s.$1),
            ),
        ]),
      ),
    );
  }
}

/// "Share my profile": the tutor's public link, with WhatsApp, Facebook and Copy.
Future<void> showShareProfileSheet(BuildContext context) {
  final app = context.read<AppState>();
  final ar = context.isAr;
  final me = app.me;
  final link = tutorShareLink(app.myId);
  final text = tutorShareText(
    name: me.name.of(context),
    subjects: [for (final id in me.subjectIds) MockData.subject(id).name.of(context)],
    ar: ar,
    link: link,
  );
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(ar ? 'شارك ملفك' : 'Share my profile', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
            ar
                ? 'من يفتح الرابط يرى اسمك وصورتك وموادك وسعرك وتقييمك، ويحجز معك في درس. لا يظهر رقمك ولا أي وسيلة تواصل.'
                : 'Whoever opens the link sees your name, photo, subjects, price and rating, and books with you in Dars. Your number and contacts never show.',
            style: const TextStyle(color: AppColors.text2, height: 1.6),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
            child: SelectableText(link, key: const Key('share-profile-link'), textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('share-profile-whatsapp'),
            onPressed: () => launchUrl(Uri.parse(whatsappShareUrl(text)), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.chat_rounded),
            label: Text(ar ? 'واتساب' : 'WhatsApp'),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('share-profile-facebook'),
                onPressed: () => launchUrl(Uri.parse(facebookShareUrl(link)), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.facebook_rounded),
                label: const Text('Facebook'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('share-profile-copy'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (ctx.mounted) toast(ctx, ar ? 'تم نسخ الرابط' : 'Link copied');
                },
                icon: const Icon(Icons.copy_rounded),
                label: Text(ar ? 'نسخ' : 'Copy'),
              ),
            ),
          ]),
        ]),
      ),
    ),
  );
}
