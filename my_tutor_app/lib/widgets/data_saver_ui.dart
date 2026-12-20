// 20 Dec 2026, item 9: the data-saver switch (Account and the lesson room) and the data used in the last lesson.
import 'package:flutter/material.dart';

import '../l10n.dart';
import '../services/data_saver.dart';
import '../theme.dart';
import 'common.dart';

/// Picks off / lower video / voice + board only, saved on this device. Returns the new choice (null = closed).
Future<DataSaverMode?> showDataSaverSheet(BuildContext context) async {
  final now = await DataSaver.load();
  if (!context.mounted) return null;
  final ar = context.isAr;
  final picked = await showModalBottomSheet<DataSaverMode>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(ar ? 'توفير البيانات' : 'Data saver', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            ar
                ? 'للإنترنت الضعيف. يُحفظ الاختيار على هذا الجهاز فقط. مع التوفير لا تُحمَّل فيديوهات المحادثة إلا عند الضغط عليها.'
                : 'For weak internet. Saved on this device only. With data saver on, chat videos only load when you tap them.',
            style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.5),
          ),
          for (final m in DataSaverMode.values)
            RadioListTile<DataSaverMode>(
              key: Key('data-saver-${m.name}'),
              contentPadding: EdgeInsets.zero,
              value: m,
              groupValue: now,
              activeColor: AppColors.primary,
              title: Text(DataSaver.label(m, ar)),
              onChanged: (v) => Navigator.pop(ctx, v),
            ),
        ]),
      ),
    ),
  );
  if (picked != null) await DataSaver.set(picked);
  return picked;
}

/// Account: the data-saver row (shows the current choice) and, under it, the data used in the last lesson.
class DataSaverRows extends StatefulWidget {
  const DataSaverRows({super.key});
  @override
  State<DataSaverRows> createState() => _DataSaverRowsState();
}

class _DataSaverRowsState extends State<DataSaverRows> {
  DataSaverMode _mode = DataSaver.mode;
  ({int bytes, int minutes, DateTime at})? _last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final m = await DataSaver.load();
    final l = await DataSaver.lastLesson();
    if (!mounted) return;
    setState(() {
      _mode = m;
      _last = l;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final l = _last;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      MenuRow(
        key: const Key('data-saver'),
        icon: Icons.data_saver_on_rounded,
        title: ar ? 'توفير البيانات' : 'Data saver',
        trailing: DataSaver.label(_mode, ar),
        onTap: () async {
          final m = await showDataSaverSheet(context);
          if (m != null && mounted) setState(() => _mode = m);
        },
      ),
      if (l != null)
        MenuRow(
          key: const Key('last-lesson-data'),
          icon: Icons.network_cell_rounded,
          title: ar ? 'البيانات في آخر درس' : 'Data used in the last lesson',
          trailing: '${dataAmount(l.bytes)} · ${l.minutes} ${ar ? 'د' : 'min'}',
          onTap: () {},
        ),
    ]);
  }
}
