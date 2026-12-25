import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../l10n.dart';
import '../room/board_doc.dart';
import '../room/board_view.dart';
import '../services/bidi_text.dart';
import '../services/platform_caps.dart';
import '../services/safe_picker.dart';
import '../services/save_file.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart' show toast, EmptyState, Pill, MaxWidth, timeOf, dayOf, LoadFailedBanner;
import '../teach/material_reader.dart' show openFileLink;
import '../teach/teach_backend.dart';
import '../teach/teach_logic.dart' show QuizResult;
import '../teach/teach_screens.dart' show QuizPlayScreen, QuizResultTile, pickTeachItem;
import 'board_pdf.dart';
import 'workspace_backend.dart';
import 'workspace_logic.dart';

/// Who is looking at the workspace: the student, one of the student's tutors, or the student's parent.
enum WorkspaceMode { student, tutor, parent }

/// Session 2 leftovers (11): how often an open workspace reloads by itself.
const workspaceRefreshEvery = Duration(seconds: 60);

String _date(BuildContext context, DateTime d, {bool time = true}) {
  final now = DateTime.now();
  final day = (d.year == now.year || (d.difference(now).inDays).abs() < 180) ? dayOf(context, d) : '${d.day}/${d.month}/${d.year}';
  return time ? '$day ${timeOf(context, d)}' : day;
}

String _err(Object e) => Backend.errorText(e);

/// Batch 9 (13.7): the student's workspace — homework, review cards, and each lesson's notes, board and
/// files (with the PDF download, 14.3). The student and his parent see everything; a tutor sees what is
/// between him and the student.
class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen(
      {super.key, required this.studentId, required this.studentName, required this.mode, this.initialTab = 0, this.openHomeworkId});
  final String studentId;
  final String studentName;
  final WorkspaceMode mode;
  final int initialTab;

  /// Session 2 leftovers (13): a homework notice opens that homework once the workspace has loaded.
  final String? openHomeworkId;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

