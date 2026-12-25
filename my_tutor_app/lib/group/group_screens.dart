/// Feature 6 (21 Dec 2026): the screens of group lessons (2 to 6 students).
///
/// - Students: [GroupLessonsScreen] lists the group lessons open for booking; [GroupLessonScreen] shows one and
///   books a seat (Dars balance first, the rest by transfer, like a one-to-one lesson).
/// - Tutors: [TutorGroupLessonsScreen] lists their group lessons and publishes new ones ([GroupLessonFormScreen]).
/// - Both: [GroupRoomScreen], the group room (video through the media server, the board and the chat).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/mock_data.dart';
import '../l10n.dart';
import '../room/board_doc.dart';
import '../room/board_view.dart';
import '../screens/shared/chat_logic.dart' show directionOf;
import '../screens/shared/transfer_screens.dart';
import '../screens/student/lessons_screen.dart' show deliverOpensAt, deliverFromText;
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'group_backend.dart';
import 'group_call.dart';
import 'group_logic.dart';

String _dateLine(BuildContext c, DateTime d, int minutes) => '${dayOf(c, d)} · ${timeOf(c, d)} · $minutes ${c.isAr ? 'دقيقة' : 'min'}';

String _subjectOf(BuildContext c, GroupLesson g) {
  final s = g.subjectName(c.isAr);
  if (s.isNotEmpty && s != g.subjectId) return s;
  return g.subjectId.isEmpty ? '—' : MockData.subject(g.subjectId).name.of(c);
}

Future<void> _openRoom(BuildContext context, String groupId) => context.read<AppState>().openGroupRoom(groupId);

// ─────────────────────────────────────────────────────────────── one card

