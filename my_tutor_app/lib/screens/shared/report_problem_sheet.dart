// 20 Dec 2026, item 10: "Report a problem" from Account and from the lesson room.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../l10n.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// Wraps the whole app (main.dart), so a report can carry a picture of the screen behind the sheet.
final problemShotKey = GlobalKey();

/// A PNG of the screen as it is now (null on failure). Password boxes show dots, as on screen.
Future<Uint8List?> captureScreen({double ratio = 1.0}) async {
  try {
    final b = problemShotKey.currentContext?.findRenderObject();
    if (b is! RenderRepaintBoundary) return null;
    final img = await b.toImage(pixelRatio: ratio);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// [place] is 'account' or 'lesson_room'. The screenshot is taken first, so it shows the screen, not this sheet.
Future<void> showReportProblem(BuildContext context, {String place = 'account', String? lessonId}) async {
  final shot = await captureScreen();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReportProblemSheet(place: place, lessonId: lessonId, shot: shot),
  );
}

class _ReportProblemSheet extends StatefulWidget {
  final String place;
  final String? lessonId;
  final Uint8List? shot;
  const _ReportProblemSheet({required this.place, this.lessonId, this.shot});
  @override
  State<_ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends State<_ReportProblemSheet> {
  final _text = TextEditingController();
  late bool _withShot = widget.shot != null;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final ar = context.isAr;
    if (_text.text.trim().isEmpty) {
      toast(context, ar ? 'اكتب سطراً عن المشكلة' : 'Write a line about the problem', icon: Icons.info_outline);
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<AppState>().reportProblem(
            body: _text.text,
            place: widget.place,
            screenshot: _withShot ? widget.shot : null,
            lessonId: widget.lessonId,
          );
      if (!mounted) return;
      Navigator.pop(context);
      toast(context, ar ? 'وصل البلاغ إلى فريق درس، شكراً لك' : 'The Dars team got your report, thank you');
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, ar ? 'تعذّر الإرسال، تحقق من الإنترنت وحاول مجدداً' : 'Could not send. Check your internet and try again', icon: Icons.error_outline);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ar ? 'الإبلاغ عن مشكلة' : 'Report a problem', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(
              key: const Key('problem-text'),
              controller: _text,
              autofocus: true,
              maxLength: 500,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(hintText: ar ? 'ماذا حدث؟' : 'What happened?'),
            ),
            if (widget.shot != null)
              CheckboxListTile(
                key: const Key('problem-shot'),
                contentPadding: EdgeInsets.zero,
                value: _withShot,
                onChanged: _busy ? null : (v) => setState(() => _withShot = v ?? false),
                title: Text(ar ? 'أرفق صورة للشاشة' : 'Add a screenshot'),
                secondary: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(widget.shot!, width: 44, height: 64, fit: BoxFit.cover, gaplessPlayback: true),
                ),
              ),
            Text(
              ar
                  ? 'نرسل معه رقم النسخة ونوع الجهاز والشبكة وآخر خطأ ظهر في التطبيق. لا نرسل كلمات المرور ولا بيانات الدخول.'
                  : 'We add the app build, the device, the network type and the last error the app saw. Never passwords or sign-in details.',
              style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.5),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('problem-send'),
              onPressed: _busy ? null : _send,
              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : const Icon(Icons.send_rounded),
              label: Text(ar ? 'إرسال' : 'Send'),
            ),
          ]),
        ),
      ),
    );
  }
}