/// Tester 18 Dec: the last workspace and cards seen for each student while the app runs, so a failed load
/// (no internet, a VPN) shows them with "could not update" instead of an empty «مساحتي».
final Map<String, Workspace> workspaceSeen = {};
final Map<String, List<ReviewCard>> cardsSeen = {};

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  late Workspace? _ws = workspaceSeen[widget.studentId];
  late List<ReviewCard> _cards = cardsSeen[widget.studentId] ?? const [];
  List<QuizResult> _results = const [];
  String? _error;
  late bool _loading = _ws == null;
  bool _stale = false; // the last load failed: what is shown is the last copy
  bool _cardsFailed = false;

  bool get _student => widget.mode == WorkspaceMode.student;
  bool get _tutor => widget.mode == WorkspaceMode.tutor;
  String get _me => Backend.I.uid ?? '';

  // Session 2 leftovers (11): the homework list changed only when the screen was opened again. Now it reloads
  // quietly every minute while open, and when a new notice arrives.
  Timer? _refresh;
  int? _noticeSeen;
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (context.read<AppState>().live) {
      _refresh = Timer.periodic(workspaceRefreshEvery, (_) {
        if (mounted && !_loading) unawaited(_load(quiet: true));
      });
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    final live = context.read<AppState>().live;
    if (!live) {
      setState(() {
        _ws = const Workspace();
        _loading = false;
      });
      return;
    }
    if (!quiet) setState(() => _loading = true);
    // Build 83 («مساحتي» took 15-25 s to open): the three asks went one after the other, each a full trip to the
    // server. Now they start together, and the lessons and homework show as soon as they arrive; the review cards
    // and the results fill in when theirs do (a failed one keeps what is on the screen).
    final cardsF = Backend.I.reviewCards(widget.studentId).then<List<ReviewCard>?>((v) => v, onError: (_) => null);
    // batch 11: game and test results (an older server has none)
    final resultsF = Backend.I.quizResultsOf(widget.studentId).then<List<QuizResult>?>((v) => v, onError: (_) => null);
    try {
      final ws = await Backend.I.studentWorkspace(widget.studentId);
      if (!mounted) return;
      workspaceSeen[widget.studentId] = ws;
      setState(() {
        _ws = ws;
        _error = null;
        _loading = false;
        _stale = false;
      });
      _openAsked(ws);
      final cards = await cardsF, results = await resultsF;
      if (!mounted) return;
      if (cards != null) cardsSeen[widget.studentId] = cards;
      setState(() {
        if (cards != null) _cards = cards;
        _cardsFailed = cards == null;
        if (results != null) _results = results;
      });
    } catch (e) {
      if (!mounted) return;
      if (_ws != null) {
        // what is on the screen stays, with "could not update" (never an empty workspace)
        setState(() {
          _stale = true;
          _loading = false;
        });
        return;
      }
      if (quiet) return;
      setState(() {
        _error = _err(e);
        _loading = false;
      });
    }
  }

  /// Session 2 leftovers (13): open the homework the notice was about, once.
  void _openAsked(Workspace ws) {
    final id = widget.openHomeworkId;
    if (_opened || id == null || id.isEmpty) return;
    _opened = true;
    final found = ws.homework.where((h) => h.id == id);
    if (found.isEmpty) return;
    final h = found.first;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final changed = await showHomeworkSheet(context, h, mode: widget.mode);
      if (changed && mounted) await _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final notices = context.select<AppState, int>((a) => a.noticeTick);
    if (_noticeSeen != null && _noticeSeen != notices && !_loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_load(quiet: true));
      });
    }
    _noticeSeen = notices;
    final ar = context.isAr;
    final title = _student ? (ar ? 'مساحتي' : 'My workspace') : (ar ? 'مساحة ${widget.studentName}' : "${widget.studentName}'s workspace");
    final ws = _ws;
    final due = _cards.where((c) => c.dueAt(DateTime.now())).length;
    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          surfaceTintColor: AppColors.surface,
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          bottom: TabBar(tabs: [
            Tab(key: const Key('ws-tab-homework'), text: ar ? 'الواجبات' : 'Homework'),
            // Session 2 (K.12): "البطاقات (1)" was cut off on a small tablet: the number is a small badge now
            Tab(
              key: const Key('ws-tab-cards'),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(ar ? 'البطاقات' : 'Cards', maxLines: 1, overflow: TextOverflow.fade, softWrap: false)),
                if (due > 0) ...[const SizedBox(width: 4), Badge(key: const Key('ws-cards-due'), label: Text('$due'))],
              ]),
            ),
            Tab(key: const Key('ws-tab-lessons'), text: ar ? 'الدروس' : 'Lessons'),
          ]),
        ),
        body: _loading && ws == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null && ws == null
                ? EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: ar ? 'تعذّر فتح المساحة' : 'Could not open the workspace',
                    body: _error!,
                    action: OutlinedButton(onPressed: _load, child: Text(ar ? 'حاول مجدداً' : 'Try again')),
                  )
                : MaxWidth(
                    max: 820,
                    child: Column(children: [
                      if (_stale) LoadFailedBanner(retry: _load),
                      Expanded(child: TabBarView(children: [_homeworkTab(context), _cardsTab(context), _lessonsTab(context)])),
                    ]),
                  ),
      ),
    );
  }

  // ───────────────────────────────────────────── homework

  Widget _homeworkTab(BuildContext context) {
    final ar = context.isAr;
    final now = DateTime.now();
    final list = sortHomework(_ws?.homework ?? const [], now);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_tutor)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.icon(
              key: const Key('ws-new-homework'),
              onPressed: () async {
                if (await assignHomeworkDialog(context, studentId: widget.studentId) && mounted) await _load();
              },
              icon: const Icon(Icons.add_task_rounded),
              label: Text(ar ? 'واجب جديد' : 'New homework'),
            ),
          ),
        if (_tutor)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              key: const Key('ws-send-game'),
              onPressed: _sendGame,
              icon: const Icon(Icons.extension_rounded),
              label: Text(ar ? 'أرسل لعبة واجباً' : 'Send a game as homework'),
            ),
          ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: Text(ar ? 'لا توجد واجبات بعد.' : 'No homework yet.', key: const Key('ws-no-homework'), style: const TextStyle(color: AppColors.text3)),
            ),
          ),
        for (final h in list) _homeworkTile(context, h, now),
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(ar ? 'نتائج الألعاب والاختبارات' : 'Game and test results', key: const Key('ws-results'), style: const TextStyle(fontWeight: FontWeight.w800)),
          for (final r in _results.take(30)) QuizResultTile(r),
        ],
      ]),
    );
  }

  Widget _homeworkTile(BuildContext context, Homework h, DateTime now) {
    final ar = context.isAr;
    final st = h.stateAt(now);
    final (bg, fg) = switch (st) {
      HomeworkState.late => (AppColors.dangerSoft, AppColors.danger),
      HomeworkState.open => (AppColors.accentSoft, const Color(0xFF9A6200)),
      HomeworkState.answered => (AppColors.infoSoft, AppColors.info),
      HomeworkState.reviewed => (AppColors.successSoft, AppColors.success),
    };
    return Card(
      key: Key('ws-homework-${h.id}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Icon(h.itemId.isNotEmpty ? Icons.extension_rounded : (h.beforeLesson ? Icons.event_note_rounded : Icons.assignment_rounded), color: AppColors.primary),
        title: Text(h.title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text([
          if (h.beforeLesson) ar ? 'مهمة قبل الدرس' : 'Task before the lesson',
          if (h.tutorName.isNotEmpty && !_tutor) h.tutorName,
          if (h.due != null) '${ar ? 'التسليم' : 'Due'} ${_date(context, h.due!)}',
        ].join(' · ')),
        trailing: Pill(homeworkStateText(st, ar: ar), bg: bg, fg: fg),
        onTap: () async {
          // batch 11: a game is played and marked in the app (once); the rest opens the homework sheet
          if (h.itemId.isNotEmpty && _student && h.answeredAt == null && h.reviewedAt == null) {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => QuizPlayScreen(itemId: h.itemId, homeworkId: h.id, title: h.title)));
            if (mounted) await _load();
            return;
          }
          final changed = await showHomeworkSheet(context, h, mode: widget.mode);
          if (changed && mounted) await _load();
        },
      ),
    );
  }

  /// Batch 11: the tutor sends one of his games (or a library game) as homework, with a due date.
  Future<void> _sendGame() async {
    final ar = context.isAr;
    if (!context.read<AppState>().live) {
      toast(context, ar ? 'يعمل مع الحساب الحقيقي فقط.' : 'Works with a real account only.', icon: Icons.info_outline);
      return;
    }
    final it = await pickTeachItem(context, kind: 'quiz');
    if (it == null || !mounted) return;
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 3)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: ar ? 'موعد التسليم' : 'Due date',
    );
    if (!mounted) return;
    try {
      await Backend.I.assignQuizHomework(widget.studentId, it.id, due: day == null ? null : DateTime(day.year, day.month, day.day, 23, 59));
      if (mounted) {
        toast(context, ar ? 'أُرسلت اللعبة' : 'The game was sent');
        await _load();
      }
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    }
  }

  // ───────────────────────────────────────────── cards

  Widget _cardsTab(BuildContext context) {
    final ar = context.isAr;
    final now = DateTime.now();
    final queue = reviewQueue(_cards, now);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        // the cards could not load: never "0 cards"
        if (_cardsFailed && !_stale) Padding(padding: const EdgeInsets.only(bottom: 12), child: LoadFailedBanner(retry: _load)),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              cardsHeader(_cards.length, queue.length, ar: ar, student: _student),
              key: const Key('ws-cards-count'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.primaryDark),
            ),
            const SizedBox(height: 4),
            Text(
              ar
                  ? 'كل بطاقة تعود في الوقت المناسب: أسرع إن نسيتها، وأبعد كلما تذكّرتها.'
                  : 'Each card comes back at the right time: sooner when forgotten, later each time it is remembered.',
              style: const TextStyle(color: AppColors.text2, height: 1.4),
            ),
            if (_student) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('ws-review-start'),
                onPressed: queue.isEmpty
                    ? null
                    : () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => ReviewScreen(cards: queue)));
                        if (mounted) await _load();
                      },
                icon: const Icon(Icons.style_rounded),
                label: Text(queue.isEmpty ? (ar ? 'لا شيء للمراجعة الآن' : 'Nothing to review now') : (ar ? 'ابدأ المراجعة' : 'Start the review')),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        if (widget.mode != WorkspaceMode.parent)
          OutlinedButton.icon(
            key: const Key('ws-add-card'),
            onPressed: () async {
              if (await addCardDialog(context, studentId: widget.studentId) && mounted) await _load();
            },
            icon: const Icon(Icons.add_card_rounded),
            label: Text(ar ? 'أضف بطاقة' : 'Add a card'),
          ),
        const SizedBox(height: 8),
        for (final c in _cards)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.line)),
            child: ListTile(
              title: Text(bidiSafe(c.front), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                '${bidiSafe(c.back)}\n${c.dueAt(now) ? (ar ? 'للمراجعة الآن' : 'Due now') : '${ar ? 'المراجعة' : 'Next'} ${_date(context, c.due)}'}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              isThreeLine: true,
              trailing: (_student || c.createdBy == _me)
                  ? IconButton(
                      tooltip: ar ? 'إزالة البطاقة' : 'Remove the card',
                      icon: const Icon(Icons.archive_outlined),
                      onPressed: () async {
                        try {
                          await Backend.I.archiveReviewCard(c.id);
                          await _load();
                        } catch (e) {
                          if (context.mounted) toast(context, _err(e), icon: Icons.error_outline);
                        }
                      },
                    )
                  : null,
            ),
          ),
      ]),
    );
  }

  // ───────────────────────────────────────────── lessons

  Widget _lessonsTab(BuildContext context) {
    final ar = context.isAr;
    final lessons = _ws?.lessons ?? const <WorkspaceLesson>[];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        if (lessons.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Center(child: Text(ar ? 'لا توجد دروس بعد.' : 'No lessons yet.', style: const TextStyle(color: AppColors.text3))),
          ),
        for (final l in lessons)
          Card(
            key: Key('ws-lesson-${l.id}'),
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
            child: ListTile(
              leading: const Icon(Icons.class_rounded, color: AppColors.primary),
              title: Text(
                '${l.number > 0 ? '#${l.number} · ' : ''}${_date(context, l.start)}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text([
                if (!_tutor && l.tutorName.isNotEmpty) l.tutorName,
                if (l.hasNotes) ar ? 'ملاحظات' : 'Notes',
                if (l.hasBoard) ar ? 'لوح' : 'Board',
                if (l.files > 0) ar ? '${l.files} ملفات' : '${l.files} files',
                if (!l.hasSaved) ar ? 'لم يُحفظ شيء' : 'Nothing saved',
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => LessonSavedScreen(lesson: l, studentId: widget.studentId, mode: widget.mode)),
              ),
            ),
          ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────── one lesson's saved work

/// Build 83: lessons opened in this run of the app, shown at once when opened again while the newest copy loads.
final lessonSavedCache = <String, LessonSaved>{};
const lessonSavedCacheMax = 20;

void rememberLessonSaved(String lessonId, LessonSaved s) {
  lessonSavedCache.remove(lessonId);
  lessonSavedCache[lessonId] = s; // newest last
  while (lessonSavedCache.length > lessonSavedCacheMax) {
    lessonSavedCache.remove(lessonSavedCache.keys.first);
  }
}

/// One lesson's notes, board and files, with "Download as PDF" (14.3).
class LessonSavedScreen extends StatefulWidget {
  const LessonSavedScreen({super.key, required this.lesson, required this.studentId, required this.mode});
  final WorkspaceLesson lesson;
  final String studentId;
  final WorkspaceMode mode;

  @override
  State<LessonSavedScreen> createState() => _LessonSavedScreenState();
}

class _LessonSavedScreenState extends State<LessonSavedScreen> {
  LessonSaved? _saved;
  BoardDoc _doc = BoardDoc();
  final Map<String, String> _urls = {};
  final Set<String> _fetching = {};
  String? _error;
  bool _making = false;

  @override
  void initState() {
    super.initState();
    final had = lessonSavedCache[widget.lesson.id];
    if (had != null) _show(had);
    unawaited(_load());
  }

  void _show(LessonSaved s) {
    final d = BoardDoc();
    for (final op in s.boardOps) {
      d.apply(op);
    }
    _doc = d;
    _saved = s;
  }

  Future<void> _load() async {
    try {
      final s = await Backend.I.lessonSaved(widget.lesson.id);
      rememberLessonSaved(widget.lesson.id, s);
      if (mounted) setState(() => _show(s));
    } catch (e) {
      // a copy from earlier stays on the screen
      if (mounted && _saved == null) setState(() => _error = _err(e));
    }
  }

  String? _url(String stored) {
    final have = _urls[stored];
    if (have != null || _fetching.contains(stored)) return have;
    _fetching.add(stored);
    unawaited(Backend.I.fileUrl(stored).then((u) {
      if (mounted) setState(() => _urls[stored] = u);
    }).catchError((_) {}));
    return null;
  }

  Future<void> _downloadPdf() async {
    final ar = context.isAr;
    final s = _saved;
    if (s == null || _making) return;
    setState(() => _making = true);
    try {
      final title = '${ar ? 'درس' : 'Lesson'} ${widget.lesson.number > 0 ? '#${widget.lesson.number} · ' : ''}${_date(context, widget.lesson.start)}';
      final notes = await notesPictures(s.notes, title: '$title · ${ar ? 'الملاحظات' : 'Notes'}');
      final board = s.boardOps.isEmpty
          ? const <Uint8List>[]
          : await boardPictures(_doc, caption: '$title · ${ar ? 'اللوح' : 'Board'}', bytesOf: Backend.I.storedBytes);
      if (notes.isEmpty && board.isEmpty) {
        if (mounted) toast(context, ar ? 'لا توجد ملاحظات أو لوح لهذا الدرس.' : 'This lesson has no notes or board.', icon: Icons.info_outline);
        return;
      }
      final bytes = await lessonPdf(notesPages: notes, boardPages: board);
      final ok = await saveAndOpenFile(bytes, pdfFileName(widget.lesson.number), 'application/pdf');
      if (mounted) {
        toast(context, ok ? (ar ? 'تم تنزيل ملف PDF' : 'The PDF is downloaded') : (ar ? 'تعذّر حفظ الملف هنا' : 'Could not save the file here'),
            icon: ok ? Icons.check_circle_rounded : Icons.error_outline);
      }
    } catch (_) {
      if (mounted) toast(context, ar ? 'تعذّر صنع ملف PDF' : 'Could not make the PDF', icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _making = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final s = _saved;
    final l = widget.lesson;
    final boardPages = _doc.pages.where((p) => _doc.itemsOn(p.id).isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text('${ar ? 'درس' : 'Lesson'} ${l.number > 0 ? '#${l.number}' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (s != null && (s.notes.trim().isNotEmpty || boardPages.isNotEmpty))
            TextButton.icon(
              key: const Key('ws-pdf'),
              onPressed: _making ? null : _downloadPdf,
              icon: _making
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.picture_as_pdf_rounded),
              label: Text(ar ? 'تنزيل PDF' : 'Download PDF'),
            ),
        ],
      ),
      body: s == null
          ? Center(child: _error != null ? Text(_error!) : const CircularProgressIndicator())
          : MaxWidth(
              max: 900,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                Text(_date(context, l.start), style: const TextStyle(color: AppColors.text2)),
                const SizedBox(height: 14),
                Text(ar ? 'الملاحظات' : 'Notes', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
                  child: s.notes.trim().isEmpty
                      ? Text(ar ? 'لا توجد ملاحظات.' : 'No notes.', style: const TextStyle(color: AppColors.text3))
                      : SelectableText(s.notes, key: const Key('ws-notes'), style: const TextStyle(fontSize: 16, height: 1.55)),
                ),
                const SizedBox(height: 18),
                Text(ar ? 'اللوح' : 'Board', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 6),
                if (boardPages.isEmpty) Text(ar ? 'لم يُحفظ لوح.' : 'No board saved.', style: const TextStyle(color: AppColors.text3)),
                for (final p in boardPages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AspectRatio(
                      aspectRatio: pageW / pageH,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: BoardPageView(
                          doc: _doc,
                          page: p.id,
                          paper: p.paper,
                          tool: BoardTool.hand,
                          color: boardColors.first,
                          width: boardWidths.first,
                          me: '',
                          onOps: (_) {},
                          onTextAt: (_) {},
                          imageUrl: _url,
                        ),
                      ),
                    ),
                  ),
                if (s.files.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(ar ? 'ملفات الدرس' : 'Lesson files', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  for (final f in s.files)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(f['kind'] == 'pdf' ? Icons.picture_as_pdf_rounded : Icons.image_rounded, color: AppColors.primary),
                      title: Text('${f['name'] ?? ''}'),
                      onTap: () async {
                        // Session 2 (P.4): a PDF opens in Dars' own reader
                        var u = '';
                        try {
                          u = await Backend.I.fileUrl('${f['path']}');
                        } catch (_) {}
                        if (context.mounted) await openFileLink(context, u, pdf: f['kind'] == 'pdf', title: '${f['name'] ?? ''}');
                      },
                    ),
                ],
              ]),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────── review (13.6)

/// The review on the phone: the question, «show the answer», then how well it was remembered.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.cards});
  final List<ReviewCard> cards;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final List<ReviewCard> _queue = [...widget.cards];
  bool _shown = false;
  int _done = 0;
  bool _busy = false;

  Future<void> _answer(Grade g) async {
    if (_busy || _queue.isEmpty) return;
    final c = _queue.first;
    setState(() => _busy = true);
    try {
      if (context.read<AppState>().live) await Backend.I.answerReviewCard(c.id, g);
      c.answer(g, DateTime.now());
      setState(() {
        _queue.removeAt(0);
        if (g == Grade.again) _queue.add(c); // forgotten: once more at the end of this review
        _done++;
        _shown = false;
      });
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final c = _queue.isEmpty ? null : _queue.first;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text(ar ? 'المراجعة' : 'Review', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('${_queue.length}', key: const Key('review-left'))))],
      ),
      body: c == null
          ? EmptyState(
              icon: Icons.celebration_rounded,
              title: ar ? 'انتهت المراجعة' : 'Review done',
              body: ar ? 'راجعت $_done بطاقة. أحسنت!' : 'You reviewed $_done cards. Well done!',
              action: FilledButton(onPressed: () => Navigator.pop(context), child: Text(ar ? 'تم' : 'Done')),
            )
          : MaxWidth(
              max: 560,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _shown = true),
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: AppColors.line)),
                        child: Center(
                          child: SingleChildScrollView(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text(bidiSafe(c.front), key: const Key('review-front'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                              if (_shown) ...[
                                const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Divider()),
                                Text(bidiSafe(c.back), key: const Key('review-back'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, height: 1.5)),
                              ],
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (!_shown)
                    FilledButton(
                      key: const Key('review-show'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: () => setState(() => _shown = true),
                      child: Text(ar ? 'أظهر الجواب' : 'Show the answer'),
                    )
                  else
                    Row(children: [
                      for (final g in Grade.values)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: FilledButton.tonal(
                              key: Key('review-${g.name}'),
                              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10)),
                              onPressed: _busy ? null : () => _answer(g),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Text(switch (g) {
                                  Grade.again => ar ? 'نسيت' : 'Again',
                                  Grade.hard => ar ? 'صعب' : 'Hard',
                                  Grade.good => ar ? 'جيد' : 'Good',
                                  Grade.easy => ar ? 'سهل' : 'Easy',
                                }, style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text(waitText(c.step(g).wait, ar: ar), style: const TextStyle(fontSize: 11.5)),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                ]),
              ),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────── dialogs

/// A new review card (the student's own, or from a tutor; with [lessonId] the card goes to that lesson's student).
Future<bool> addCardDialog(BuildContext context, {String? studentId, String? lessonId}) async {
  final ar = context.isAr;
  final front = TextEditingController(), back = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(ar ? 'بطاقة مراجعة' : 'Review card'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: const Key('card-front'), controller: front, maxLength: 500, minLines: 1, maxLines: 3, decoration: InputDecoration(labelText: ar ? 'السؤال' : 'Question')),
          TextField(key: const Key('card-back'), controller: back, maxLength: 1000, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: ar ? 'الجواب' : 'Answer')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
        FilledButton(key: const Key('card-save'), onPressed: () => Navigator.pop(d, true), child: Text(ar ? 'أضف' : 'Add')),
      ],
    ),
  );
  final f = front.text.trim(), b = back.text.trim();
  front.dispose();
  back.dispose();
  if (ok != true || f.isEmpty || b.isEmpty || !context.mounted) return false;
  try {
    await Backend.I.addReviewCard(studentId: studentId ?? '', front: f, back: b, lessonId: lessonId);
    if (context.mounted) toast(context, ar ? 'أُضيفت البطاقة' : 'Card added');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, _err(e), icon: Icons.error_outline);
    return false;
  }
}

