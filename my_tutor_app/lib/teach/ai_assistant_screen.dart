import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/mock_data.dart';
import '../l10n.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart' show toast, MaxWidth;
import 'ai_assistant.dart';
import 'teach_logic.dart';
import 'teach_screens.dart';

// Feature 8 (22 Dec 2026): the tutor's AI assistant panel (Teaching tools). Tutors only: the screen is reached
// from the tutor's Teaching tools, and the server refuses anyone it hasn't switched on for.

bool _live(BuildContext c) {
  try {
    return c.read<AppState>().live;
  } on ProviderNotFoundException {
    return false;
  }
}

/// Opens the panel. True when the tutor saved a plan or a game from it (the list reloads).
Future<bool> openAiAssistant(BuildContext context, {required AiAssistInfo info, String kind = 'quiz'}) async =>
    await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => AiAssistantScreen(info: info, initialKind: kind))) == true;

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key, required this.info, this.initialKind = 'quiz', this.run});
  final AiAssistInfo info;
  final String initialKind;
  /// Tests only: answers in place of the server (null = the server when live, the demo draft otherwise).
  final Future<AiAssistResult> Function(AiAsk ask, bool ar)? run;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  late String _kind = aiKinds.contains(widget.initialKind) ? widget.initialKind : 'quiz';
  String? _subject;
  int? _grade;
  final _topic = TextEditingController();
  final _notes = TextEditingController();
  int _minutes = 60;
  int _count = 8;
  final Set<String> _types = {'mc', 'tf'};
  late int _left = widget.info.triesLeft;
  bool _busy = false;
  bool _saved = false;

  /// Build 107 (2): why the last try gave no draft, shown under the button with Try again (a toast went unseen).
  String? _error;

  // homework / explanation: the draft to edit and copy
  AiAssistResult? _text;
  final _outTitle = TextEditingController();
  final _outBody = TextEditingController();

  @override
  void dispose() {
    for (final c in [_topic, _notes, _outTitle, _outBody]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _go() async {
    final ar = context.isAr;
    final ask = AiAsk(
      kind: _kind,
      topic: _topic.text,
      subject: _subject == null ? '' : (ar ? MockData.subject(_subject!).name.ar : MockData.subject(_subject!).name.en),
      grade: _grade,
      notes: _notes.text,
      minutes: _minutes,
      count: _count,
      types: [for (final t in QType.values) if (_types.contains(t.name)) t.name],
    );
    final problem = ask.problem(ar: ar);
    if (problem != null) {
      toast(context, problem, icon: Icons.error_outline);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final live = _live(context);
    final r = widget.run != null ? await widget.run!(ask, ar) : live ? await Backend.I.aiAssist(ask, ar: ar) : demoAiDraft(ask, ar: ar);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.triesLeft != null) _left = r.triesLeft!;
    });
    if (r.draft == null) {
      setState(() => _error = r.error ?? 'ai_failed');
      return;
    }
    if (_kind == 'plan' || _kind == 'quiz') {
      final item = aiDraftItem(_kind, r.draft!, subjectId: _subject ?? '', grade: _grade);
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => _kind == 'plan' ? PlanTemplateEditorScreen(draft: item) : QuizEditorScreen(draft: item)),
      );
      if (saved == true && mounted) {
        _saved = true;
        toast(context, ar ? 'حُفظت في أدوات التدريس' : 'Saved in your teaching tools');
      }
      return;
    }
    setState(() {
      _text = r;
      _outTitle.text = r.title;
      _outBody.text = r.text;
    });
  }

  Future<void> _copy() async {
    final ar = context.isAr;
    final t = [_outTitle.text.trim(), _outBody.text.trim()].where((x) => x.isNotEmpty).join('\n\n');
    await Clipboard.setData(ClipboardData(text: t));
    if (mounted) toast(context, ar ? 'نُسخ. الصقه في الواجب أو الملاحظات.' : 'Copied. Paste it into the homework or the notes.');
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final paused = widget.info.paused;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) Navigator.pop(context, _saved);
      },
      child: Scaffold(
        // Build 107 (4): the title was cut on the Redmi ("مساعد الذ…"): the title alone in the bar, shrunk to fit,
        // and the drafts left today moved into the page.
        appBar: AppBar(
          title: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(ar ? 'مساعد الذكاء الاصطناعي' : 'AI assistant', key: const Key('ai-title'), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
        body: MaxWidth(
          max: 820,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            // Build 107 (3): a fixed notice, always on top
            Container(
              key: const Key('ai-notice'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.accent),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.privacy_tip_outlined, color: AppColors.accent),
                const SizedBox(width: 8),
                Expanded(child: Text(aiAssistNotice(widget.info.provider, ar: ar), style: const TextStyle(fontWeight: FontWeight.w700, height: 1.45))),
              ]),
            ),
            Text(
              ar ? 'متبقٍ اليوم: $_left من ${widget.info.daily}' : 'Left today: $_left of ${widget.info.daily}',
              key: const Key('ai-left'),
              style: const TextStyle(color: AppColors.text2),
            ),
            const SizedBox(height: 12),
            if (paused)
              Container(
                key: const Key('ai-paused'),
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                child: Text(aiAssistMessage('budget_limit', ar: ar)),
              ),
            Text(ar ? 'ماذا تريد أن يكتب المساعد؟' : 'What should the assistant draft?', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in aiKinds)
                ChoiceChip(
                  key: Key('ai-kind-$k'),
                  label: Text(aiKindName(k, ar: ar)),
                  selected: _kind == k,
                  onSelected: (_) => setState(() {
                    _kind = k;
                    _text = null;
                  }),
                ),
            ]),
            const SizedBox(height: 16),
            SubjectGradeFields(subject: _subject, grade: _grade, onSubject: (v) => setState(() => _subject = v), onGrade: (v) => setState(() => _grade = v)),
            const SizedBox(height: 8),
            TextField(
              key: const Key('ai-topic'),
              controller: _topic,
              maxLength: 200,
              decoration: InputDecoration(
                labelText: ar ? 'الموضوع' : 'Topic',
                hintText: ar ? 'مثلاً: جمع الكسور ذات المقامات المختلفة' : 'e.g. adding fractions with different denominators',
              ),
            ),
            if (_kind == 'plan')
              DropdownButtonFormField<int>(
                key: const Key('ai-minutes'),
                value: _minutes,
                decoration: InputDecoration(labelText: ar ? 'مدة الدرس' : 'Lesson length'),
                items: [for (final m in const [30, 45, 60, 90, 120]) DropdownMenuItem(value: m, child: Text(ar ? '$m دقيقة' : '$m min'))],
                onChanged: (v) => setState(() => _minutes = v ?? 60),
              ),
            if (_kind == 'quiz') ...[
              DropdownButtonFormField<int>(
                key: const Key('ai-count'),
                value: _count,
                decoration: InputDecoration(labelText: ar ? 'عدد الأسئلة' : 'Number of questions'),
                items: [for (final n in const [5, 8, 10, 15]) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: (v) => setState(() => _count = v ?? 8),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in QType.values)
                  FilterChip(
                    key: Key('ai-type-${t.name}'),
                    label: Text(qTypeName(t, ar: ar)),
                    selected: _types.contains(t.name),
                    onSelected: (on) => setState(() => on ? _types.add(t.name) : _types.remove(t.name)),
                  ),
              ]),
            ],
            const SizedBox(height: 8),
            TextField(
              key: const Key('ai-notes'),
              controller: _notes,
              maxLength: 1000,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: ar ? 'ملاحظات للمساعد (اختياري)' : 'Notes for the assistant (optional)',
                hintText: ar ? 'مثلاً: الطالب ضعيف في الضرب، ركّز على أمثلة من الحياة' : 'e.g. weak at multiplication, use everyday examples',
              ),
            ),
            Text(aiAssistNote(ar: ar), key: const Key('ai-note'), style: const TextStyle(color: AppColors.text2, fontSize: 12.5, height: 1.5)),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('ai-go'),
              onPressed: _busy || paused || _left <= 0 ? null : _go,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.auto_awesome_rounded),
              label: Text(_busy ? (ar ? 'يكتب المساعد… قد يستغرق حتى دقيقة' : 'Writing… this can take up to a minute') : (ar ? 'اكتب مسودة' : 'Write a draft')),
            ),
            if (_error != null && !_busy)
              Container(
                key: const Key('ai-error'),
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(aiAssistMessage(_error!, ar: ar), style: const TextStyle(height: 1.4)),
                  if (_left > 0 && !paused && !const {'not_configured', 'off', 'not_chosen', 'not_tutor', 'daily_limit', 'budget_limit'}.contains(_error)) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('ai-retry'),
                      onPressed: _go,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(ar ? 'حاول مجدداً' : 'Try again'),
                    ),
                  ],
                ]),
              ),
            if (_text != null) ...[
              const SizedBox(height: 20),
              const AiDraftBannerText(),
              TextField(key: const Key('ai-out-title'), controller: _outTitle, maxLength: 120, decoration: InputDecoration(labelText: ar ? 'العنوان' : 'Title')),
              TextField(
                key: const Key('ai-out-body'),
                controller: _outBody,
                minLines: 6,
                maxLines: 20,
                maxLength: _kind == 'homework' ? 2000 : 4000,
                decoration: InputDecoration(labelText: _kind == 'homework' ? (ar ? 'نص الواجب' : 'The homework') : (ar ? 'الشرح' : 'The explanation')),
              ),
              Row(children: [
                FilledButton.tonalIcon(key: const Key('ai-copy'), onPressed: _copy, icon: const Icon(Icons.copy_rounded), label: Text(ar ? 'نسخ' : 'Copy')),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _kind == 'homework'
                        ? (ar ? 'لإرساله: «طلابي» ← واجب جديد، ثم الصق النص.' : 'To send it: My students → New homework, then paste.')
                        : (ar ? 'استعمله في الدرس أو الصقه في الملاحظات.' : 'Use it in the lesson or paste it into the notes.'),
                    style: const TextStyle(color: AppColors.text2, fontSize: 12.5),
                  ),
                ),
              ]),
            ],
            const SizedBox(height: 40),
          ]),
        ),
      ),
    );
  }
}

/// The banner over a homework or explanation draft.
class AiDraftBannerText extends StatelessWidget {
  const AiDraftBannerText({super.key});

  @override
  Widget build(BuildContext context) => AiDraftBanner(ar: context.isAr, saveable: false);
}
