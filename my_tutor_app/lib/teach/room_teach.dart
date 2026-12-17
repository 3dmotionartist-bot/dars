import 'dart:async';

import 'package:flutter/material.dart';

import '../data/backend.dart';
import '../services/bidi_text.dart';
import '../l10n.dart';
import '../theme.dart';
import '../widgets/common.dart' show toast;
import 'teach_backend.dart';
import 'teach_logic.dart';
import 'teach_screens.dart';

// Batch 11 in the lesson room: a game played together (14.8) and the tutor's timed plan (14.9).

/// The game tab. The tutor chooses a game (op 'game', followed by the student's app); the student plays it
/// and the score comes back to the tutor (op 'gans'). The tutor sees the questions with their answers.
class RoomGamePanel extends StatefulWidget {
  const RoomGamePanel({super.key, required this.leader, required this.gameId, required this.live, this.result, required this.onPick, required this.onResult});
  final bool leader;
  final String gameId;
  final bool live;

  /// The student's score (tutor side), when it has come.
  final Map<String, dynamic>? result;
  final ValueChanged<TeachItem> onPick;
  final ValueChanged<QuizResult> onResult;

  @override
  State<RoomGamePanel> createState() => _RoomGamePanelState();
}

class _RoomGamePanelState extends State<RoomGamePanel> {
  TeachItem? _item;

  Future<void> _pick() async {
    final it = await pickTeachItem(context, kind: 'quiz');
    if (it == null || !mounted) return;
    setState(() => _item = it);
    widget.onPick(it);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    const fg = Colors.white;
    if (!widget.leader) {
      if (widget.gameId.isEmpty) {
        return Center(child: Text(ar ? 'سيختار المدرس لعبة.' : 'The tutor will choose a game.', style: const TextStyle(color: fg)));
      }
      if (!widget.live) {
        return Center(child: Text(ar ? 'الألعاب تعمل في الدروس الحقيقية.' : 'Games work in real lessons.', style: const TextStyle(color: fg)));
      }
      return QuizPlayView(key: ValueKey('room-game-${widget.gameId}'), itemId: widget.gameId, dark: true, onResult: widget.onResult);
    }
    final it = _item != null && _item!.id == widget.gameId ? _item : null;
    final r = widget.result;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Text(
            it?.title ?? (widget.gameId.isEmpty ? (ar ? 'لا لعبة بعد' : 'No game yet') : (ar ? 'لعبة' : 'Game')),
            style: const TextStyle(color: fg, fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        FilledButton.icon(
          key: const Key('room-game-pick'),
          onPressed: _pick,
          icon: const Icon(Icons.extension_rounded),
          label: Text(widget.gameId.isEmpty ? (ar ? 'اختر لعبة' : 'Choose a game') : (ar ? 'لعبة أخرى' : 'Another game')),
        ),
      ]),
      const SizedBox(height: 8),
      Text(
        ar ? 'يلعبها الطالب على جهازه، وتصلك نتيجته هنا. الإجابات تراها أنت فقط.' : 'The student plays it on their device and the score comes here. Only you see the answers.',
        style: const TextStyle(color: Colors.white70),
      ),
      if (r != null) ...[
        const SizedBox(height: 12),
        Container(
          key: const Key('room-game-result'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .25), borderRadius: BorderRadius.circular(12)),
          child: Text(
            ar ? 'نتيجة الطالب: ${r['score']} / ${r['total']} (${r['pct']}%)' : 'Student score: ${r['score']} / ${r['total']} (${r['pct']}%)',
            style: const TextStyle(color: fg, fontWeight: FontWeight.w800),
          ),
        ),
      ],
      const SizedBox(height: 12),
      if (it != null)
        for (final (i, q) in it.questions.indexed)
          Card(
            color: const Color(0xFF1B2538),
            child: ListTile(
              title: Text('${i + 1}. ${q.q.isEmpty ? qTypeName(q.type, ar: ar) : bidiSafe(q.q)}', style: const TextStyle(color: fg)),
              subtitle: Text(
                switch (q.type) {
                  QType.mc => '✓ ${q.answerIndex < q.choices.length ? q.choices[q.answerIndex] : ''}',
                  QType.tf => '✓ ${q.answerBool ? (ar ? 'صح' : 'True') : (ar ? 'خطأ' : 'False')}',
                  QType.match => q.pairs.map((p) => '${p[0]} ← ${p[1]}').join('\n'),
                  QType.fix => '✗ ${q.answerIndex < q.lines.length ? q.lines[q.answerIndex] : ''}',
                },
                style: const TextStyle(color: Color(0xFF9BE7C4)),
              ),
            ),
          ),
    ]);
  }
}