/// The tutor gives homework (with a due date), or — with [lessonId] and [beforeLesson] — the task before that
/// lesson (14.4), due when the lesson starts. Returns true when it was given.
Future<bool> assignHomeworkDialog(BuildContext context, {String? studentId, String? lessonId, bool beforeLesson = false, Homework? current}) async {
  final ar = context.isAr;
  final title = TextEditingController(text: current?.title ?? '');
  final details = TextEditingController(text: current?.details ?? '');
  DateTime? due = beforeLesson ? null : DateTime.now().add(const Duration(days: 3));
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        key: const Key('hw-dialog'),
        // Build 107 (12): with the keyboard open on a small phone the box scrolls; the due-date line overlapped the buttons.
        scrollable: true,
        title: Text(beforeLesson ? (ar ? 'مهمة قبل الدرس' : 'Task before the lesson') : (ar ? 'واجب جديد' : 'New homework')),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (beforeLesson)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  ar
                      ? 'يراها الطالب الآن ويُكملها قبل بدء الدرس (مثلاً: شاهد فيديو، اقرأ صفحة، حلّ تمريناً).'
                      : 'The student sees it now and does it before the lesson starts (watch a video, read a page, try an exercise).',
                  style: const TextStyle(color: AppColors.text2, height: 1.4),
                ),
              ),
            TextField(key: const Key('hw-title'), controller: title, maxLength: 120, decoration: InputDecoration(labelText: ar ? 'العنوان' : 'Title')),
            TextField(
                key: const Key('hw-details'),
                controller: details,
                maxLength: 2000,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(labelText: ar ? 'التفاصيل (اختياري)' : 'Details (optional)')),
            if (!beforeLesson)
              ListTile(
                key: const Key('hw-due-line'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_rounded),
                title: Text(due == null ? (ar ? 'بلا موعد تسليم' : 'No due date') : '${ar ? 'التسليم' : 'Due'} ${_date(context, due!, time: false)}'),
                trailing: TextButton(
                  key: const Key('hw-due'),
                  onPressed: () async {
                    final now = DateTime.now();
                    final p = await showDatePicker(context: d, firstDate: now, lastDate: now.add(const Duration(days: 180)), initialDate: due ?? now);
                    if (p != null) set(() => due = DateTime(p.year, p.month, p.day, 23, 59));
                  },
                  child: Text(ar ? 'غيّر' : 'Change'),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(key: const Key('hw-save'), onPressed: () => Navigator.pop(d, true), child: Text(ar ? 'أرسل للطالب' : 'Send to the student')),
        ],
      ),
    ),
  );
  final t = title.text.trim(), det = details.text.trim();
  title.dispose();
  details.dispose();
  if (ok != true || t.isEmpty || !context.mounted) return false;
  try {
    await Backend.I.assignHomework(studentId: studentId, title: t, details: det, due: due, lessonId: lessonId, beforeLesson: beforeLesson);
    if (context.mounted) toast(context, ar ? 'وصلت للطالب' : 'Sent to the student');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, _err(e), icon: Icons.error_outline);
    return false;
  }
}