class GroupLessonCard extends StatelessWidget {
  const GroupLessonCard({super.key, required this.g, this.onTap});
  final GroupLesson g;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final ahead = g.status == 'confirmed' || g.goingAhead;
    return AppCard(
      key: Key('group-card-${g.id}'),
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.groups_rounded, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(g.title.isNotEmpty ? g.title : _subjectOf(context, g),
                textDirection: directionOf(g.title.isNotEmpty ? g.title : 'a'),
                // 24 Dec (A.5): keep the title on the app's start side, never against the price
                textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
          ),
          const SizedBox(width: 12),
          Text(money(g.price), style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 4),
        Text('${_subjectOf(context, g)}${g.levelName(ar).isNotEmpty ? ' · ${g.levelName(ar)}' : ''}${g.isTutor ? '' : ' · ${g.tutorName}'}',
            style: const TextStyle(color: AppColors.text2, fontSize: 13)),
        Text(_dateLine(context, g.start, g.minutes), style: const TextStyle(color: AppColors.text2, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, children: [
          Pill(seatsText(g, ar: ar), bg: AppColors.surface, fg: AppColors.text2, icon: Icons.event_seat_rounded),
          Pill(groupStateText(g, ar: ar),
              bg: g.status == 'cancelled' ? AppColors.dangerSoft : (ahead ? AppColors.successSoft : AppColors.accentSoft),
              fg: g.status == 'cancelled' ? AppColors.danger : (ahead ? AppColors.success : const Color(0xFFB7791F))),
          if (g.haveSeat) Pill(ar ? 'لديك مقعد' : 'You have a seat', bg: AppColors.infoSoft, fg: AppColors.info, icon: Icons.check_rounded),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────── students: the list

class GroupLessonsScreen extends StatefulWidget {
  const GroupLessonsScreen({super.key});
  @override
  State<GroupLessonsScreen> createState() => _GroupLessonsScreenState();
}

/// Y.5: how often the open «Group lessons» list loads again by itself.
const groupListReloadEvery = Duration(seconds: 60);

class _GroupLessonsScreenState extends State<GroupLessonsScreen> {
  List<GroupLesson>? _list;
  String? _error;
  String? _subject;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _load();
    // Test round 1 (Y.5, 23 Dec): a group lesson the tutor adds while this list is open shows without pulling down
    _again = Timer.periodic(groupListReloadEvery, (_) {
      if (mounted && _error == null) _load(quiet: true);
    });
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _error = null);
    try {
      final rows = await Backend.I.openGroupLessons(subject: _subject);
      if (mounted) setState(() => _list = [for (final r in rows) GroupLesson(r)]);
    } catch (e) {
      if (mounted && !quiet) setState(() => _error = Backend.errorText(e)); // a quiet reload keeps what is shown
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'الدروس الجماعية' : 'Group lessons')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(
            ar
                ? 'درس واحد مع معلّم لـ2 إلى 6 طلاب، بسعر أقل لكل طالب. إن لم يكتمل الحد الأدنى قبل الموعد يُلغى ويعود المبلغ كاملاً إلى رصيدك.'
                : 'One lesson with a tutor for 2 to 6 students, at a lower price each. If too few book before the check time, it is cancelled and the full amount goes back to your balance.',
            style: const TextStyle(color: AppColors.text2, height: 1.4),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(label: Text(ar ? 'كل المواد' : 'All subjects'), selected: _subject == null, onSelected: (_) {
                  setState(() => _subject = null);
                  _load();
                }),
              ),
              for (final s in MockData.subjects)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(label: Text(s.name.of(context)), selected: _subject == s.id, onSelected: (_) {
                    setState(() => _subject = s.id);
                    _load();
                  }),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          if (_error != null && list == null)
            LoadFailedBanner(retry: _load)
          else if (list == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else if (list.isEmpty)
            EmptyState(
              icon: Icons.groups_outlined,
              title: ar ? 'لا دروس جماعية الآن' : 'No group lessons right now',
              body: ar ? 'عندما ينشر المعلّمون دروساً جماعية تظهر هنا.' : 'When tutors publish group lessons they show here.',
            )
          else
            for (final g in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GroupLessonCard(
                  g: g,
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => GroupLessonScreen(groupId: g.id)));
                    if (mounted) unawaited(_load());
                  },
                ),
              ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────── one group lesson (student and tutor)

class GroupLessonScreen extends StatefulWidget {
  const GroupLessonScreen({super.key, required this.groupId});
  final String groupId;
  @override
  State<GroupLessonScreen> createState() => _GroupLessonScreenState();
}

class _GroupLessonScreenState extends State<GroupLessonScreen> {
  GroupLesson? _g;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Backend.I.groupLesson(widget.groupId);
      if (mounted) setState(() => _g = GroupLesson(r));
    } catch (e) {
      if (mounted) setState(() => _error = Backend.errorText(e));
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    final app = context.read<AppState>();
    try {
      await f();
    } catch (e) {
      app.say(Backend.errorText(e), bad: true);
    }
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final g = _g;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: Text(g == null ? (ar ? 'درس جماعي' : 'Group lesson') : (ar ? 'درس جماعي #${g.number}' : 'Group lesson #${g.number}'))),
      body: g == null
          ? (_error != null
              ? EmptyState(icon: Icons.error_outline, title: loadFailedTitle(ar), body: _error!)
              : const Center(child: CircularProgressIndicator()))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                GroupLessonCard(g: g),
                if (g.notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(child: Text(g.notes, textDirection: directionOf(g.notes), style: const TextStyle(height: 1.4))),
                ],
                if (g.status == 'cancelled' && g.cancelReason.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  AppCard(color: AppColors.dangerSoft, child: Text(g.cancelReason, textDirection: directionOf(g.cancelReason))),
                ],
                const SizedBox(height: 12),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(ar ? 'القواعد' : 'Rules', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text(
                      ar
                          ? '• يحتاج الدرس ${g.minStudents} طلاب مدفوعين على الأقل${g.cutoff != null ? ' قبل ${dayOf(context, g.cutoff!)} ${timeOf(context, g.cutoff!)}' : ''}، وإلا يُلغى ويعود المبلغ كاملاً.\n• إلغاء مقعدك يتبع قواعد الإلغاء نفسها للدرس الفردي.\n• يرى الطلاب الآخرون اسمك الأول فقط.'
                          : '• The lesson needs at least ${g.minStudents} paid students${g.cutoff != null ? ' by ${dayOf(context, g.cutoff!)} ${timeOf(context, g.cutoff!)}' : ''}, or it is cancelled and everyone gets the full amount back.\n• Cancelling your seat follows the same rules as a one-to-one lesson.\n• Other students see only your first name.',
                      style: const TextStyle(color: AppColors.text2, height: 1.5),
                    ),
                  ]),
                ),
                if (g.isTutor) ..._tutorPart(context, g, now) else ..._studentPart(context, g, now),
              ]),
            ),
    );
  }

  List<Widget> _studentPart(BuildContext context, GroupLesson g, DateTime now) {
    final ar = context.isAr;
    final block = bookingBlock(g, now, ar: ar);
    final roomOpen = g.haveSeat && g.mySeat?['status'] == 'confirmed' && groupRoomOpen(g.start, g.end, now);
    return [
      const SizedBox(height: 16),
      if (roomOpen)
        ElevatedButton.icon(
          key: const Key('group-join'),
          onPressed: () => _openRoom(context, g.id),
          icon: const Icon(Icons.videocam_rounded),
          label: Text(ar ? 'دخول الدرس الجماعي' : 'Join the group lesson'),
        )
      else if (block == null)
        ElevatedButton.icon(
          key: const Key('group-book'),
          onPressed: _busy ? null : () => _book(context, g),
          icon: const Icon(Icons.event_seat_rounded),
          label: Text(ar ? 'احجز مقعداً · ${money(g.price)}' : 'Book a seat · ${money(g.price)}'),
        )
      else
        Text(block, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.text2)),
    ];
  }

  Future<void> _book(BuildContext context, GroupLesson g) async {
    final app = context.read<AppState>();
    final ar = context.isAr;
    final choice = await showModalBottomSheet<(bool, String?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PaySheet(price: g.price, balance: app.walletBalance, accounts: app.payTo),
    );
    if (choice == null || !context.mounted) return;
    final (useBalance, method) = choice;
    await _run(() async {
      final r = await Backend.I.bookGroupSeat(g.id, useWallet: useBalance, method: AppState.methodValue(method ?? 'bank'));
      unawaited(app.refresh());
      final due = ((r['amount_due'] as num?) ?? 0).toDouble();
      final pay = r['payment_id'];
      if (due > 0 && pay != null && method != null) {
        final info = await app.transferFor('$pay', method);
        if (info != null && context.mounted) {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => TransferScreen(info: info)));
          return;
        }
      }
      if (context.mounted) toast(context, ar ? 'تم حجز مقعدك' : 'Your seat is booked');
    });
  }

  List<Widget> _tutorPart(BuildContext context, GroupLesson g, DateTime now) {
    final ar = context.isAr;
    final started = !now.isBefore(g.start);
    final roomOpen = g.live && groupRoomOpen(g.start, g.end, now); // night session 24 Dec (2): same rule as the student
    return [
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(ar ? 'الطلاب' : 'Students', style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (g.students.isEmpty) Text(ar ? 'لم يحجز أحد بعد.' : 'Nobody has booked yet.', style: const TextStyle(color: AppColors.text2)),
          for (final s in g.students)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Avatar(name: L('${s['name']}', '${s['name']}'), color: AppColors.primary, size: 32, photo: '${s['photo'] ?? ''}'),
                const SizedBox(width: 8),
                Expanded(child: Text('${s['name']}')),
                Pill(s['status'] == 'pending_payment' ? (ar ? 'ينتظر الدفع' : 'Waiting for payment') : (ar ? 'مدفوع' : 'Paid'),
                    bg: s['status'] == 'pending_payment' ? AppColors.accentSoft : AppColors.successSoft,
                    fg: s['status'] == 'pending_payment' ? const Color(0xFFB7791F) : AppColors.success),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (roomOpen)
          ElevatedButton.icon(
            key: const Key('group-open-room'),
            onPressed: () => _openRoom(context, g.id),
            icon: const Icon(Icons.videocam_rounded),
            label: Text(ar ? 'فتح غرفة الدرس' : 'Open the lesson room'),
          ),
        // Night session 24 Dec (3): what is already done is hidden (older servers send neither field: as before)
        if (started && (g.live || g.status == 'done') && !g.summaryWritten)
          OutlinedButton.icon(
            key: const Key('group-summary'),
            onPressed: _busy ? null : () => _summary(context, g),
            icon: const Icon(Icons.edit_note_rounded),
            label: Text(ar ? 'ملخص للمجموعة' : 'Summary for the group'),
          ),
        // Build 107 (17): from most of the lesson time on, like the server (which also needs a student to have joined)
        if (started && g.live && g.seatsToDeliver != 0 && now.isBefore(deliverOpensAt(g.start, g.minutes)))
          Text(deliverFromText(context, g.start, g.minutes), key: const Key('group-deliver-from'), style: const TextStyle(color: AppColors.text2, fontSize: 12.5)),
        if (started && g.live && g.seatsToDeliver != 0 && !now.isBefore(deliverOpensAt(g.start, g.minutes)))
          OutlinedButton.icon(
            key: const Key('group-delivered'),
            onPressed: _busy ? null : () => _run(() async => Backend.I.markGroupDelivered(g.id)),
            icon: const Icon(Icons.task_alt_rounded),
            label: Text(ar ? 'تم إعطاء الدرس' : 'Mark delivered'),
          ),
        if (!started && g.live)
          OutlinedButton.icon(
            key: const Key('group-cancel'),
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, side: const BorderSide(color: AppColors.danger)),
            onPressed: _busy ? null : () => _cancel(context, g),
            icon: const Icon(Icons.close_rounded),
            label: Text(ar ? 'إلغاء الدرس الجماعي' : 'Cancel the group lesson'),
          ),
      ]),
    ];
  }

  Future<String?> _ask(BuildContext context, {required String title, required String body, required String ok, bool danger = false, int max = 300}) {
    final t = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(body, style: const TextStyle(color: AppColors.text2)),
          const SizedBox(height: 10),
          TextField(controller: t, maxLength: max, maxLines: 4, minLines: 2),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(context.isAr ? 'رجوع' : 'Back')),
          ElevatedButton(
            style: danger ? ElevatedButton.styleFrom(backgroundColor: AppColors.danger) : null,
            onPressed: () => Navigator.pop(d, t.text),
            child: Text(ok),
          ),
        ],
      ),
    );
  }

  Future<void> _cancel(BuildContext context, GroupLesson g) async {
    final ar = context.isAr;
    final why = await _ask(context,
        title: ar ? 'إلغاء الدرس الجماعي؟' : 'Cancel the group lesson?',
        body: ar
            ? 'يُلغى الدرس لكل الطلاب (${g.seatsTaken}) ويعود المبلغ كاملاً إلى رصيد كل منهم، ويُحسب إلغاءً منك. اكتب السبب إن أردت.'
            : 'The lesson is cancelled for every student (${g.seatsTaken}), each gets the full amount back, and it counts as your cancel. Add a reason if you like.',
        ok: ar ? 'إلغاء الدرس' : 'Cancel lesson',
        danger: true);
    if (why == null) return;
    await _run(() => Backend.I.cancelGroupLesson(g.id, why));
  }

  Future<void> _summary(BuildContext context, GroupLesson g) async {
    final ar = context.isAr;
    final text = await _ask(context,
        title: ar ? 'ملخص للمجموعة' : 'Summary for the group',
        body: ar ? 'يصل الملخص نفسه إلى كل طالب في الدرس (وولي أمره).' : 'The same summary goes to every student in the lesson (and their parent).',
        ok: ar ? 'إرسال' : 'Send',
        max: 2000);
    if (text == null || text.trim().isEmpty) return;
    await _run(() => Backend.I.saveGroupSummary(g.id, text.trim()));
  }
}

