import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/reschedule_rules.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'booking_screen.dart' show freeStartsOn;

/// Round I1 (1.4): "Change time" — the same day + free-time picker as booking (the tutor's working hours,
/// booked times hidden, same length). It used to change the day only and keep the old hour.
Future<void> showRescheduleSheet(BuildContext context, Lesson l) async {
  final app = context.read<AppState>();
  final max = await app.loadMaxReschedules();
  if (!context.mounted) return;
  final block = rescheduleBlock(start: l.start, now: DateTime.now(), noticeHours: l.tutor.cancelHours, count: l.rescheduleCount, max: max);
  if (block != RescheduleBlock.none) {
    final ar = context.isAr;
    final why = block == RescheduleBlock.limit
        ? (ar ? 'غيّرت موعد هذا الدرس $max مرات، وهذا هو الحد المسموح. يمكنك إلغاؤه حسب سياسة الإلغاء.' : 'You already moved this lesson $max times, the most allowed. You can still cancel it under the cancellation rules.')
        : (ar
            ? 'يمكن تغيير الموعد حتى ${l.tutor.cancelHours} ساعة قبل بدء الدرس فقط. تواصل مع المدرس إن احتجت.'
            : 'The time can be changed only up to ${l.tutor.cancelHours} hours before the lesson. Message the tutor if you need to.');
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(context.tr('reschedule')),
        content: Text(why),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(ar ? 'حسناً' : 'OK'))],
      ),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ChangeNotifierProvider.value(value: app, child: _RescheduleSheet(lesson: l, movesLeft: max - l.rescheduleCount)),
  );
}

class _RescheduleSheet extends StatefulWidget {
  const _RescheduleSheet({required this.lesson, required this.movesLeft});
  final Lesson lesson;
  final int movesLeft;

  @override
  State<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<_RescheduleSheet> {
  TutorSchedule? _schedule;
  int _day = 0;
  DateTime? _slot;
  bool _saving = false;

  Lesson get _l => widget.lesson;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().scheduleFor(_l.tutor).then((s) {
      if (!mounted) return;
      setState(() {
        _schedule = scheduleWithout(s, _l.start, _l.minutes);
        for (var i = 0; i < 14; i++) {
          if (_timesFor(i).any((t) => !t.taken)) {
            _day = i;
            break;
          }
        }
      });
    });
  }

  DateTime _dayDate(int i) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + i);
  }

  List<({DateTime time, bool taken})> _timesFor(int i) {
    final s = _schedule;
    if (s == null) return const [];
    if (context.read<AppState>().live && s.periods.isEmpty) return const [];
    return [
      for (final x in freeStartsOn(s, _dayDate(i), _l.minutes))
        if (!x.time.isAtSameMomentAs(_l.start)) x, // the lesson's own time is not a "new" time
    ];
  }

  Future<void> _save() async {
    final slot = _slot;
    if (slot == null || _saving) return;
    setState(() => _saving = true);
    final ok = await context.read<AppState>().reschedule(_l, slot);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    const keys = ['day_mon', 'day_tue', 'day_wed', 'day_thu', 'day_fri', 'day_sat', 'day_sun'];
    final times = _timesFor(_day);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('reschedule'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          ar
              ? 'الموعد الحالي: ${dayOf(context, _l.start)} · ${timeOf(context, _l.start)} · ${_l.minutes} دقيقة'
              : 'Now: ${dayOf(context, _l.start)} · ${timeOf(context, _l.start)} · ${_l.minutes} min',
          style: const TextStyle(color: AppColors.text3, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 74,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 14,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final d = _dayDate(i);
              final sel = _day == i;
              final dayOff = _schedule != null && !_timesFor(i).any((x) => !x.taken);
              return InkWell(
                onTap: () => setState(() {
                  _day = i;
                  _slot = null;
                }),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 62,
                  foregroundDecoration: dayOff && !sel ? BoxDecoration(color: Colors.white.withOpacity(0.55), borderRadius: BorderRadius.circular(16)) : null,
                  decoration: BoxDecoration(
                    color: sel ? AppColors.primary : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: sel ? AppColors.primary : AppColors.line),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(i == 0 ? context.tr('today') : context.tr(keys[d.weekday - 1]),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: sel ? Colors.white : AppColors.text3)),
                    Text('${d.day}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: sel ? Colors.white : AppColors.ink)),
                  ]),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        if (_schedule == null)
          const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
        else if (times.where((x) => !x.taken).isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(context.tr('no_times_day'), style: const TextStyle(color: AppColors.text3, fontWeight: FontWeight.w700)),
          )
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            // Busy and outside-hours times are not offered at all.
            for (final x in times.where((x) => !x.taken))
              ChoiceChip(
                label: Text(timeOf(context, x.time)),
                selected: _slot == x.time,
                showCheckmark: false,
                selectedColor: AppColors.primary,
                backgroundColor: Colors.white,
                side: BorderSide(color: _slot == x.time ? AppColors.primary : AppColors.line),
                labelStyle: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, color: _slot == x.time ? Colors.white : AppColors.ink),
                onSelected: (_) => setState(() => _slot = x.time),
              ),
          ]),
        const SizedBox(height: 10),
        Text(context.tr('tz_note'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
        const SizedBox(height: 4),
        Text(
          ar
              ? 'يمكن تغيير الموعد حتى ${_l.tutor.cancelHours} ساعة قبل الدرس · متبقٍ ${widget.movesLeft} من مرات التغيير'
              : 'Changes allowed up to ${_l.tutor.cancelHours} h before the lesson · ${widget.movesLeft} change(s) left',
          style: const TextStyle(color: AppColors.text3, fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _slot == null || _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Text(ar ? 'تأكيد الموعد الجديد' : 'Confirm new time'),
          ),
        ),
      ]),
    );
  }
}