/// One homework: what to do, the answer (text and photos), the tutor's feedback. The student answers; the
/// tutor reviews or takes it back; the parent reads. Returns true when something changed.
Future<bool> showHomeworkSheet(BuildContext context, Homework h, {required WorkspaceMode mode}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: _HomeworkSheet(h: h, mode: mode)),
  );
  return r == true;
}

class _HomeworkSheet extends StatefulWidget {
  const _HomeworkSheet({required this.h, required this.mode});
  final Homework h;
  final WorkspaceMode mode;

  @override
  State<_HomeworkSheet> createState() => _HomeworkSheetState();
}

class _HomeworkSheetState extends State<_HomeworkSheet> {
  late final TextEditingController _answer = TextEditingController(text: widget.h.answerText);
  late final TextEditingController _feedback = TextEditingController(text: widget.h.feedback);
  final List<(String name, Uint8List bytes)> _picked = [];
  bool _busy = false;

  Homework get h => widget.h;

  @override
  void dispose() {
    _answer.dispose();
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final ar = context.isAr;
    final room = maxAnswerPhotos - _picked.length;
    if (room <= 0) {
      toast(context, ar ? '6 صور كحد أقصى' : 'At most 6 photos', icon: Icons.info_outline);
      return;
    }
    try {
      if (Caps.cameraPhoto) {
        final src = await showModalBottomSheet<String>(
          context: context,
          builder: (s) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.photo_camera_rounded), title: Text(ar ? 'التقط صورة' : 'Take a photo'), onTap: () => Navigator.pop(s, 'camera')),
              ListTile(leading: const Icon(Icons.photo_library_rounded), title: Text(ar ? 'من المعرض' : 'From the gallery'), onTap: () => Navigator.pop(s, 'gallery')),
            ]),
          ),
        );
        if (src == null) return;
        final picker = ImagePicker();
        final files = src == 'camera'
            ? [if (await SafePicker.run(() => picker.pickImage(source: ImageSource.camera, maxWidth: 2000, imageQuality: 82)) case final XFile f) f]
            : (await SafePicker.run(() => picker.pickMultiImage(maxWidth: 2000, imageQuality: 82, limit: room > 1 ? room : null)) ?? const <XFile>[]);
        for (final f in files.take(room)) {
          _add(f.name.isEmpty ? 'photo.jpg' : f.name, await f.readAsBytes());
        }
      } else {
        final r = await SafePicker.run(() => FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
              allowMultiple: true,
              withData: true,
            ));
        for (final f in (r?.files ?? const <PlatformFile>[]).take(room)) {
          if (f.bytes != null) _add(f.name, f.bytes!);
        }
      }
    } catch (_) {
      if (mounted) toast(context, ar ? 'تعذّر فتح الصور' : 'Could not open the photos', icon: Icons.error_outline);
    }
    if (mounted) setState(() {});
  }

  void _add(String name, Uint8List bytes) {
    final ar = context.isAr;
    final mime = sniffMime(bytes);
    if (!(mime.startsWith('image/') || mime == 'application/pdf')) {
      toast(context, ar ? 'اختر صورة أو ملف PDF.' : 'Choose a photo or a PDF.', icon: Icons.error_outline);
      return;
    }
    if (bytes.length > maxAnswerBytes) {
      toast(context, ar ? 'الملف أكبر من 10 ميغابايت.' : 'The file is larger than 10 MB.', icon: Icons.error_outline);
      return;
    }
    final fixed = name.contains('.') ? name : '$name.${mime == 'application/pdf' ? 'pdf' : 'jpg'}';
    _picked.add((fixed, bytes));
  }

  Future<void> _send() async {
    final ar = context.isAr;
    if (_answer.text.trim().isEmpty && _picked.isEmpty && h.answerFiles.isEmpty) {
      toast(context, ar ? 'اكتب إجابة أو أضف صورة' : 'Write an answer or add a photo', icon: Icons.info_outline);
      return;
    }
    setState(() => _busy = true);
    try {
      final files = <String>[];
      for (final (name, bytes) in _picked) {
        files.add(await Backend.I.uploadHomeworkFile(h.id, name, bytes));
      }
      await Backend.I.answerHomework(h.id, _answer.text.trim(), files.isEmpty ? h.answerFiles : files);
      if (mounted) {
        toast(context, ar ? 'أُرسلت إجابتك' : 'Your answer is sent');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review() async {
    final ar = context.isAr;
    setState(() => _busy = true);
    try {
      await Backend.I.reviewHomework(h.id, _feedback.text.trim());
      if (mounted) {
        toast(context, ar ? 'أُرسلت ملاحظتك' : 'Your feedback is sent');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    try {
      await Backend.I.cancelHomework(h.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final student = widget.mode == WorkspaceMode.student;
    final tutor = widget.mode == WorkspaceMode.tutor;
    final st = h.stateAt(DateTime.now());
    return Scaffold(
      backgroundColor: Colors.white,
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          Expanded(child: Text(h.title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 19))),
          Pill(homeworkStateText(st, ar: ar)),
        ]),
        const SizedBox(height: 6),
        Text(
          [
            if (h.beforeLesson) ar ? 'مهمة قبل الدرس' : 'Task before the lesson',
            if (h.tutorName.isNotEmpty) h.tutorName,
            if (h.due != null) '${ar ? 'التسليم' : 'Due'} ${_date(context, h.due!)}',
          ].join(' · '),
          style: const TextStyle(color: AppColors.text2),
        ),
        if (h.details.isNotEmpty) ...[
          const SizedBox(height: 12),
          SelectableText(h.details, style: const TextStyle(height: 1.5, fontSize: 15)),
        ],
        const Divider(height: 32),
        Text(ar ? 'الإجابة' : 'Answer', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        if (student && h.canAnswer) ...[
          TextField(
            key: const Key('hw-answer'),
            controller: _answer,
            maxLength: 4000,
            minLines: 2,
            maxLines: 8,
            decoration: InputDecoration(hintText: ar ? 'اكتب إجابتك (اختياري مع الصور)' : 'Write your answer (optional with photos)'),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < _picked.length; i++)
              InputChip(
                label: Text(_picked[i].$1, overflow: TextOverflow.ellipsis),
                avatar: const Icon(Icons.image_rounded, size: 18),
                onDeleted: () => setState(() => _picked.removeAt(i)),
              ),
            ActionChip(
              key: const Key('hw-add-photo'),
              avatar: const Icon(Icons.add_a_photo_rounded, size: 18),
              label: Text(ar ? 'صورة الحل' : 'Photo of the answer'),
              onPressed: _busy ? null : _pick,
            ),
          ]),
          if (h.answerFiles.isNotEmpty && _picked.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(ar ? 'تبقى الصور المرسلة سابقاً ما لم تختر صوراً جديدة.' : 'The photos sent before stay unless you choose new ones.',
                  style: const TextStyle(color: AppColors.text3, fontSize: 12.5)),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('hw-send'),
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.send_rounded),
            label: Text(h.answeredAt == null ? (ar ? 'أرسل الإجابة' : 'Send the answer') : (ar ? 'أرسل الإجابة من جديد' : 'Send the answer again')),
          ),
        ] else if (h.answeredAt == null)
          Text(ar ? 'لم تُرسل إجابة بعد.' : 'No answer yet.', style: const TextStyle(color: AppColors.text3))
        else if (h.answerText.isNotEmpty)
          SelectableText(h.answerText, style: const TextStyle(height: 1.5)),
        if (h.answerFiles.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final f in h.answerFiles) _StoredThumb(stored: f)]),
        ],
        if (h.answeredAt != null) ...[
          const Divider(height: 32),
          Text(ar ? 'ملاحظة المعلّم' : "Tutor's feedback", style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 8),
          if (tutor && h.reviewedAt == null) ...[
            TextField(key: const Key('hw-feedback'), controller: _feedback, maxLength: 2000, minLines: 2, maxLines: 6),
            FilledButton(key: const Key('hw-review'), onPressed: _busy ? null : _review, child: Text(ar ? 'أرسل الملاحظة' : 'Send the feedback')),
          ] else if (h.feedback.isNotEmpty)
            SelectableText(h.feedback, style: const TextStyle(height: 1.5))
          else
            Text(ar ? 'لم يراجعها المعلّم بعد.' : 'Not reviewed yet.', style: const TextStyle(color: AppColors.text3)),
        ],
        if (tutor && h.answeredAt == null) ...[
          const SizedBox(height: 24),
          TextButton.icon(
            key: const Key('hw-cancel'),
            onPressed: _cancel,
            icon: const Icon(Icons.undo_rounded, color: AppColors.danger),
            label: Text(ar ? 'سحب الواجب' : 'Take back the homework', style: const TextStyle(color: AppColors.danger)),
          ),
        ],
      ]),
    );
  }
}

/// A stored answer file: a small picture (or a PDF chip) that opens big.
class _StoredThumb extends StatefulWidget {
  const _StoredThumb({required this.stored});
  final String stored;
  @override
  State<_StoredThumb> createState() => _StoredThumbState();
}

class _StoredThumbState extends State<_StoredThumb> {
  late final Future<String> _url = Backend.I.fileUrl(widget.stored);
  bool get _pdf => widget.stored.toLowerCase().endsWith('.pdf');

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: _url,
        builder: (context, snap) {
          final u = snap.data ?? '';
          final open = u.isEmpty ? null : () => openFileLink(context, u, pdf: _pdf); // Session 2 (P.4)
          if (_pdf) return ActionChip(avatar: const Icon(Icons.picture_as_pdf_rounded, size: 18), label: const Text('PDF'), onPressed: open);
          return InkWell(
            onTap: open,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 96,
                height: 96,
                child: u.isEmpty
                    ? const ColoredBox(color: AppColors.surface)
                    : Image.network(u, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
              ),
            ),
          );
        },
      );
}
