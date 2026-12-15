import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../room/participation.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// Batch 10 (14.5 + 14.6): the tutor writes the lesson report here.
/// The summary goes to the student and parent; the participation numbers and the
/// AI draft (only when switched on and both sides agreed) are shown to the tutor only,
/// and nothing is sent until the tutor presses Send.
class LessonReportScreen extends StatefulWidget {
  final Lesson lesson;

  /// For tests: replaces the server call that reads the lesson's report info.
  final Future<Map<String, dynamic>?> Function(String lessonId)? load;
  const LessonReportScreen({super.key, required this.lesson, this.load});

  @override
  State<LessonReportScreen> createState() => _LessonReportScreenState();
}

class _LessonReportScreenState extends State<LessonReportScreen> {
  late final TextEditingController _text = TextEditingController(text: widget.lesson.summary);
  Map<String, dynamic>? _info;
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final load = widget.load ?? context.read<AppState>().lessonReportInfo;
    final r = await load(widget.lesson.id);
    if (!mounted) return;
    setState(() {
      _info = r;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Adds [line] at the end of the summary, on its own line.
  void _add(String line) {
    final t = _text.text.trimRight();
    final next = t.isEmpty ? line : '$t\n$line';
    _text.text = next.length > 2000 ? next.substring(0, 2000) : next;
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    setState(() {});
  }

  Future<void> _send() async {
    if (_text.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final ok = await context.read<AppState>().saveLessonSummary(widget.lesson, _text.text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final meter = _info == null ? null : ParticipationMeter.fromTotals(_info!['participation']);
    final aiOn = _info?['ai_enabled'] == true;
    final bothOk = _info?['ai_both_ok'] == true;
    final draft = (_info?['ai_draft'] as String?)?.trim() ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'تقرير الدرس' : 'Lesson report')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.lesson.studentName.of(context), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        Text('${widget.lesson.subject.of(context)} · ${dayOf(context, widget.lesson.start)} ${timeOf(context, widget.lesson.start)}',
            style: const TextStyle(color: AppColors.text2)),
        const SizedBox(height: 14),
        TextField(
          key: const Key('report-text'),
          controller: _text,
          maxLines: 8,
          maxLength: 2000,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: ar ? 'ملخص الدرس (يصل للطالب وولي الأمر)' : 'Lesson summary (goes to the student and parent)',
            hintText: ar ? 'ماذا درستم؟ ما الواجب؟ ما الخطوة القادمة؟' : 'What did you cover? Homework? Next step?',
            alignLabelWithHint: true,
          ),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
        // 14.6: participation, from the room meter (tutor only).
        if (meter != null && !meter.isEmpty) ...[
          const SizedBox(height: 8),
          AppCard(
            key: const Key('report-participation'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ar ? 'مشاركة الطالب (تراها أنت فقط)' : 'Student participation (only you see this)', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(meter.line(ar: ar), key: const Key('report-participation-line')),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  key: const Key('report-add-participation'),
                  onPressed: () => _add(meter.line(ar: ar)),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(ar ? 'أضف إلى الملخص' : 'Add to the summary'),
                ),
              ),
            ]),
          ),
        ],
        // 14.5: the AI draft, only when the switch is on.
        if (aiOn) ...[
          const SizedBox(height: 8),
          AppCard(
            key: const Key('report-ai'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ar ? 'مسودة الذكاء الاصطناعي' : 'AI draft', style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              if (!bothOk)
                Text(
                  ar ? 'تحتاج المسودة موافقة الطرفين من إعدادات الإشعارات في الحساب.' : 'The draft needs both sides to agree, in the account\'s notification settings.',
                  key: const Key('report-ai-needs-ok'),
                  style: const TextStyle(color: AppColors.text2),
                )
              else if (draft.isEmpty)
                Text(ar ? 'لا توجد مسودة لهذا الدرس بعد.' : 'No draft for this lesson yet.', style: const TextStyle(color: AppColors.text2))
              else ...[
                Text(draft, key: const Key('report-ai-draft')),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    key: const Key('report-use-draft'),
                    onPressed: () => _add(draft),
                    icon: const Icon(Icons.edit_note_rounded),
                    label: Text(ar ? 'استخدم المسودة ثم عدّلها' : 'Use the draft, then edit it'),
                  ),
                ),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('report-send'),
          onPressed: _sending || _text.text.trim().isEmpty ? null : _send,
          child: Text(ar ? 'إرسال للطالب' : 'Send to the student'),
        ),
      ]),
    );
  }
}