/// Pay for a seat: the Dars balance first (switch), the rest by transfer.
class _PaySheet extends StatefulWidget {
  const _PaySheet({required this.price, required this.balance, required this.accounts});
  final double price;
  final double balance;
  final Map<String, String> accounts;
  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  bool _use = true;
  String? _method;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final fromBalance = _use ? (widget.balance.clamp(0, widget.price)).toDouble() : 0.0;
    final due = widget.price - fromBalance;
    final methods = transferMethodKeys.where((k) => (widget.accounts[k] ?? '').isNotEmpty).toList();
    // 24 Dec (B.3): no transfer account set up = no way to pay the rest, so no seat is booked
    final canPay = due <= 0 || _method != null;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ar ? 'حجز مقعد' : 'Book a seat', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 8),
            Text('${ar ? 'السعر' : 'Price'}: ${money(widget.price)}'),
            if (widget.balance > 0)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _use,
                onChanged: (v) => setState(() => _use = v),
                title: Text(ar ? 'استخدم رصيدي (${money(widget.balance)})' : 'Use my balance (${money(widget.balance)})'),
              ),
            if (due > 0) ...[
              Text('${ar ? 'المتبقي بالتحويل' : 'Left to pay by transfer'}: ${money(due)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (methods.isEmpty)
                Text(ar ? 'الدفع بالتحويل غير متاح حالياً، فلا يمكن حجز المقعد الآن.' : 'Payment by transfer is not available right now, so the seat cannot be booked yet.',
                    key: const Key('group-pay-unavailable'), style: const TextStyle(color: AppColors.text2))
              else
                TransferMethodTiles(accounts: widget.accounts, selected: _method, onSelect: (k) => setState(() => _method = k)),
            ],
            const SizedBox(height: 12),
            ElevatedButton(
              key: const Key('group-pay'),
              onPressed: canPay ? () => Navigator.pop(context, (_use, _method)) : null,
              child: Text(due > 0 ? (ar ? 'احجز وادفع' : 'Book and pay') : (ar ? 'احجز من رصيدي' : 'Book from my balance')),
            ),
          ]),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────── tutors: list and new

