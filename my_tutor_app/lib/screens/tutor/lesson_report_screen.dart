import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../l10n.dart';
import '../../room/participation.dart';
import '../../services/ai_draft.dart';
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

  /// For tests: replaces the server call that writes the AI draft.
  final Future<AiDraftResult> Function(String lessonId, String points)? makeDraft;
  const LessonReportScreen({super.key, required this.lesson, this.load, this.makeDraft});

  @override
  State<LessonReportScreen> createState() => _LessonReportScreenState();
}

class _LessonReportScreenState extends State<LessonReportScreen> {
  late final TextEditingController _text = TextEditingController(text: widget.lesson.summary);
  Map<String, dynamic>? _info;
  bool _loading = true;
  bool _sending = false;
  // the AI draft (Gemini)
  final TextEditingController _points = TextEditingController();
  bool _making = false;
  String? _aiError;
  String? _newDraft;
  int? _triesLeft;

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
      _triesLeft = (r?['ai_tries_left'] as num?)?.toInt();
      _loading = false;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _points.dispose();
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

  Future<void> _makeDraft() async {
    setState(() {
      _making = true;
      _aiError = null;
    });
    final make = widget.makeDraft ?? context.read<AppState>().makeAiDraft;
    final r = await make(widget.lesson.id, _points.text.trim());
    if (!mounted) return;
    setState(() {
      _making = false;
      if (r.draft != null) _newDraft = r.draft;
      _aiError = r.error;
      if (r.triesLeft != null) {
        _triesLeft = r.triesLeft;
      } else if (r.error == 'lesson_limit') {
        _triesLeft = 0;
      }
    });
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
    final draft = _newDraft ?? (_info?['ai_draft'] as String?)?.trim() ?? '';
    final noTries = _triesLeft != null && _triesLeft! <= 0;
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
              else ...[
                if (draft.isEmpty)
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
                const SizedBox(height: 8),
                TextField(
                  key: const Key('report-ai-points'),
                  controller: _points,
                  maxLines: 3,
                  minLines: 1,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: ar ? 'نقاط سريعة للمسودة (اختياري)' : 'Quick points for the draft (optional)',
                    hintText: ar ? 'ما درستم، كيف كان الطالب، الواجب…' : 'What you covered, how the student did, homework…',
                  ),
                ),
                Text(
                  ar
                      ? 'تُرسل إلى Google محتويات الدرس فقط (المادة، الملاحظات، الخطة، المشاركة ونقاطك) بعد حذف الأسماء والأرقام والبريد والروابط.'
                      : 'Only the lesson\'s content goes to Google (subject, notes, plan, participation and your points), with names, numbers, e-mails and links taken out.',
                  key: const Key('report-ai-privacy'),
                  style: const TextStyle(color: AppColors.text2, fontSize: 12),
                ),
                if (_aiError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(aiDraftMessage(_aiError!, ar: ar), key: const Key('report-ai-error'), style: const TextStyle(color: AppColors.danger)),
                  ),
                const SizedBox(height: 6),
                Row(children: [
                  if (_triesLeft != null)
                    Expanded(
                      child: Text(
                        ar ? 'المحاولات المتبقية اليوم: $_triesLeft' : 'Tries left today: $_triesLeft',
                        key: const Key('report-ai-tries'),
                        style: const TextStyle(color: AppColors.text2, fontSize: 12),
                      ),
                    )
                  else
                    const Spacer(),
                  OutlinedButton.icon(
                    key: const Key('report-ai-make'),
                    onPressed: _making || noTries ? null : _makeDraft,
                    icon: _making
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.auto_awesome_rounded),
                    label: Text(draft.isEmpty ? (ar ? 'اكتب مسودة' : 'Write a draft') : (ar ? 'مسودة جديدة' : 'New draft')),
                  ),
                ]),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 8),
      ]),
      // Send stays in view however long the page gets (the AI card adds a few rows).
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const Key('report-send'),
            onPressed: _sending || _text.text.trim().isEmpty ? null : _send,
            child: Text(ar ? 'إرسال للطالب' : 'Send to the student'),
          ),
        ),
      ),
    );
  }
}