/// The tutor's plan for this lesson (only the tutor sees it). Starting a step sets the shared timer.
Future<void> showLessonPlanSheet(BuildContext context, {required String lessonId, required bool live, required ValueChanged<PlanStep> onStart}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LessonPlanSheet(lessonId: lessonId, live: live, onStart: onStart),
    );

/// Practice room / demo: the plan stays on this device while the room is open.
final Map<String, List<PlanStep>> _demoPlans = {};

class _LessonPlanSheet extends StatefulWidget {
  const _LessonPlanSheet({required this.lessonId, required this.live, required this.onStart});
  final String lessonId;
  final bool live;
  final ValueChanged<PlanStep> onStart;

  @override
  State<_LessonPlanSheet> createState() => _LessonPlanSheetState();
}

class _LessonPlanSheetState extends State<_LessonPlanSheet> {
  List<PlanStep>? _steps;
  bool _carriedIn = false;
  bool _dirty = false;
  bool _saving = false;
  int _gen = 0;
  String? _error;

  bool get _server => widget.live && widget.lessonId.isNotEmpty;

  @override
  void dispose() {
    // closing the sheet keeps what was ticked or changed
    final steps = _steps;
    if (_dirty && _server && steps != null && planProblem(steps, ar: true) == null) {
      unawaited(Backend.I.saveLessonPlan(widget.lessonId, steps).catchError((_) {}));
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_server) {
      setState(() => _steps = _demoPlans[widget.lessonId] ??= []);
      return;
    }
    try {
      final p = await Backend.I.lessonPlan(widget.lessonId);
      if (!mounted) return;
      setState(() {
        if (p.saved) {
          _steps = p.steps;
        } else {
          _steps = withCarried(p.carried, const []);
          _carriedIn = p.carried.isNotEmpty;
          _dirty = _carriedIn;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = Backend.errorText(e));
    }
  }

  Future<void> _useTemplate() async {
    final ar = context.isAr;
    final choice = await showModalBottomSheet<List<PlanStep>>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          ListTile(
            key: const Key('room-plan-mine'),
            leading: const Icon(Icons.folder_rounded),
            title: Text(ar ? 'من قوالبي أو المكتبة' : 'From my templates or the library'),
            onTap: () async {
              final it = await pickTeachItem(c, kind: 'plan');
              if (c.mounted) Navigator.pop(c, it?.steps);
            },
          ),
          for (final (name, steps) in starterPlans(ar: ar)) ListTile(leading: const Icon(Icons.view_timeline_rounded), title: Text(name), onTap: () => Navigator.pop(c, steps)),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _steps = withCarried([for (final s in _steps ?? <PlanStep>[]) if (s.carried && !s.done) s], choice);
      _dirty = true;
      _gen++;
    });
  }

  Future<void> _save() async {
    final ar = context.isAr;
    final steps = _steps ?? [];
    final problem = planProblem(steps, ar: ar);
    if (problem != null) {
      toast(context, problem, icon: Icons.error_outline);
      return;
    }
    if (!_server) {
      setState(() => _dirty = false);
      return;
    }
    setState(() => _saving = true);
    try {
      await Backend.I.saveLessonPlan(widget.lessonId, steps);
      if (mounted) setState(() => _dirty = false);
    } catch (e) {
      if (mounted) toast(context, Backend.errorText(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final steps = _steps;
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(child: Text(ar ? 'خطة الدرس' : 'Lesson plan', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            TextButton.icon(key: const Key('room-plan-template'), onPressed: steps == null ? null : _useTemplate, icon: const Icon(Icons.view_timeline_rounded), label: Text(ar ? 'من قالب' : 'From a template')),
            FilledButton(key: const Key('room-plan-save'), onPressed: steps == null || _saving || !_dirty ? null : _save, child: Text(ar ? 'حفظ' : 'Save')),
          ]),
          Text(ar ? 'تراها أنت فقط. ▶ يبدأ الخطوة على المؤقّت المشترك.' : 'Only you see it. ▶ starts a step on the shared timer.', style: const TextStyle(color: AppColors.text2)),
          if (_carriedIn)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(ar ? 'أُضيفت الخطوات التي لم تكتمل في الدرس السابق مع هذا الطالب.' : 'The steps not finished in the last lesson with this student were added.',
                  key: const Key('room-plan-carried'), style: const TextStyle(color: AppColors.primary)),
            ),
          const SizedBox(height: 12),
          if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
          if (steps == null && _error == null) const Center(child: CircularProgressIndicator()),
          if (steps != null)
            PlanStepsEditor(
              key: ValueKey(_gen),
              steps: steps,
              showDone: true,
              onChanged: () => setState(() => _dirty = true),
              onStart: (s) {
                widget.onStart(s);
                toast(context, ar ? 'بدأ المؤقّت: ${s.title}' : 'Timer started: ${s.title}', icon: Icons.timer_rounded);
              },
            ),
        ]),
      ),
    );
  }
}