class TutorGroupLessonsScreen extends StatefulWidget {
  const TutorGroupLessonsScreen({super.key});
  @override
  State<TutorGroupLessonsScreen> createState() => _TutorGroupLessonsScreenState();
}

class _TutorGroupLessonsScreenState extends State<TutorGroupLessonsScreen> {
  List<GroupLesson>? _list;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await Backend.I.myGroupLessons();
      if (mounted) setState(() => _list = [for (final r in rows) GroupLesson(r)]);
    } catch (e) {
      if (mounted) setState(() => _error = Backend.errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'دروسي الجماعية' : 'My group lessons')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('group-new'),
        onPressed: () async {
          final made = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const GroupLessonFormScreen()));
          if (made == true) unawaited(_load());
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(ar ? 'درس جماعي جديد' : 'New group lesson'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          if (_error != null && list == null)
            LoadFailedBanner(retry: _load)
          else if (list == null)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else if (list.isEmpty)
            EmptyState(
              icon: Icons.groups_outlined,
              title: ar ? 'لا دروس جماعية بعد' : 'No group lessons yet',
              body: ar
                  ? 'انشر درساً لـ2 إلى 6 طلاب بسعر لكل طالب. يظهر للطلاب حتى موعد التحقق.'
                  : 'Publish a lesson for 2 to 6 students at a price per student. Students see it until the check time.',
            )
          else
            for (final g in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GroupLessonCard(
                  g: g,
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => GroupLessonScreen(groupId: g.id)));
                    if (mounted) unawaited(_load());
                  },
                ),
              ),
        ]),
      ),
    );
  }
}

