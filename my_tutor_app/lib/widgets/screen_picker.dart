import 'dart:async';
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

/// Test 1d (T2): how often the small pictures are taken again while the picker is open.
const screenPreviewEvery = Duration(seconds: 3);

/// Test 1d (T2): the picture a tile shows: the newest preview taken while the picker is open, else the one
/// that came with the list (Windows gives none there), else null (the grey icon).
Uint8List? screenTilePicture(ScreenChoice c, Map<String, Uint8List> previews) {
  final fresh = previews[c.id];
  if (fresh != null && fresh.isNotEmpty) return fresh;
  final first = c.thumbnail;
  return first != null && first.isNotEmpty ? first : null;
}

/// Test 1d (T2): the picture bytes from the engine's answer (a byte list), or null when it sent nothing usable.
Uint8List? screenPreviewBytes(Object? answer) {
  if (answer is Uint8List) return answer.isEmpty ? null : answer;
  if (answer is List<int>) return answer.isEmpty ? null : Uint8List.fromList(answer);
  return null;
}

/// Opens the picker; returns the chosen source's id, or null (cancelled / nothing to share).
/// [preview] takes a fresh small picture of one source (null when none could be taken).
Future<String?> pickScreenSource(BuildContext context, Future<List<ScreenChoice>> Function() load,
        {Future<Uint8List?> Function(String id)? preview}) =>
    showDialog<String>(context: context, builder: (_) => ScreenPickerDialog(load: load, preview: preview));

class ScreenPickerDialog extends StatefulWidget {
  final Future<List<ScreenChoice>> Function() load;

  /// Test 1d (T2): the Windows engine lists screens and windows without pictures, so every tile was a grey
  /// icon. The picker asks for each source's picture once the list is in, and again every
  /// [previewEvery] while it is open, so two windows with the same name can be told apart.
  final Future<Uint8List?> Function(String id)? preview;
  final Duration previewEvery;
  const ScreenPickerDialog({super.key, required this.load, this.preview, this.previewEvery = screenPreviewEvery});

  @override
  State<ScreenPickerDialog> createState() => _ScreenPickerDialogState();
}

class _ScreenPickerDialogState extends State<ScreenPickerDialog> {
  List<ScreenChoice>? _all;
  String? _chosen;
  Object? _error;
  final Map<String, Uint8List> _previews = {};
  Timer? _previewTimer;
  bool _taking = false;

  @override
  void initState() {
    super.initState();
    widget.load().then((all) {
      if (!mounted) return;
      setState(() {
        _all = all;
        _chosen = defaultScreenChoice(all)?.id;
      });
      if (widget.preview != null && all.isNotEmpty) {
        _takePreviews();
        _previewTimer = Timer.periodic(widget.previewEvery, (_) => _takePreviews());
      }
    }).catchError((Object e) {
      if (mounted) setState(() => _error = e);
    });
  }

  /// One round of pictures, one source after another (a round still running is not started twice). A source
  /// whose picture cannot be taken (a minimised window) keeps its last picture or its icon.
  Future<void> _takePreviews() async {
    final preview = widget.preview;
    final all = _all;
    if (preview == null || all == null || _taking) return;
    _taking = true;
    try {
      for (final c in all) {
        if (!mounted) return;
        Uint8List? pic;
        try {
          pic = await preview(c.id);
        } catch (_) {
          pic = null;
        }
        if (!mounted) return;
        final shot = pic;
        if (shot != null && shot.isNotEmpty) setState(() => _previews[c.id] = shot);
      }
    } finally {
      _taking = false;
    }
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    super.dispose();
  }

  Widget _tile(ScreenChoice c) {
    final on = c.id == _chosen;
    final pic = screenTilePicture(c, _previews);
    return InkWell(
      key: Key('screen-${c.id}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _chosen = c.id),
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
              child: pic == null
                  ? Container(color: AppColors.surface, child: Icon(c.window ? Icons.web_asset_rounded : Icons.desktop_windows_rounded, color: AppColors.text3, size: 36))
                  : Image.memory(
                      pic,
                      key: Key('screen-pic-${c.id}'),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      errorBuilder: (ctx, err, st) => Container(
                          color: AppColors.surface,
                          child: Icon(c.window ? Icons.web_asset_rounded : Icons.desktop_windows_rounded, color: AppColors.text3, size: 36)),
                    ),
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
