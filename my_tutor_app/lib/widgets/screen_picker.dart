import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n.dart';
import '../theme.dart';

/// Launch fixes (test 1c, 7.5): the Windows app shares a screen or a window chosen here. Without a chosen
/// source the Windows engine refuses at once ("Could not share the screen", no list) — tutors teach from the
/// computer, so this is needed.

/// One screen or window that can be shared.
class ScreenChoice {
  final String id;
  final String name;
  final bool window;
  final Uint8List? thumbnail;
  const ScreenChoice({required this.id, required this.name, required this.window, this.thumbnail});
}

/// The getDisplayMedia() constraints for a chosen screen / window on the Windows app.
Map<String, dynamic> desktopShareConstraints(String sourceId, {double frameRate = 15}) => {
      'video': {
        'deviceId': {'exact': sourceId},
        'mandatory': {'frameRate': frameRate},
      },
      'audio': false,
    };

/// The source chosen first: the first whole screen (what tutors share most), else the first window.
ScreenChoice? defaultScreenChoice(List<ScreenChoice> all) {
  for (final c in all) {
    if (!c.window) return c;
  }
  return all.isEmpty ? null : all.first;
}

/// Opens the picker; returns the chosen source's id, or null (cancelled / nothing to share).
Future<String?> pickScreenSource(BuildContext context, Future<List<ScreenChoice>> Function() load) =>
    showDialog<String>(context: context, builder: (_) => ScreenPickerDialog(load: load));

class ScreenPickerDialog extends StatefulWidget {
  final Future<List<ScreenChoice>> Function() load;
  const ScreenPickerDialog({super.key, required this.load});

  @override
  State<ScreenPickerDialog> createState() => _ScreenPickerDialogState();
}

class _ScreenPickerDialogState extends State<ScreenPickerDialog> {
  List<ScreenChoice>? _all;
  String? _chosen;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.load().then((all) {
      if (!mounted) return;
      setState(() {
        _all = all;
        _chosen = defaultScreenChoice(all)?.id;
      });
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e);
    });
  }

  Widget _tile(ScreenChoice c) {
    final on = c.id == _chosen;
    return InkWell(
      key: Key('screen-${c.id}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _chosen = c.id),
      onDoubleTap: () => Navigator.pop(context, c.id),
      child: Container(
        width: 190,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? AppColors.primary : AppColors.line, width: on ? 2.4 : 1),
          color: on ? AppColors.primarySoft : Colors.white,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: c.thumbnail == null || c.thumbnail!.isEmpty
                  ? Container(color: AppColors.surface, child: Icon(c.window ? Icons.web_asset_rounded : Icons.desktop_windows_rounded, color: AppColors.text3, size: 36))
                  : Image.memory(c.thumbnail!, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
          const SizedBox(height: 6),
          Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final all = _all;
    final screens = [for (final c in all ?? const <ScreenChoice>[]) if (!c.window) c];
    final windows = [for (final c in all ?? const <ScreenChoice>[]) if (c.window) c];
    Widget section(String title, List<ScreenChoice> items) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 8, bottom: 8), child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800))),
          Wrap(spacing: 10, runSpacing: 10, children: [for (final c in items) _tile(c)]),
        ]);
    return AlertDialog(
      title: Text(ar ? 'اختر ما تريد مشاركته' : 'Choose what to share', style: const TextStyle(fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 640,
        child: _error != null || (all != null && all.isEmpty)
            ? Text(ar ? 'لم يُعثر على شاشة أو نافذة للمشاركة.' : 'No screen or window was found to share.', key: const Key('screen-none'))
            : all == null
                ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
                : SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (screens.isNotEmpty) section(ar ? 'الشاشة كاملة' : 'Entire screen', screens),
                      if (windows.isNotEmpty) section(ar ? 'نافذة' : 'A window', windows),
                    ]),
                  ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('cancel'))),
        FilledButton(
          key: const Key('screen-share'),
          onPressed: _chosen == null ? null : () => Navigator.pop(context, _chosen),
          child: Text(ar ? 'مشاركة' : 'Share'),
        ),
      ],
    );
  }
}