class GroupLessonFormScreen extends StatefulWidget {
  const GroupLessonFormScreen({super.key});
  @override
  State<GroupLessonFormScreen> createState() => _GroupLessonFormScreenState();
}

class _GroupLessonFormScreenState extends State<GroupLessonFormScreen> {
  String? _subject;
  String? _level; // 24 Dec (A.6): optional; empty = any study level may book
  DateTime? _day;
  TimeOfDay? _time;
  int _minutes = 60;
  int _capacity = 6;
  int _min = 2;
  final _price = TextEditingController();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  ({int lo, int hi, int cutoff}) _lim = (lo: 2, hi: 6, cutoff: 6);
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    final subs = app.me.subjectIds;
    _subject = subs.isEmpty ? null : subs.first;
    // A suggestion: 60% of the tutor's one-hour price per student (the tutor changes it).
    final hour = app.me.pricePerHour.toDouble();
    if (hour > 0) _price.text = _typed(hour * 0.6);
    if (app.live) {
      Backend.I.groupLimits().then((l) {
        if (mounted) {
          setState(() {
            _lim = l;
            _capacity = _capacity.clamp(l.lo, l.hi);
            _min = _min.clamp(l.lo, _capacity);
          });
        }
      }).catchError((_) {});
    }
  }

  String _typed(double usdAmount) => Money.syp ? '${(sypOf(usdAmount) / 100).round() * 100}' : usdAmount.toStringAsFixed(0);

  DateTime? get _start => _day == null || _time == null ? null : DateTime(_day!.year, _day!.month, _day!.day, _time!.hour, _time!.minute);

  Future<void> _save() async {
    final app = context.read<AppState>();
    final ar = context.isAr;
    final typed = double.tryParse(_price.text.replaceAll(',', '').trim()) ?? 0;
    final price = toUsd(typed);
    final p = groupFormProblem(
        subjectId: _subject,
        start: _start,
        minutes: _minutes,
        capacity: _capacity,
        minStudents: _min,
        price: price,
        now: DateTime.now(),
        ar: ar,
        lo: _lim.lo,
        hi: _lim.hi,
        cutoffHours: _lim.cutoff);
    setState(() => _problem = p);
    if (p != null || _busy) return;
    setState(() => _busy = true);
    try {
      await Backend.I.createGroupLesson(
          subject: _subject!, start: _start!, minutes: _minutes, capacity: _capacity, minStudents: _min, price: price, level: _level, title: _title.text, notes: _notes.text);
      if (mounted) {
        toast(context, ar ? 'نُشر الدرس الجماعي' : 'Group lesson published');
        Navigator.pop(context, true);
      }
      unawaited(app.refresh());
    } catch (e) {
      if (mounted) setState(() => _problem = Backend.errorText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final app = context.watch<AppState>();
    final start = _start;
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)));
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'درس جماعي جديد' : 'New group lesson')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        label(ar ? 'المادة' : 'Subject'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final id in app.me.subjectIds)
            ChoiceChip(label: Text(MockData.subject(id).name.of(context)), selected: _subject == id, onSelected: (_) => setState(() => _subject = id)),
        ]),
        label(ar ? 'المرحلة الدراسية (اختياري)' : 'Study level (optional)'),
        Wrap(key: const Key('group-level'), spacing: 6, runSpacing: 6, children: [
          ChoiceChip(label: Text(ar ? 'كل المراحل' : 'Any level'), selected: _level == null, onSelected: (_) => setState(() => _level = null)),
          for (final lv in MockData.levels)
            ChoiceChip(label: Text(lv.name.of(context)), selected: _level == lv.id, onSelected: (_) => setState(() => _level = lv.id)),
        ]),
        label(ar ? 'الموعد' : 'Time'),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('group-day'),
              onPressed: () async {
                final now = DateTime.now();
                final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 60)), initialDate: _day ?? now.add(const Duration(days: 1)));
                if (d != null) setState(() => _day = d);
              },
              icon: const Icon(Icons.calendar_month_rounded),
              label: Text(_day == null ? (ar ? 'اليوم' : 'Day') : dayOf(context, _day!)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('group-time'),
              onPressed: () async {
                final t = await showTimePicker(context: context, initialTime: _time ?? const TimeOfDay(hour: 17, minute: 0));
                if (t != null) setState(() => _time = t);
              },
              icon: const Icon(Icons.schedule_rounded),
              label: Text(start == null ? (ar ? 'الساعة' : 'Hour') : timeOf(context, start)),
            ),
          ),
        ]),
        if (start != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              ar
                  ? 'موعد التحقق: ${dayOf(context, start.subtract(Duration(hours: _lim.cutoff)))} ${timeOf(context, start.subtract(Duration(hours: _lim.cutoff)))}. إن قلّ الطلاب المدفوعون عن $_min يُلغى الدرس ويُعاد المبلغ للجميع.'
                  : 'Check time: ${dayOf(context, start.subtract(Duration(hours: _lim.cutoff)))} ${timeOf(context, start.subtract(Duration(hours: _lim.cutoff)))}. With fewer than $_min paid students then, the lesson is cancelled and everyone is refunded.',
              style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.4),
            ),
          ),
        label(ar ? 'المدة' : 'Length'),
        Wrap(spacing: 6, children: [
          for (final m in const [45, 60, 90, 120])
            ChoiceChip(label: Text('$m ${ar ? 'دقيقة' : 'min'}'), selected: _minutes == m, onSelected: (_) => setState(() => _minutes = m)),
        ]),
        label(ar ? 'عدد المقاعد' : 'Seats'),
        Wrap(spacing: 6, children: [
          for (var n = _lim.lo; n <= _lim.hi; n++)
            ChoiceChip(
              label: Text('$n'),
              selected: _capacity == n,
              onSelected: (_) => setState(() {
                _capacity = n;
                if (_min > n) _min = n;
              }),
            ),
        ]),
        label(ar ? 'أقل عدد طلاب ليُقام الدرس' : 'Fewest students for the lesson to go ahead'),
        Wrap(spacing: 6, children: [
          for (var n = _lim.lo; n <= _capacity; n++) ChoiceChip(label: Text('$n'), selected: _min == n, onSelected: (_) => setState(() => _min = n)),
        ]),
        label(ar ? 'السعر لكل طالب (${Money.syp ? 'ل.س' : '\$'})' : 'Price per student (${Money.syp ? 'SYP' : '\$'})'),
        TextField(key: const Key('group-price'), controller: _price, keyboardType: TextInputType.number),
        label(ar ? 'عنوان (اختياري)' : 'Title (optional)'),
        TextField(controller: _title, maxLength: 80),
        label(ar ? 'ملاحظة للطلاب (اختياري)' : 'Note for students (optional)'),
        TextField(controller: _notes, maxLength: 500, maxLines: 3, minLines: 2),
        if (_problem != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(_problem!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700))),
        const SizedBox(height: 16),
        ElevatedButton(
          key: const Key('group-publish'),
          onPressed: _busy ? null : _save,
          child: Text(ar ? 'نشر الدرس' : 'Publish'),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────── the group room

class GroupRoomScreen extends StatefulWidget {
  const GroupRoomScreen({super.key, required this.groupId});
  final String groupId;
  @override
  State<GroupRoomScreen> createState() => _GroupRoomScreenState();
}

class _GroupRoomScreenState extends State<GroupRoomScreen> {
  final _b = Backend.I;
  Map<String, dynamic>? _info;
  String? _error;
  GroupCall? _call;
  LiveChannel? _ch;
  Timer? _beat;
  int _tab = 0; // 0 video, 1 board, 2 chat
  final _doc = BoardDoc();
  BoardTool _tool = BoardTool.pen;
  int _color = 0xFF1B1F3B;
  List<Map<String, dynamic>> _msgs = [];
  int _unread = 0;
  final _text = TextEditingController();
  bool _sending = false;

  String get _me => _b.uid ?? '';
  bool get _tutor => _info?['tutor_id'] == _me;
  Map<String, String> get _names => {
        for (final m in (_info?['members'] is List ? _info!['members'] as List : const []))
          if (m is Map) '${m['id']}': '${m['name']}',
      };

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final info = await _b.groupRoomInfo(widget.groupId);
      if (!mounted) return;
      setState(() => _info = info);
    } catch (e) {
      if (mounted) setState(() => _error = Backend.errorText(e));
      return;
    }
    unawaited(_b.logGroupAttendance(widget.groupId, 'join').catchError((_) {}));
    _beat = Timer.periodic(AppState.attendanceBeat, (_) => unawaited(_b.logGroupAttendance(widget.groupId, 'here').catchError((_) {})));
    try {
      _msgs = mergeGroupMessages(const [], await _b.groupMessages(widget.groupId));
    } catch (_) {}
    final ch = _b.groupRoomChannel(widget.groupId);
    _ch = ch;
    ch
        .onBroadcast(event: 'chat', callback: (m) => _onChat(_body(m)))
        .onBroadcast(event: 'board', callback: (m) => _onBoard(_body(m)))
        .onBroadcast(event: 'board-hello', callback: (m) => _onBoardHello())
        .onBroadcast(event: 'call', callback: (m) => _call?.peersChanged())
        .subscribe((s, _) {
      if (s.name == 'subscribed') {
        unawaited(ch.sendBroadcastMessage(event: 'board-hello', payload: {'by': _me}));
      }
    });
    final call = GroupCall(groupId: widget.groupId, me: _me, onChange: () {
      if (mounted) setState(() {});
    });
    _call = call;
    await call.start();
    if (call.state == GroupCallState.live) unawaited(ch.sendBroadcastMessage(event: 'call', payload: {'joined': _me}));
    if (mounted) setState(() {});
  }

  static Map<String, dynamic> _body(Map<String, dynamic> m) {
    final inner = m['payload'];
    return inner is Map ? Map<String, dynamic>.from(inner) : m;
  }

  void _onChat(Map<String, dynamic> m) {
    if (!mounted) return;
    setState(() {
      _msgs = mergeGroupMessages(_msgs, [m]);
      if (_tab != 2 && m['sender_id'] != _me) _unread++;
    });
  }

  void _onBoard(Map<String, dynamic> m) {
    final ops = m['ops'];
    if (ops is! List) return;
    var changed = false;
    for (final o in ops) {
      if (o is Map && _doc.apply(Map<String, dynamic>.from(o))) changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  /// Someone joined late: the tutor sends them everything on the board.
  void _onBoardHello() {
    if (!_tutor) return;
    for (final chunk in opChunks(_doc.snapshot())) {
      unawaited(_ch?.sendBroadcastMessage(event: 'board', payload: {'ops': chunk}));
    }
  }

  void _sendOps(List<Map<String, dynamic>> ops) {
    for (final chunk in opChunks(ops)) {
      unawaited(_ch?.sendBroadcastMessage(event: 'board', payload: {'ops': chunk}));
    }
    setState(() {});
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final row = await _b.sendGroupMessage(widget.groupId, t);
      _text.clear();
      _onChat(row);
      unawaited(_ch?.sendBroadcastMessage(event: 'chat', payload: row));
    } catch (e) {
      if (mounted) toast(context, Backend.errorText(e), icon: Icons.error_outline);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  void dispose() {
    _beat?.cancel();
    unawaited(_b.logGroupAttendance(widget.groupId, 'leave').catchError((_) {}));
    unawaited(_call?.close());
    final ch = _ch;
    if (ch != null) {
      unawaited(ch.sendBroadcastMessage(event: 'call', payload: {'left': _me}).then((_) => _b.closeChannel(ch)).catchError((_) {}));
    }
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final wide = MediaQuery.of(context).size.width >= 900;
    if (_info == null) {
      return Scaffold(
        appBar: AppBar(title: Text(ar ? 'الدرس الجماعي' : 'Group lesson')),
        body: _error != null ? EmptyState(icon: Icons.error_outline, title: loadFailedTitle(ar), body: _error!) : const Center(child: CircularProgressIndicator()),
      );
    }
    final g = GroupLesson(_info!);
    final title = g.title.isNotEmpty ? g.title : _subjectOf(context, g);
    final body = wide
        ? Row(children: [
            Expanded(flex: 3, child: Column(children: [SizedBox(height: 260, child: _videoGrid(context, wide: true)), const Divider(height: 1), Expanded(child: _board(context))])),
            const VerticalDivider(width: 1),
            SizedBox(width: 340, child: _chat(context)),
          ])
        : IndexedStack(index: _tab, children: [_videoGrid(context, wide: false), _board(context), _chat(context)]);
    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const Key('group-mic'),
            tooltip: ar ? 'الميكروفون' : 'Microphone',
            onPressed: _call == null ? null : () => _call!.toggleMic(),
            icon: Icon((_call?.micOn ?? true) ? Icons.mic_rounded : Icons.mic_off_rounded),
          ),
          IconButton(
            key: const Key('group-cam'),
            tooltip: ar ? 'الكاميرا' : 'Camera',
            onPressed: _call == null ? null : () => _call!.toggleCam(),
            icon: Icon((_call?.camOn ?? true) ? Icons.videocam_rounded : Icons.videocam_off_rounded),
          ),
          IconButton(
            key: const Key('group-leave'),
            tooltip: ar ? 'خروج' : 'Leave',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.call_end_rounded, color: AppColors.danger),
          ),
        ],
      ),
      body: SafeArea(child: body),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() {
                _tab = i;
                if (i == 2) _unread = 0;
              }),
              destinations: [
                NavigationDestination(icon: const Icon(Icons.videocam_outlined), label: ar ? 'الفيديو' : 'Video'),
                NavigationDestination(icon: const Icon(Icons.draw_outlined), label: ar ? 'السبورة' : 'Board'),
                NavigationDestination(
                  icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.chat_bubble_outline_rounded)),
                  label: ar ? 'المحادثة' : 'Chat',
                ),
              ],
            ),
    );
  }

  Widget _videoGrid(BuildContext context, {required bool wide}) {
    final ar = context.isAr;
    final call = _call;
    if (call == null || call.state == GroupCallState.starting) return const Center(child: CircularProgressIndicator());
    if (call.state == GroupCallState.notSetUp || call.state == GroupCallState.failed) {
      return EmptyState(
        icon: Icons.videocam_off_outlined,
        title: call.state == GroupCallState.notSetUp ? (ar ? 'الفيديو الجماعي غير مفعّل بعد' : 'Group video is not set up yet') : (ar ? 'تعذّر الاتصال بالفيديو' : 'Video could not connect'),
        body: ar ? 'السبورة والمحادثة تعملان. يمكنكم المتابعة بهما.' : 'The board and the chat work. You can carry on with them.',
      );
    }
    final names = _names;
    final tiles = <Widget>[
      _tile(call.localRenderer, ar ? 'أنت' : 'You', mirror: true, on: call.camOn),
      for (final t in call.tiles.values) _tile(t.renderer, names[t.userId] ?? '—', on: t.hasVideo, audio: t.audio),
    ];
    final cols = gridColumns(tiles.length, wide: wide);
    return GridView.count(
      crossAxisCount: cols,
      padding: const EdgeInsets.all(6),
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      childAspectRatio: 4 / 3,
      children: tiles,
    );
  }

  Widget _tile(RTCVideoRenderer r, String name, {bool mirror = false, bool on = true, RTCVideoRenderer? audio}) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(fit: StackFit.expand, children: [
          Container(color: const Color(0xFF1B1F3B)),
          if (audio != null) Positioned(left: 0, top: 0, width: 1, height: 1, child: RTCVideoView(audio)),
          if (on) RTCVideoView(r, mirror: mirror, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
          else const Center(child: Icon(Icons.person_rounded, color: Colors.white54, size: 48)),
          PositionedDirectional(
            start: 6,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
              child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          ),
        ]),
      );

  Widget _board(BuildContext context) {
    final ar = context.isAr;
    const colors = [0xFF1B1F3B, 0xFFE53935, 0xFF2F6BFF, 0xFF22B573];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (t, icon) in const [(BoardTool.pen, Icons.edit_rounded), (BoardTool.highlight, Icons.border_color_rounded), (BoardTool.eraser, Icons.auto_fix_normal_rounded), (BoardTool.hand, Icons.pan_tool_rounded)])
              IconButton(
                isSelected: _tool == t,
                onPressed: () => setState(() => _tool = t),
                icon: Icon(icon, color: _tool == t ? AppColors.primary : AppColors.text2),
              ),
            const SizedBox(width: 6),
            for (final c in colors)
              GestureDetector(
                onTap: () => setState(() => _color = c),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: _color == c ? AppColors.ink : Colors.transparent, width: 2)),
                ),
              ),
            if (_tutor)
              TextButton.icon(
                key: const Key('group-board-clear'),
                onPressed: () {
                  final op = _doc.clearOp('p1');
                  _doc.apply(op);
                  _sendOps([op]);
                },
                icon: const Icon(Icons.delete_sweep_rounded),
                label: Text(ar ? 'مسح' : 'Clear'),
              ),
          ]),
        ),
      ),
      Expanded(
        child: Container(
          color: Colors.white,
          child: BoardPageView(
            doc: _doc,
            page: 'p1',
            paper: Paper.blank,
            tool: _tool,
            color: _color,
            width: _tool == BoardTool.highlight ? 14 : 3,
            me: _me,
            onOps: _sendOps,
            onTextAt: (_) {},
            imageUrl: (_) => null,
          ),
        ),
      ),
    ]);
  }

  Widget _chat(BuildContext context) {
    final ar = context.isAr;
    final names = _names;
    return Column(children: [
      Expanded(
        child: _msgs.isEmpty
            ? Center(child: Text(ar ? 'لا رسائل بعد' : 'No messages yet', style: const TextStyle(color: AppColors.text3)))
            : ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(10),
                itemCount: _msgs.length,
                itemBuilder: (_, i) {
                  final m = _msgs[_msgs.length - 1 - i];
                  final mine = m['sender_id'] == _me;
                  final body = '${m['body'] ?? ''}';
                  return Align(
                    alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.all(10),
                      constraints: const BoxConstraints(maxWidth: 280),
                      decoration: BoxDecoration(color: mine ? AppColors.primarySoft : AppColors.surface, borderRadius: BorderRadius.circular(12)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (!mine) Text(names['${m['sender_id']}'] ?? '—', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: AppColors.text2)),
                        Text(body, textDirection: directionOf(body)),
                      ]),
                    ),
                  );
                },
              ),
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const Key('group-chat-text'),
              controller: _text,
              maxLength: 1000,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(hintText: ar ? 'اكتب رسالة للمجموعة' : 'Write to the group', counterText: ''),
              onSubmitted: (_) => _send(),
            ),
          ),
          IconButton(key: const Key('group-chat-send'), onPressed: _sending ? null : _send, icon: const Icon(Icons.send_rounded, color: AppColors.primary)),
        ]),
      ),
    ]);
  }
}
