import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/mock_data.dart';
import '../l10n.dart';
import '../services/bidi_text.dart';
import '../services/safe_picker.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart' show toast, EmptyState, Pill, MaxWidth;
import 'ai_assistant.dart';
import 'ai_assistant_screen.dart';
import 'material_reader.dart';
import 'teach_backend.dart';
import 'teach_logic.dart';

// Batch 11 (14.8–14.11): the teaching tools — games and tests, lesson plan templates, materials, the library
// and level tests. Demo mode (no server) keeps the tutor's items on the phone so every screen can be tried.

String _err(Object e) => Backend.errorText(e);
/// Live (server) or demo. Without an [AppState] above (the tests, a bare screen) it is demo.
bool _live(BuildContext c) {
  try {
    return c.read<AppState>().live;
  } on ProviderNotFoundException {
    return false;
  }
}

/// Demo mode: the tutor's items, on this phone only.
class TeachDemo {
  static final List<TeachItem> items = [];
  static int _n = 0;
  static String save(Map<String, dynamic> m) {
    final id = '${m['id'] ?? ''}'.isNotEmpty ? '${m['id']}' : 'demo-${++_n}';
    final old = items.indexWhere((x) => x.id == id);
    final it = TeachItem.fromJson({...m, 'id': id, 'owner_id': 'me', 'updated_at': DateTime.now().toIso8601String()})!;
    if (old >= 0) {
      items[old] = it;
    } else {
      items.insert(0, it);
    }
    return id;
  }
}

String _subjectName(BuildContext c, String id) => id.isEmpty ? '' : MockData.subject(id).name.of(c);

/// "Math · Grade 7 · Fractions"
String itemInfo(BuildContext context, TeachItem it) {
  final ar = context.isAr;
  return [
    if (it.subjectId.isNotEmpty) _subjectName(context, it.subjectId),
    if (it.grade != null) gradeName(it.grade!, ar: ar),
    if (it.track.isNotEmpty) trackName(it.track, ar: ar),
    if (it.unit.isNotEmpty) it.unit,
    if (it.kind == 'quiz') ar ? '${it.questionCount} سؤال' : '${it.questionCount} questions',
    if (it.kind == 'quiz' && it.levelTest) ar ? 'تحديد مستوى' : 'Level test',
    if (it.kind == 'plan') ar ? '${planMinutes(it.steps)} دقيقة' : '${planMinutes(it.steps)} min',
    if (it.kind == 'material' && it.materialType.isNotEmpty) materialTypeName(it.materialType, ar: ar),
    if (it.examYear != null) '${it.examYear}',
  ].join(' · ');
}

IconData kindIcon(String kind) => switch (kind) { 'quiz' => Icons.extension_rounded, 'plan' => Icons.view_timeline_rounded, _ => Icons.description_rounded };

// ───────────────────────────────────────────── the tutor's teaching tools

class TeachingToolsScreen extends StatefulWidget {
  const TeachingToolsScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<TeachingToolsScreen> createState() => _TeachingToolsScreenState();
}

class _TeachingToolsScreenState extends State<TeachingToolsScreen> {
  List<TeachItem> _items = const [];
  bool _loading = true;
  String? _error;

  /// Feature 8: the AI assistant, shown only when the server has it on for this tutor (demo: always).
  AiAssistInfo _ai = const AiAssistInfo();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_live(context)) {
      setState(() {
        _items = List.of(TeachDemo.items);
        _ai = AiAssistInfo.demo;
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    unawaited(Backend.I.aiAssistantInfo().then((i) {
      if (mounted) setState(() => _ai = i);
    }));
    try {
      final list = await Backend.I.myTeachItems();
      if (mounted) {
        setState(() {
          _items = list;
          _error = null;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _err(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _open(String kind, [TeachItem? it]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => switch (kind) {
          'quiz' => QuizEditorScreen(item: it),
          'plan' => PlanTemplateEditorScreen(item: it),
          _ => MaterialEditorScreen(item: it),
        },
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _openAi(String kind) async {
    if (await openAiAssistant(context, info: _ai, kind: kind) && mounted) await _load();
  }

  Future<void> _menu(TeachItem it, String action) async {
    final ar = context.isAr;
    final live = _live(context);
    try {
      switch (action) {
        case 'open': // Session 1 (13): the tutor opens their own PDF or picture (tapping the row edits it)
          await openMaterial(context, it);
          return;
        case 'try':
          await Navigator.push(context, MaterialPageRoute(builder: (_) => QuizPlayScreen(local: it, title: it.title)));
          return;
        case 'share':
          if (!live) {
            toast(context, ar ? 'المشاركة تعمل مع الحساب الحقيقي فقط.' : 'Sharing works with a real account only.', icon: Icons.info_outline);
            return;
          }
          if (!await showShareDialog(context, it)) return;
        case 'unshare':
          if (live) await Backend.I.unshareTeachItem(it.id);
        case 'archive':
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(ar ? 'أرشفة «${it.title}»؟' : 'Archive "${it.title}"?'),
              content: Text(ar ? 'يختفي من قائمتك ومن المكتبة. تبقى النتائج والواجبات المرسلة كما هي.' : 'It leaves your list and the library. Results and homework already sent stay.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
                FilledButton(key: const Key('teach-archive-ok'), onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'أرشفة' : 'Archive')),
              ],
            ),
          );
          if (ok != true) return;
          if (live) {
            await Backend.I.archiveTeachItem(it.id);
          } else {
            TeachDemo.items.removeWhere((x) => x.id == it.id);
          }
        case 'delete': // Tester 18 Dec: delete a whole game, material or plan
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(deleteItemTitle(it.title, ar: ar)),
              content: Text(deleteItemBody(ar: ar)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
                FilledButton(
                  key: const Key('teach-delete-ok'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(ar ? 'حذف' : 'Delete'),
                ),
              ],
            ),
          );
          if (ok != true) return;
          var deleted = true;
          if (live) {
            deleted = await Backend.I.deleteTeachItem(it.id);
          } else {
            TeachDemo.items.removeWhere((x) => x.id == it.id);
          }
          if (mounted) toast(context, deletedItemText(deleted, ar: ar), icon: deleted ? Icons.delete_outline_rounded : Icons.archive_outlined);
      }
      if (mounted) await _load();
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return DefaultTabController(
      length: 4,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          surfaceTintColor: AppColors.surface,
          title: Text(ar ? 'أدوات التدريس' : 'Teaching tools', style: const TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            if (_ai.enabled)
              IconButton.outlined(
                key: const Key('ai-open'),
                tooltip: ar ? 'مساعد الذكاء الاصطناعي' : 'AI assistant',
                icon: const Icon(Icons.auto_awesome_rounded, color: AppColors.primary),
                onPressed: () => _openAi('quiz'),
              ),
          ],
          bottom: TabBar(isScrollable: true, tabs: [
            Tab(key: const Key('teach-tab-quiz'), text: ar ? 'ألعاب واختبارات' : 'Games & tests'),
            Tab(key: const Key('teach-tab-plan'), text: ar ? 'خطط الدروس' : 'Lesson plans'),
            Tab(key: const Key('teach-tab-material'), text: ar ? 'موادي' : 'My materials'),
            Tab(key: const Key('teach-tab-library'), text: ar ? 'المكتبة' : 'Library'),
          ]),
        ),
        body: _loading && _items.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _items.isEmpty
                ? EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: ar ? 'تعذّر الفتح' : 'Could not open',
                    body: _error!,
                    action: OutlinedButton(onPressed: _load, child: Text(ar ? 'حاول مجدداً' : 'Try again')),
                  )
                : MaxWidth(
                    max: 820,
                    child: TabBarView(children: [
                      _list(context, 'quiz'),
                      _list(context, 'plan'),
                      _list(context, 'material'),
                      const LibraryBrowser(forTutor: true),
                    ]),
                  ),
      ),
    );
  }

  Widget _list(BuildContext context, String kind) {
    final ar = context.isAr;
    final list = _items.where((x) => x.kind == kind).toList();
    final (newText, emptyText) = switch (kind) {
      'quiz' => (
          ar ? 'لعبة أو اختبار جديد' : 'New game or test',
          ar ? 'اصنع لعبة من أسئلة اختيار من متعدد، صح أو خطأ، توصيل، أو اكتشف الخطأ. أرسلها واجباً أو العبها مع الطالب في الدرس.' : 'Make a game from multiple choice, true or false, matching or spot-the-mistake questions. Send it as homework or play it with the student in the lesson.'
        ),
      'plan' => (
          ar ? 'قالب خطة جديد' : 'New plan template',
          ar ? 'قالب خطة: خطوات بوقت محدد تبدأ منها خطة أي درس.' : 'A plan template: timed steps that any lesson plan can start from.'
        ),
      _ => (
          ar ? 'مادة جديدة' : 'New material',
          ar ? 'ارفع ملف PDF أو صورة (ورقة عمل، ملخص، نموذج امتحان) واستخدمها في الدروس أو شاركها في المكتبة.' : 'Upload a PDF or picture (worksheet, summary, exam paper) to use in lessons or share in the library.'
        ),
    };
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        FilledButton.icon(key: Key('teach-new-$kind'), onPressed: () => _open(kind), icon: const Icon(Icons.add_rounded), label: Text(newText)),
        if (_ai.enabled) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: Key('ai-start-$kind'),
            // Build 107 (4): the border didn't show on the Redmi; set it here, thicker, and let the label wrap
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.primary, width: 1.6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () => _openAi(kind == 'material' ? 'explain' : kind),
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(textAlign: TextAlign.center, softWrap: true, switch (kind) {
              'quiz' => ar ? 'اكتب لعبة بمساعد الذكاء الاصطناعي' : 'Draft a game with the AI assistant',
              'plan' => ar ? 'اكتب خطة بمساعد الذكاء الاصطناعي' : 'Draft a plan with the AI assistant',
              _ => ar ? 'شرح أو واجب بمساعد الذكاء الاصطناعي' : 'An explanation or homework with the AI assistant',
            }),
          ),
        ],
        const SizedBox(height: 12),
        if (list.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 30), child: Text(emptyText, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.text2))),
        for (final it in list)
          Card(
            key: Key('teach-item-${it.id}'),
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
            child: ListTile(
              leading: Icon(kindIcon(it.kind), color: AppColors.primary),
              title: Text(it.title, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (itemInfo(context, it).isNotEmpty) Text(itemInfo(context, it)),
                if (it.library != 'no') ...[
                  const SizedBox(height: 4),
                  Pill(libraryStateText(it.library, ar: ar),
                      bg: it.library == 'approved' ? AppColors.successSoft : (it.library == 'rejected' ? AppColors.dangerSoft : AppColors.accentSoft),
                      fg: it.library == 'approved' ? AppColors.success : (it.library == 'rejected' ? AppColors.danger : const Color(0xFF9A6200))),
                  if (it.library == 'rejected' && it.reviewNote.isNotEmpty) Text(it.reviewNote, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
              ]),
              onTap: () => _open(kind, it),
              trailing: PopupMenuButton<String>(
                key: Key('teach-menu-${it.id}'),
                onSelected: (a) => _menu(it, a),
                itemBuilder: (_) => [
                  if (kind == 'material') PopupMenuItem(key: const Key('teach-do-open'), value: 'open', child: Text(it.filePath.isNotEmpty ? (ar ? 'افتح الملف' : 'Open the file') : (ar ? 'اعرض النص' : 'Show the text'))),
                  if (kind == 'quiz') PopupMenuItem(key: const Key('teach-do-try'), value: 'try', child: Text(ar ? 'جرّبها' : 'Try it')),
                  if (it.library == 'no' || it.library == 'rejected') PopupMenuItem(key: const Key('teach-do-share'), value: 'share', child: Text(ar ? 'شاركها في المكتبة' : 'Share in the library')),
                  if (it.library == 'pending' || it.library == 'approved') PopupMenuItem(key: const Key('teach-do-unshare'), value: 'unshare', child: Text(ar ? 'أخرجها من المكتبة' : 'Take it out of the library')),
                  PopupMenuItem(key: const Key('teach-do-archive'), value: 'archive', child: Text(ar ? 'أرشفة' : 'Archive')),
                  PopupMenuItem(
                    key: const Key('teach-do-delete'),
                    value: 'delete',
                    child: Text(ar ? 'حذف' : 'Delete', style: const TextStyle(color: AppColors.danger)),
                  ),
                ],
              ),
            ),
          ),
      ]),
    );
  }
}

/// Tester 18 Dec: the words of "delete a whole game / material / plan".
String deleteItemTitle(String title, {required bool ar}) => ar ? 'حذف «$title» نهائياً؟' : 'Delete "$title" for good?';
String deleteItemBody({required bool ar}) => ar
    ? 'يُحذف كاملاً مع ملفه ولا يمكن استرجاعه. إذا أُرسل واجباً أو له نتائج، نؤرشفه بدلاً من حذفه حتى تبقى الواجبات والنتائج.'
    : 'It is deleted with its file and cannot be brought back. If it was sent as homework or has results, it is archived instead so the homework and results stay.';
String deletedItemText(bool deleted, {required bool ar}) => deleted
    ? (ar ? 'حُذف.' : 'Deleted.')
    : (ar ? 'أُرشف بدلاً من حذفه لأنه مستخدم في واجب أو نتائج.' : 'Archived instead, because it is used in homework or results.');

/// The rule, and why the tutor may share it (owner rule, suggested for now). True when it was sent.
Future<bool> showShareDialog(BuildContext context, TeachItem it) async {
  final ar = context.isAr;
  if (it.subjectId.isEmpty) {
    toast(context, ar ? 'اختر المادة أولاً (افتح العنصر واحفظه مع مادته).' : 'Choose the subject first (open the item and save it with its subject).', icon: Icons.info_outline);
    return false;
  }
  String? rights;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(ar ? 'مشاركة في مكتبة درس' : 'Share in the Dars library'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(shareRuleText(ar: ar), style: const TextStyle(color: AppColors.text2, fontSize: 13)),
            const SizedBox(height: 10),
            RadioListTile<String>(
              key: const Key('share-own'),
              value: 'own',
              groupValue: rights,
              onChanged: (v) => set(() => rights = v),
              title: Text(ar ? 'كتبته بنفسي' : 'I wrote it myself'),
            ),
            RadioListTile<String>(
              key: const Key('share-official'),
              value: 'official',
              groupValue: rights,
              onChanged: (v) => set(() => rights = v),
              title: Text(ar ? 'مادة رسمية منشورة للجميع' : 'Official material published for everyone'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(
            key: const Key('share-send'),
            onPressed: rights == null ? null : () => Navigator.pop(c, true),
            child: Text(ar ? 'أرسل للمراجعة' : 'Send for review'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || rights == null || !context.mounted) return false;
  try {
    await Backend.I.shareTeachItem(it.id, rights!);
    if (context.mounted) toast(context, ar ? 'أُرسل إلى فريق درس للمراجعة' : 'Sent to the Dars team for review');
    return true;
  } catch (e) {
    if (context.mounted) toast(context, _err(e), icon: Icons.error_outline);
    return false;
  }
}

// ───────────────────────────────────────────── shared form parts

class SubjectGradeFields extends StatelessWidget {
  const SubjectGradeFields({super.key, required this.subject, required this.grade, required this.onSubject, required this.onGrade});
  final String? subject;
  final int? grade;
  final ValueChanged<String?> onSubject;
  final ValueChanged<int?> onGrade;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Wrap(spacing: 12, runSpacing: 12, children: [
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<String?>(
          key: const Key('teach-subject'),
          value: subject,
          isExpanded: true,
          decoration: InputDecoration(labelText: ar ? 'المادة' : 'Subject'),
          items: [
            DropdownMenuItem(value: null, child: Text(ar ? '—' : '—')),
            for (final s in MockData.subjectsWith([if (subject != null) subject!])) DropdownMenuItem(value: s.id, child: Text(s.name.of(context))),
          ],
          onChanged: onSubject,
        ),
      ),
      SizedBox(
        width: 220,
        child: DropdownButtonFormField<int?>(
          key: const Key('teach-grade'),
          value: grade,
          isExpanded: true,
          decoration: InputDecoration(labelText: ar ? 'الصف' : 'School year'),
          items: [
            DropdownMenuItem(value: null, child: Text(ar ? 'كل الصفوف' : 'Any year')),
            for (var g = 1; g <= 12; g++) DropdownMenuItem(value: g, child: Text(gradeName(g, ar: ar))),
          ],
          onChanged: onGrade,
        ),
      ),
    ]);
  }
}

Future<bool> _confirmLeave(BuildContext context) async {
  final ar = context.isAr;
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(ar ? 'الخروج بدون حفظ؟' : 'Leave without saving?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'البقاء' : 'Stay')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'خروج' : 'Leave')),
          ],
        ),
      ) ==
      true;
}

Future<String?> _saveItem(BuildContext context, Map<String, dynamic> m) async {
  if (!_live(context)) return TeachDemo.save(m);
  return Backend.I.saveTeachItem(m);
}

// ───────────────────────────────────────────── game / test editor (14.8, 14.11)

class QuizEditorScreen extends StatefulWidget {
  const QuizEditorScreen({super.key, this.item, this.draft});
  final TeachItem? item;

  /// Feature 8: an AI draft, opened unsaved (saving makes a new game). Ignored when [item] is set.
  final TeachItem? draft;

  @override
  State<QuizEditorScreen> createState() => _QuizEditorScreenState();
}

class _QuizEditorScreenState extends State<QuizEditorScreen> {
  late final TeachItem? _src = widget.item ?? widget.draft;
  late final _title = TextEditingController(text: _src?.title ?? '');
  late final _unit = TextEditingController(text: _src?.unit ?? '');
  late final _time = TextEditingController(text: _src?.timeLimitMin?.toString() ?? '');
  late String? _subject = (_src?.subjectId ?? '').isEmpty ? null : _src!.subjectId;
  late int? _grade = _src?.grade;
  late bool _level = _src?.levelTest ?? false;
  late final List<QuizQuestion> _qs = _src?.questions ?? [];
  bool _saving = false;
  late bool _dirty = widget.item == null && widget.draft != null;

  void _changed() => _dirty = true;

  void _add(QType t) => setState(() {
        _dirty = true;
        _qs.add(QuizQuestion(type: t));
      });

  Future<void> _save() async {
    final ar = context.isAr;
    String? problem;
    if (_title.text.trim().isEmpty) problem = ar ? 'اكتب عنواناً' : 'Write a title';
    if (problem == null && _qs.isEmpty) problem = ar ? 'أضف سؤالاً واحداً على الأقل' : 'Add at least one question';
    if (problem == null && _qs.length > 50) problem = ar ? '50 سؤالاً كحد أقصى' : '50 questions at most';
    if (problem == null && _level && _subject == null) problem = ar ? 'اختبار تحديد المستوى يحتاج مادة' : 'A level test needs a subject';
    final tl = int.tryParse(_time.text.trim());
    if (problem == null && _time.text.trim().isNotEmpty && (tl == null || tl < 1 || tl > 180)) {
      problem = ar ? 'الوقت من 1 إلى 180 دقيقة' : 'The time limit is 1 to 180 minutes';
    }
    for (var i = 0; problem == null && i < _qs.length; i++) {
      final p = _qs[i].problem(ar: ar);
      if (p != null) problem = '${ar ? 'السؤال' : 'Question'} ${i + 1}: $p';
    }
    if (problem != null) {
      toast(context, problem, icon: Icons.error_outline);
      return;
    }
    setState(() => _saving = true);
    try {
      await _saveItem(context, {
        if (widget.item != null) 'id': widget.item!.id,
        'kind': 'quiz',
        'title': _title.text.trim(),
        'subject_id': _subject,
        'grade': _grade,
        'unit': _unit.text.trim(),
        'level_test': _level,
        'time_limit_min': tl,
        'body': {'questions': [for (final q in _qs) q.toJson()]},
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (!_dirty || await _confirmLeave(context)) {
          if (context.mounted) Navigator.pop(context, false);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.item == null ? (ar ? 'لعبة أو اختبار جديد' : 'New game or test') : (ar ? 'تعديل' : 'Edit')),
          actions: [
            TextButton(key: const Key('quiz-save'), onPressed: _saving ? null : _save, child: Text(ar ? 'حفظ' : 'Save')),
          ],
        ),
        body: MaxWidth(
          max: 820,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (widget.item == null && widget.draft != null) AiDraftBanner(ar: ar),
            TextField(
              key: const Key('quiz-title'),
              controller: _title,
              maxLength: 120,
              onChanged: (_) => _changed(),
              decoration: InputDecoration(labelText: ar ? 'العنوان' : 'Title'),
            ),
            SubjectGradeFields(
              subject: _subject,
              grade: _grade,
              onSubject: (v) => setState(() {
                _subject = v;
                _dirty = true;
              }),
              onGrade: (v) => setState(() {
                _grade = v;
                _dirty = true;
              }),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('quiz-unit'),
              controller: _unit,
              maxLength: 80,
              onChanged: (_) => _changed(),
              decoration: InputDecoration(labelText: ar ? 'الوحدة أو الدرس (اختياري)' : 'Unit or lesson (optional)'),
            ),
            SwitchListTile(
              key: const Key('quiz-level'),
              contentPadding: EdgeInsets.zero,
              value: _level,
              onChanged: (v) => setState(() {
                _level = v;
                _dirty = true;
              }),
              title: Text(ar ? 'اختبار تحديد مستوى' : 'Level test'),
              subtitle: Text(ar
                  ? 'يظهر للطلاب في «اختبار تحديد المستوى» لمادته وصفّه بعد موافقة فريق درس، ويعطي النتيجة: بداية أو متوسط أو متقدّم.'
                  : 'Shown to students under "Level test" for its subject and year once the Dars team approves it; the result is starting, middle or strong.'),
            ),
            TextField(
              key: const Key('quiz-time'),
              controller: _time,
              keyboardType: TextInputType.number,
              onChanged: (_) => _changed(),
              decoration: InputDecoration(labelText: ar ? 'الوقت المحدد بالدقائق (اختياري)' : 'Time limit in minutes (optional)'),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _qs.length; i++) _QuestionCard(
              key: ObjectKey(_qs[i]),
              index: i,
              q: _qs[i],
              onChanged: () => setState(_changed),
              onDelete: () => setState(() {
                _qs.removeAt(i);
                _dirty = true;
              }),
              onUp: i == 0
                  ? null
                  : () => setState(() {
                        final x = _qs.removeAt(i);
                        _qs.insert(i - 1, x);
                        _dirty = true;
                      }),
            ),
            const SizedBox(height: 8),
            Text(ar ? 'أضف سؤالاً' : 'Add a question', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in QType.values)
                ActionChip(key: Key('quiz-add-${t.name}'), avatar: const Icon(Icons.add_rounded, size: 18), label: Text(qTypeName(t, ar: ar)), onPressed: () => _add(t)),
            ]),
            const SizedBox(height: 40),
          ]),
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({super.key, required this.index, required this.q, required this.onChanged, required this.onDelete, this.onUp});
  final int index;
  final QuizQuestion q;
  final VoidCallback onChanged;
  final VoidCallback onDelete;
  final VoidCallback? onUp;

  Widget _field(String key, String value, String label, ValueChanged<String> set, {int max = 200, int lines = 1}) => TextFormField(
        key: Key(key),
        initialValue: value,
        maxLength: max,
        minLines: 1,
        maxLines: lines,
        decoration: InputDecoration(labelText: label, counterText: ''),
        onChanged: (v) {
          set(v);
          onChanged();
        },
      );

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final k = 'q$index-${identityHashCode(q)}';
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('${index + 1}. ${qTypeName(q.type, ar: ar)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            if (onUp != null) IconButton(tooltip: ar ? 'لأعلى' : 'Move up', onPressed: onUp, icon: const Icon(Icons.arrow_upward_rounded)),
            IconButton(key: Key('quiz-del-$index'), tooltip: ar ? 'حذف' : 'Delete', onPressed: onDelete, icon: const Icon(Icons.delete_outline_rounded)),
          ]),
          _field('$k-q', q.q, q.type == QType.match ? (ar ? 'التعليمات (اختياري)' : 'Instructions (optional)') : (ar ? 'السؤال' : 'Question'), (v) => q.q = v,
              max: 600, lines: 3),
          const SizedBox(height: 8),
          ...switch (q.type) {
            QType.mc => [
                Text(ar ? 'الخيارات (حدّد الصحيح):' : 'Choices (mark the right one):', style: const TextStyle(color: AppColors.text2)),
                for (var i = 0; i < q.choices.length; i++)
                  Row(children: [
                    Radio<int>(key: Key('$k-right-$i'), value: i, groupValue: q.answerIndex, onChanged: (v) {
                      q.answerIndex = v ?? 0;
                      onChanged();
                    }),
                    Expanded(child: _field('$k-c$i-${q.choices.length}', q.choices[i], '${ar ? 'خيار' : 'Choice'} ${i + 1}', (v) => q.choices[i] = v)),
                    if (q.choices.length > 2)
                      IconButton(
                          onPressed: () {
                            q.choices.removeAt(i);
                            if (q.answerIndex >= q.choices.length) q.answerIndex = 0;
                            onChanged();
                          },
                          icon: const Icon(Icons.close_rounded, size: 18)),
                  ]),
                if (q.choices.length < 6)
                  TextButton.icon(
                      key: Key('$k-add-choice'),
                      onPressed: () {
                        q.choices.add('');
                        onChanged();
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: Text(ar ? 'خيار آخر' : 'Another choice')),
              ],
            QType.tf => [
                SegmentedButton<bool>(
                  key: Key('$k-tf'),
                  segments: [ButtonSegment(value: true, label: Text(ar ? 'صح' : 'True')), ButtonSegment(value: false, label: Text(ar ? 'خطأ' : 'False'))],
                  selected: {q.answerBool},
                  onSelectionChanged: (s) {
                    q.answerBool = s.first;
                    onChanged();
                  },
                ),
              ],
            QType.match => [
                Text(ar ? 'الأزواج كما تتطابق (يُخلط الطرف الثاني للطالب):' : 'The pairs as they belong (the second side is mixed for the student):',
                    style: const TextStyle(color: AppColors.text2)),
                for (var i = 0; i < q.pairs.length; i++)
                  Row(children: [
                    Expanded(child: _field('$k-l$i-${q.pairs.length}', q.pairs[i][0], ar ? 'الطرف الأول' : 'First side', (v) => q.pairs[i][0] = v)),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.link_rounded, size: 18)),
                    Expanded(child: _field('$k-r$i-${q.pairs.length}', q.pairs[i][1], ar ? 'الطرف الثاني' : 'Second side', (v) => q.pairs[i][1] = v)),
                    if (q.pairs.length > 2)
                      IconButton(
                          onPressed: () {
                            q.pairs.removeAt(i);
                            onChanged();
                          },
                          icon: const Icon(Icons.close_rounded, size: 18)),
                  ]),
                if (q.pairs.length < 8)
                  TextButton.icon(
                      key: Key('$k-add-pair'),
                      onPressed: () {
                        q.pairs.add(['', '']);
                        onChanged();
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: Text(ar ? 'زوج آخر' : 'Another pair')),
              ],
            QType.fix => [
                Text(ar ? 'أسطر الحل (حدّد السطر الذي فيه الخطأ):' : 'The lines of the answer (mark the line with the mistake):', style: const TextStyle(color: AppColors.text2)),
                for (var i = 0; i < q.lines.length; i++)
                  Row(children: [
                    Radio<int>(key: Key('$k-wrong-$i'), value: i, groupValue: q.answerIndex, onChanged: (v) {
                      q.answerIndex = v ?? 0;
                      onChanged();
                    }),
                    Expanded(child: _field('$k-x$i-${q.lines.length}', q.lines[i], '${ar ? 'سطر' : 'Line'} ${i + 1}', (v) => q.lines[i] = v, max: 300)),
                    if (q.lines.length > 2)
                      IconButton(
                          onPressed: () {
                            q.lines.removeAt(i);
                            if (q.answerIndex >= q.lines.length) q.answerIndex = 0;
                            onChanged();
                          },
                          icon: const Icon(Icons.close_rounded, size: 18)),
                  ]),
                if (q.lines.length < 10)
                  TextButton.icon(
                      key: Key('$k-add-line'),
                      onPressed: () {
                        q.lines.add('');
                        onChanged();
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: Text(ar ? 'سطر آخر' : 'Another line')),
              ],
          },
          const SizedBox(height: 6),
          _field('$k-why', q.why, ar ? 'الشرح بعد الإجابة (اختياري)' : 'Explanation shown after answering (optional)', (v) => q.why = v, max: 600, lines: 2),
        ]),
      ),
    );
  }
}

// ───────────────────────────────────────────── plan steps (14.9)

/// Timed steps: a title and minutes each; optionally done boxes and a Start button (in the lesson).
class PlanStepsEditor extends StatelessWidget {
  const PlanStepsEditor({super.key, required this.steps, required this.onChanged, this.showDone = false, this.onStart});
  final List<PlanStep> steps;
  final VoidCallback onChanged;
  final bool showDone;
  final ValueChanged<PlanStep>? onStart;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final now = showDone ? currentStep(steps) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < steps.length; i++)
        Container(
          key: Key('plan-step-$i'),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: identical(steps[i], now) ? AppColors.primarySoft : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            if (showDone)
              Checkbox(
                key: Key('plan-done-$i'),
                value: steps[i].done,
                onChanged: (v) {
                  steps[i].done = v ?? false;
                  onChanged();
                },
              ),
            Expanded(
              child: TextFormField(
                key: Key('plan-title-$i-${steps[i].id}'),
                initialValue: steps[i].title,
                maxLength: 120,
                decoration: InputDecoration(
                  counterText: '',
                  labelText: '${ar ? 'خطوة' : 'Step'} ${i + 1}',
                  helperText: steps[i].carried ? (ar ? 'لم تكتمل في الدرس السابق' : 'Not finished last lesson') : null,
                ),
                style: TextStyle(decoration: steps[i].done ? TextDecoration.lineThrough : null),
                onChanged: (v) {
                  steps[i].title = v;
                  onChanged();
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 70,
              child: TextFormField(
                key: Key('plan-min-$i-${steps[i].id}'),
                initialValue: '${steps[i].min}',
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: ar ? 'دقيقة' : 'min'),
                onChanged: (v) {
                  steps[i].min = int.tryParse(v.trim()) ?? 0;
                  onChanged();
                },
              ),
            ),
            if (onStart != null)
              IconButton(
                key: Key('plan-start-$i'),
                tooltip: ar ? 'ابدأ هذه الخطوة بالمؤقّت' : 'Start this step on the timer',
                onPressed: steps[i].min >= 1 ? () => onStart!(steps[i]) : null,
                icon: const Icon(Icons.play_circle_rounded, color: AppColors.primary),
              ),
            PopupMenuButton<String>(
              onSelected: (a) {
                if (a == 'up' && i > 0) {
                  final x = steps.removeAt(i);
                  steps.insert(i - 1, x);
                } else if (a == 'down' && i < steps.length - 1) {
                  final x = steps.removeAt(i);
                  steps.insert(i + 1, x);
                } else if (a == 'del') {
                  steps.removeAt(i);
                }
                onChanged();
              },
              itemBuilder: (_) => [
                if (i > 0) PopupMenuItem(value: 'up', child: Text(ar ? 'لأعلى' : 'Move up')),
                if (i < steps.length - 1) PopupMenuItem(value: 'down', child: Text(ar ? 'لأسفل' : 'Move down')),
                PopupMenuItem(value: 'del', child: Text(ar ? 'حذف' : 'Delete')),
              ],
            ),
          ]),
        ),
      Row(children: [
        TextButton.icon(
          key: const Key('plan-add-step'),
          onPressed: steps.length >= 30
              ? null
              : () {
                  steps.add(PlanStep(id: newStepId(), title: '', min: 10));
                  onChanged();
                },
          icon: const Icon(Icons.add_rounded),
          label: Text(ar ? 'خطوة' : 'Step'),
        ),
        const Spacer(),
        Text(ar ? 'المجموع ${planMinutes(steps)} دقيقة' : 'Total ${planMinutes(steps)} min', key: const Key('plan-total'), style: const TextStyle(color: AppColors.text2)),
      ]),
    ]);
  }
}

class PlanTemplateEditorScreen extends StatefulWidget {
  const PlanTemplateEditorScreen({super.key, this.item, this.draft});
  final TeachItem? item;

  /// Feature 8: an AI draft, opened unsaved (saving makes a new template). Ignored when [item] is set.
  final TeachItem? draft;

  @override
  State<PlanTemplateEditorScreen> createState() => _PlanTemplateEditorScreenState();
}

class _PlanTemplateEditorScreenState extends State<PlanTemplateEditorScreen> {
  late final TeachItem? _src = widget.item ?? widget.draft;
  late final _title = TextEditingController(text: _src?.title ?? '');
  late String? _subject = (_src?.subjectId ?? '').isEmpty ? null : _src!.subjectId;
  late int? _grade = _src?.grade;
  late List<PlanStep> _steps = _src?.steps ?? [];
  bool _saving = false;
  int _gen = 0;

  Future<void> _save() async {
    final ar = context.isAr;
    final problem = _title.text.trim().isEmpty ? (ar ? 'اكتب عنواناً' : 'Write a title') : planProblem(_steps, ar: ar);
    if (problem != null) {
      toast(context, problem, icon: Icons.error_outline);
      return;
    }
    setState(() => _saving = true);
    try {
      await _saveItem(context, {
        if (widget.item != null) 'id': widget.item!.id,
        'kind': 'plan',
        'title': _title.text.trim(),
        'subject_id': _subject,
        'grade': _grade,
        'body': {'steps': [for (final s in _steps) (s.copy()..done = false..carried = false).toJson()]},
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? (ar ? 'قالب خطة جديد' : 'New plan template') : (ar ? 'تعديل القالب' : 'Edit the template')),
        actions: [TextButton(key: const Key('plan-save'), onPressed: _saving ? null : _save, child: Text(ar ? 'حفظ' : 'Save'))],
      ),
      body: MaxWidth(
        max: 820,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.item == null && widget.draft != null) AiDraftBanner(ar: ar),
          TextField(key: const Key('plan-name'), controller: _title, maxLength: 120, decoration: InputDecoration(labelText: ar ? 'اسم القالب' : 'Template name')),
          SubjectGradeFields(subject: _subject, grade: _grade, onSubject: (v) => setState(() => _subject = v), onGrade: (v) => setState(() => _grade = v)),
          const SizedBox(height: 12),
          if (widget.item == null && widget.draft == null) ...[
            Text(ar ? 'ابدأ من قالب جاهز:' : 'Start from a ready plan:', style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (name, steps) in starterPlans(ar: ar))
                ActionChip(
                  label: Text(name),
                  onPressed: () => setState(() {
                    if (_title.text.trim().isEmpty) _title.text = name;
                    _steps = steps;
                    _gen++;
                  }),
                ),
            ]),
            const SizedBox(height: 12),
          ],
          PlanStepsEditor(key: ValueKey(_gen), steps: _steps, onChanged: () => setState(() {})),
        ]),
      ),
    );
  }
}

/// Feature 8: on top of an editor opened with an AI draft.
class AiDraftBanner extends StatelessWidget {
  const AiDraftBanner({super.key, required this.ar, this.saveable = true});
  final bool ar;

  /// False for homework and explanations, which are copied, not saved.
  final bool saveable;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('ai-draft-banner'),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.auto_awesome_rounded, color: AppColors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              saveable
                  ? (ar
                      ? 'راجع كل إجابة قبل الحفظ أو الإرسال. هذه مسودة من المساعد وقد تحتوي أخطاء، ولم تُحفظ بعد.'
                      : 'Check every answer before saving or sending. This is a draft from the assistant: it can have mistakes and is not saved yet.')
                  : (ar
                      ? 'راجع كل إجابة قبل الحفظ أو الإرسال. هذه مسودة من المساعد وقد تحتوي أخطاء.'
                      : 'Check every answer before saving or sending. This is a draft from the assistant and it can have mistakes.'),
              key: const Key('ai-draft-banner-text'),
              style: const TextStyle(height: 1.4, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
      );
}

// ───────────────────────────────────────────── materials (14.10)

class MaterialEditorScreen extends StatefulWidget {
  const MaterialEditorScreen({super.key, this.item});
  final TeachItem? item;

  @override
  State<MaterialEditorScreen> createState() => _MaterialEditorScreenState();
}

class _MaterialEditorScreenState extends State<MaterialEditorScreen> {
  late final _title = TextEditingController(text: widget.item?.title ?? '');
  late final _unit = TextEditingController(text: widget.item?.unit ?? '');
  late final _note = TextEditingController(text: widget.item?.note ?? '');
  late final _year = TextEditingController(text: widget.item?.examYear?.toString() ?? '');
  late String? _subject = (widget.item?.subjectId ?? '').isEmpty ? null : widget.item!.subjectId;
  late int? _grade = widget.item?.grade;
  late String _track = widget.item?.track ?? '';
  late String _type = (widget.item?.materialType ?? '').isEmpty ? 'worksheet' : widget.item!.materialType;
  (String, Uint8List)? _file;
  bool _saving = false;

  static const maxBytes = 20 * 1024 * 1024;

  Future<void> _pick() async {
    final ar = context.isAr;
    FilePickerResult? r;
    try {
      r = await SafePicker.run(() => FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'], withData: true));
    } catch (_) {
      if (mounted) toast(context, ar ? 'تعذّر فتح الملفات' : 'Could not open the files', icon: Icons.error_outline);
      return;
    }
    final f = r?.files.firstOrNull;
    final bytes = f?.bytes;
    if (f == null || bytes == null || !mounted) return;
    final mime = sniffMime(bytes);
    if (mime != 'application/pdf' && !const {'image/jpeg', 'image/png', 'image/webp'}.contains(mime)) {
      toast(context, ar ? 'اختر ملف PDF أو صورة JPG / PNG.' : 'Choose a PDF or a JPG / PNG picture.', icon: Icons.error_outline);
      return;
    }
    if (bytes.length > maxBytes) {
      toast(context, ar ? 'الملف أكبر من 20 ميغابايت.' : 'The file is larger than 20 MB.', icon: Icons.error_outline);
      return;
    }
    setState(() => _file = (f.name.contains('.') ? f.name : '${f.name}.${extForMime(mime)}', bytes));
  }

  Future<void> _save() async {
    final ar = context.isAr;
    final year = int.tryParse(_year.text.trim());
    String? problem;
    if (_title.text.trim().isEmpty) problem = ar ? 'اكتب عنواناً' : 'Write a title';
    if (problem == null && _file == null && (widget.item?.filePath ?? '').isEmpty && _note.text.trim().isEmpty) {
      problem = ar ? 'أضف ملفاً أو اكتب النص' : 'Add a file or write the text';
    }
    if (problem == null && _type.startsWith('exam_') && _year.text.trim().isNotEmpty && (year == null || year < 1990 || year > 2100)) {
      problem = ar ? 'سنة الامتحان غير صحيحة' : 'The exam year is not right';
    }
    if (problem != null) {
      toast(context, problem, icon: Icons.error_outline);
      return;
    }
    setState(() => _saving = true);
    try {
      var path = widget.item?.filePath ?? '', name = widget.item?.fileName ?? '';
      final f = _file;
      if (f != null) {
        if (_live(context)) {
          final key = '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 20).toRadixString(36)}';
          path = await Backend.I.uploadLibraryFile(key, f.$1, f.$2);
        } else {
          path = 'library/demo/${f.$1}';
        }
        name = f.$1;
      }
      if (!mounted) return;
      await _saveItem(context, {
        if (widget.item != null) 'id': widget.item!.id,
        'kind': 'material',
        'title': _title.text.trim(),
        'subject_id': _subject,
        'grade': _grade,
        'track': (_grade ?? 0) >= 10 && _track.isNotEmpty ? _track : null,
        'unit': _unit.text.trim(),
        'material_type': _type,
        'exam_year': _type.startsWith('exam_') ? year : null,
        'file_path': path.isEmpty ? null : path,
        'file_name': name.isEmpty ? null : name,
        'body': {if (_note.text.trim().isNotEmpty) 'note': _note.text.trim()},
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final fileName = _file?.$1 ?? widget.item?.fileName ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? (ar ? 'مادة جديدة' : 'New material') : (ar ? 'تعديل المادة' : 'Edit the material')),
        actions: [TextButton(key: const Key('material-save'), onPressed: _saving ? null : _save, child: Text(ar ? 'حفظ' : 'Save'))],
      ),
      body: MaxWidth(
        max: 820,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(key: const Key('material-title'), controller: _title, maxLength: 120, decoration: InputDecoration(labelText: ar ? 'العنوان' : 'Title')),
          DropdownButtonFormField<String>(
            key: const Key('material-type'),
            value: _type,
            decoration: InputDecoration(labelText: ar ? 'النوع' : 'Kind'),
            items: [for (final t in materialTypes) DropdownMenuItem(value: t, child: Text(materialTypeName(t, ar: ar)))],
            onChanged: (v) => setState(() => _type = v ?? 'other'),
          ),
          const SizedBox(height: 12),
          SubjectGradeFields(subject: _subject, grade: _grade, onSubject: (v) => setState(() => _subject = v), onGrade: (v) => setState(() => _grade = v)),
          if ((_grade ?? 0) >= 10) ...[
            const SizedBox(height: 8),
            SegmentedButton<String>(
              key: const Key('material-track'),
              emptySelectionAllowed: true,
              segments: [
                ButtonSegment(value: 'scientific', label: Text(trackName('scientific', ar: ar))),
                ButtonSegment(value: 'literary', label: Text(trackName('literary', ar: ar))),
              ],
              selected: {if (_track.isNotEmpty) _track},
              onSelectionChanged: (s) => setState(() => _track = s.isEmpty ? '' : s.first),
            ),
          ],
          if (_type.startsWith('exam_'))
            TextField(
              key: const Key('material-year'),
              controller: _year,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: ar ? 'سنة الامتحان' : 'Exam year'),
            ),
          TextField(key: const Key('material-unit'), controller: _unit, maxLength: 80, decoration: InputDecoration(labelText: ar ? 'الوحدة (اختياري)' : 'Unit (optional)')),
          OutlinedButton.icon(
            key: const Key('material-file'),
            onPressed: _saving ? null : _pick,
            icon: const Icon(Icons.upload_file_rounded),
            label: Text(fileName.isEmpty ? (ar ? 'اختر PDF أو صورة (20 ميغابايت كحد أقصى)' : 'Choose a PDF or picture (20 MB at most)') : fileName),
          ),
          // Session 1 (13): the saved file can be opened from here too.
          if (_file == null && (widget.item?.filePath ?? '').isNotEmpty)
            TextButton.icon(
              key: const Key('material-open'),
              onPressed: () => openMaterial(context, widget.item!),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(ar ? 'افتح الملف المحفوظ' : 'Open the saved file'),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('material-note'),
            controller: _note,
            maxLength: 4000,
            minLines: 3,
            maxLines: 10,
            decoration: InputDecoration(labelText: ar ? 'نص أو ملاحظات (اختياري)' : 'Text or notes (optional)', alignLabelWithHint: true),
          ),
          if (_saving) const LinearProgressIndicator(),
        ]),
      ),
    );
  }
}

/// Opens a material: its file (a one-hour link) or its text.
Future<void> openMaterial(BuildContext context, TeachItem it) async {
  final ar = context.isAr;
  if (it.filePath.isNotEmpty && _live(context)) {
    // Session 2 (P.4): PDFs open in Dars' own reader (the tablet's browser closed and left no message).
    var url = '';
    try {
      url = await Backend.I.fileUrl(it.filePath);
    } catch (_) {}
    if (context.mounted) await openFileLink(context, url, pdf: isPdfFile(it.filePath, it.fileName), title: it.title);
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(it.title),
      content: SingleChildScrollView(child: SelectableText(it.note.isEmpty ? (ar ? 'الملف يُفتح مع الحساب الحقيقي.' : 'The file opens with a real account.') : it.note)),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(ar ? 'إغلاق' : 'Close'))],
    ),
  );
}

// ───────────────────────────────────────────── the library (14.10)

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.isAr ? 'المكتبة' : 'Library', style: const TextStyle(fontWeight: FontWeight.w800))),
        body: const MaxWidth(max: 820, child: LibraryBrowser(forTutor: false)),
      );
}

class LibraryBrowser extends StatefulWidget {
  const LibraryBrowser({super.key, required this.forTutor});
  final bool forTutor;

  @override
  State<LibraryBrowser> createState() => _LibraryBrowserState();
}

class _LibraryBrowserState extends State<LibraryBrowser> {
  String _kind = 'material';
  String? _subject;
  int? _grade;
  String? _type;
  final _query = TextEditingController();
  List<TeachItem> _items = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_live(context)) {
      setState(() => _items = const []);
      return;
    }
    setState(() => _loading = true);
    try {
      final list = await Backend.I.libraryItems(
        kind: _kind,
        subject: _subject,
        grade: _grade,
        materialType: _kind == 'material' ? _type : null,
        query: _query.text.trim().isEmpty ? null : _query.text.trim(),
      );
      if (mounted) {
        setState(() {
          _items = list;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _report(TeachItem it) async {
    final ar = context.isAr;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'إبلاغ عن «${it.title}»' : 'Report "${it.title}"'),
        content: TextField(
          key: const Key('library-report-reason'),
          controller: ctrl,
          maxLength: 1000,
          maxLines: 4,
          decoration: InputDecoration(hintText: ar ? 'ما المشكلة؟ (خطأ علمي، منسوخ من كتاب…)' : 'What is wrong? (a mistake, copied from a book…)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'إرسال' : 'Send')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Backend.I.reportTeachItem(it.id, ctrl.text);
      if (mounted) toast(context, ar ? 'وصل البلاغ لفريق درس' : 'The Dars team got your report');
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    }
  }

  Future<void> _copy(TeachItem it) async {
    final ar = context.isAr;
    try {
      await Backend.I.copyTeachItem(it.id);
      if (mounted) toast(context, ar ? 'نُسخت إلى أدواتك، ويمكنك تعديلها' : 'Copied to your tools; you can change it');
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    }
  }

  Future<void> _openItem(TeachItem it) async {
    final ar = context.isAr;
    if (it.kind == 'material') return openMaterial(context, it);
    if (it.kind == 'quiz' && !widget.forTutor) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => QuizPlayScreen(itemId: it.id, title: it.title)));
      return;
    }
    // tutors: look inside, try it, copy it
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: .7,
          builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
            Text(it.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(itemInfo(context, it), style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 12),
            if (it.kind == 'quiz')
              for (final (i, q) in it.questions.indexed) ListTile(dense: true, leading: Text('${i + 1}'), title: Text(q.q.isEmpty ? qTypeName(q.type, ar: ar) : bidiSafe(q.q)), subtitle: Text(qTypeName(q.type, ar: ar))),
            if (it.kind == 'plan')
              for (final s in it.steps) ListTile(dense: true, title: Text(s.title), trailing: Text('${s.min} ${ar ? 'د' : 'min'}')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              if (it.kind == 'quiz')
                OutlinedButton(onPressed: () {
                  Navigator.pop(c);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => QuizPlayScreen(local: it, title: it.title)));
                }, child: Text(ar ? 'جرّبها' : 'Try it')),
              FilledButton.icon(
                key: const Key('library-copy'),
                onPressed: () {
                  Navigator.pop(c);
                  unawaited(_copy(it));
                },
                icon: const Icon(Icons.copy_rounded),
                label: Text(ar ? 'انسخها إلى أدواتي' : 'Copy to my tools'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final live = _live(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          key: const Key('library-kind'),
          segments: [
            ButtonSegment(value: 'material', label: Text(ar ? 'مواد' : 'Materials'), icon: const Icon(Icons.description_rounded)),
            ButtonSegment(value: 'quiz', label: Text(ar ? 'ألعاب' : 'Games'), icon: const Icon(Icons.extension_rounded)),
            if (widget.forTutor) ButtonSegment(value: 'plan', label: Text(ar ? 'خطط' : 'Plans'), icon: const Icon(Icons.view_timeline_rounded)),
          ],
          selected: {_kind},
          onSelectionChanged: (s) {
            setState(() => _kind = s.first);
            unawaited(_load());
          },
        ),
        const SizedBox(height: 12),
        SubjectGradeFields(
          subject: _subject,
          grade: _grade,
          onSubject: (v) {
            setState(() => _subject = v);
            unawaited(_load());
          },
          onGrade: (v) {
            setState(() => _grade = v);
            unawaited(_load());
          },
        ),
        if (_kind == 'material') ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in [null, ...materialTypes])
              ChoiceChip(
                label: Text(t == null ? (ar ? 'الكل' : 'All') : materialTypeName(t, ar: ar)),
                selected: _type == t,
                onSelected: (_) {
                  setState(() => _type = t);
                  unawaited(_load());
                },
              ),
          ]),
        ],
        const SizedBox(height: 8),
        TextField(
          key: const Key('library-search'),
          controller: _query,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _load(),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: ar ? 'ابحث بالعنوان أو الوحدة' : 'Search by title or unit'),
        ),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
        if (!_loading && _items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Text(
              !live
                  ? (ar ? 'المكتبة تعمل مع الحساب الحقيقي.' : 'The library works with a real account.')
                  : (ar
                      ? 'لا شيء هنا بعد. يضيف فريق درس المواد ونماذج الامتحانات تباعاً، ويمكن للمدرسين مشاركة موادهم.'
                      : 'Nothing here yet. The Dars team adds materials and past exams over time, and tutors can share theirs.'),
              key: const Key('library-empty'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.text2),
            ),
          ),
        for (final it in _items)
          Card(
            key: Key('library-item-${it.id}'),
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
            child: ListTile(
              leading: Icon(kindIcon(it.kind), color: AppColors.primary),
              title: Text(it.title, style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text([itemInfo(context, it), it.fromDars ? (ar ? 'من درس' : 'From Dars') : it.ownerName].where((x) => x.isNotEmpty).join(' · ')),
              onTap: () => _openItem(it),
              trailing: PopupMenuButton<String>(
                onSelected: (a) => a == 'report' ? _report(it) : _copy(it),
                itemBuilder: (_) => [
                  if (widget.forTutor && it.kind != 'material') PopupMenuItem(value: 'copy', child: Text(ar ? 'انسخها إلى أدواتي' : 'Copy to my tools')),
                  PopupMenuItem(value: 'report', child: Text(ar ? 'إبلاغ' : 'Report')),
                ],
              ),
            ),
          ),
      ]),
    );
  }
}

// ───────────────────────────────────────────── level tests (14.11)

class LevelTestsScreen extends StatefulWidget {
  const LevelTestsScreen({super.key});

  @override
  State<LevelTestsScreen> createState() => _LevelTestsScreenState();
}

class _LevelTestsScreenState extends State<LevelTestsScreen> {
  String? _subject;
  int? _grade;
  List<TeachItem> _tests = const [];
  List<QuizResult> _results = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!_live(context)) return;
    setState(() => _loading = true);
    try {
      final tests = await Backend.I.libraryItems(kind: 'quiz', levelTest: true, subject: _subject, grade: _grade);
      final me = Backend.I.uid;
      final results = me == null ? <QuizResult>[] : await Backend.I.quizResultsOf(me);
      if (mounted) {
        setState(() {
          _tests = tests;
          _results = results.where((r) => r.kind == 'level').toList();
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'اختبار تحديد المستوى' : 'Level test', style: const TextStyle(fontWeight: FontWeight.w800))),
      body: MaxWidth(
        max: 820,
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(
              ar
                  ? 'اختر مادتك وصفّك، وأجب عن الاختبار وحدك. تعرف مستواك (بداية، متوسط، متقدّم) ويراه مدرّسك ليبدأ من المكان الصحيح.'
                  : 'Choose your subject and school year and take the test alone. You see your level (starting, middle, strong) and your tutor sees it too, to start in the right place.',
              style: const TextStyle(color: AppColors.text2),
            ),
            const SizedBox(height: 12),
            SubjectGradeFields(
              subject: _subject,
              grade: _grade,
              onSubject: (v) {
                setState(() => _subject = v);
                unawaited(_load());
              },
              onGrade: (v) {
                setState(() => _grade = v);
                unawaited(_load());
              },
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
            if (!_loading && _tests.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  ar ? 'لا يوجد اختبار لهذه المادة وهذا الصف بعد.' : 'There is no test for this subject and year yet.',
                  key: const Key('level-empty'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.text2),
                ),
              ),
            for (final t in _tests)
              Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.line)),
                child: ListTile(
                  leading: const Icon(Icons.speed_rounded, color: AppColors.primary),
                  title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([itemInfo(context, t), if (t.timeLimitMin != null) ar ? '${t.timeLimitMin} دقيقة' : '${t.timeLimitMin} min'].join(' · ')),
                  trailing: const Icon(Icons.play_arrow_rounded),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => QuizPlayScreen(itemId: t.id, title: t.title)));
                    if (mounted) await _load();
                  },
                ),
              ),
            if (_results.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(ar ? 'نتائجي' : 'My results', style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final r in _results) QuizResultTile(r),
            ],
          ]),
        ),
      ),
    );
  }
}

class QuizResultTile extends StatelessWidget {
  const QuizResultTile(this.r, {super.key});
  final QuizResult r;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final kind = switch (r.kind) { 'level' => ar ? 'تحديد مستوى' : 'Level test', 'homework' => ar ? 'واجب' : 'Homework', _ => ar ? 'تدريب' : 'Practice' };
    return ListTile(
      key: Key('quiz-result-${r.id}'),
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(backgroundColor: AppColors.primarySoft, child: Text('${r.percent}%', style: const TextStyle(fontSize: 11, color: AppColors.primary))),
      title: Text(r.title),
      subtitle: Text([kind, if (r.subjectId.isNotEmpty) MockData.subject(r.subjectId).name.of(context), r.scoreText].join(' · ')),
      trailing: r.band.isEmpty ? null : Pill(bandText(r.band, ar: ar)),
    );
  }
}

// ───────────────────────────────────────────── playing (14.8, 14.11)

class QuizPlayScreen extends StatelessWidget {
  const QuizPlayScreen({super.key, this.itemId, this.homeworkId, this.local, required this.title});
  final String? itemId;
  final String? homeworkId;

  /// Played and marked on this phone (the tutor's try-out, demo mode).
  final TeachItem? local;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: MaxWidth(max: 720, child: QuizPlayView(itemId: itemId, homeworkId: homeworkId, local: local)),
      );
}

/// The game itself: one question at a time, then the marks. Also shown inside the lesson room.
class QuizPlayView extends StatefulWidget {
  const QuizPlayView({super.key, this.itemId, this.homeworkId, this.local, this.onResult, this.dark = false});
  final String? itemId;
  final String? homeworkId;
  final TeachItem? local;
  final ValueChanged<QuizResult>? onResult;
  final bool dark;

  @override
  State<QuizPlayView> createState() => _QuizPlayViewState();
}

class _QuizPlayViewState extends State<QuizPlayView> {
  QuizToPlay? _quiz;
  List<Object?> _answers = [];
  int _i = 0;
  QuizResult? _result;
  String? _error;
  bool _sending = false;
  DateTime _started = DateTime.now();
  Timer? _tick;

  bool get _local => widget.local != null || widget.itemId == null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final QuizToPlay q;
      if (widget.local != null) {
        final it = widget.local!;
        q = QuizToPlay(
            id: it.id,
            title: it.title,
            questions: [for (final x in it.questions) PlayQuestion.of(x)],
            levelTest: it.levelTest,
            timeLimitMin: it.timeLimitMin,
            subjectId: it.subjectId,
            grade: it.grade);
      } else {
        q = await Backend.I.quizForPlay(widget.itemId!, homeworkId: widget.homeworkId);
      }
      if (!mounted) return;
      setState(() {
        _quiz = q;
        _answers = List<Object?>.filled(q.questions.length, null);
        _started = DateTime.now();
      });
      if (q.timeLimitMin != null) {
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          if (_left <= Duration.zero && _result == null && !_sending) {
            _tick?.cancel();
            unawaited(_submit(force: true));
          }
          setState(() {});
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Duration get _left => _quiz?.timeLimitMin == null ? Duration.zero : _started.add(Duration(minutes: _quiz!.timeLimitMin!)).difference(DateTime.now());

  Future<void> _submit({bool force = false}) async {
    final ar = context.isAr;
    final q = _quiz!;
    final missing = [for (var i = 0; i < q.questions.length; i++) if (!answered(q.questions[i], _answers[i])) i + 1];
    if (!force && missing.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(ar ? 'لم تجب عن ${missing.length} سؤال' : '${missing.length} questions are not answered'),
          content: Text(ar ? 'تُحسب الأسئلة بلا إجابة خطأ. هل تسلّم الآن؟' : 'Questions with no answer count as wrong. Hand in now?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'رجوع' : 'Back')),
            FilledButton(key: const Key('play-submit-ok'), onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'سلّم' : 'Hand in')),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    setState(() => _sending = true);
    try {
      final r = _local
          ? markLocally(widget.local ?? TeachItem(id: '', kind: 'quiz', title: q.title), _answers)
          : await Backend.I.submitQuiz(q.id, _answers, homeworkId: widget.homeworkId, started: _started);
      _tick?.cancel();
      if (!mounted) return;
      setState(() => _result = r);
      widget.onResult?.call(r);
    } catch (e) {
      if (mounted) toast(context, _err(e), icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _set(Object? a) => setState(() => _answers[_i] = a);

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final fg = widget.dark ? Colors.white : AppColors.ink;
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: fg))));
    final q = _quiz;
    if (q == null) return const Center(child: CircularProgressIndicator());
    if (q.questions.isEmpty) return Center(child: Text(ar ? 'لا أسئلة' : 'No questions', style: TextStyle(color: fg)));
    if (_result != null) return _resultView(context, q, _result!);
    final pq = q.questions[_i];
    final a = _answers[_i];
    return Theme(
      data: widget.dark ? ThemeData.dark(useMaterial3: true) : Theme.of(context),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Text('${_i + 1} / ${q.questions.length}', key: const Key('play-progress'), style: TextStyle(color: fg, fontWeight: FontWeight.w800)),
          const SizedBox(width: 10),
          Expanded(child: LinearProgressIndicator(value: (_i + 1) / q.questions.length)),
          if (q.timeLimitMin != null) ...[
            const SizedBox(width: 10),
            Icon(Icons.timer_rounded, size: 18, color: _left.inSeconds < 60 ? AppColors.danger : fg),
            Text(clock(_left), key: const Key('play-clock'), style: TextStyle(color: _left.inSeconds < 60 ? AppColors.danger : fg)),
          ],
        ]),
        const SizedBox(height: 16),
        Text(qTypeName(pq.type, ar: ar), style: const TextStyle(color: AppColors.text3, fontSize: 12)),
        if (pq.q.isNotEmpty) Text(bidiSafe(pq.q), key: const Key('play-question'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg)),
        if (pq.type == QType.match && pq.q.isEmpty) Text(ar ? 'صل كل عنصر بما يناسبه' : 'Match each item', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg)),
        if (pq.type == QType.fix) Text(ar ? 'أي سطر فيه الخطأ؟' : 'Which line has the mistake?', style: const TextStyle(color: AppColors.text2)),
        const SizedBox(height: 12),
        ...switch (pq.type) {
          QType.mc => [
              for (final (i, c) in pq.choices.indexed)
                RadioListTile<int>(key: Key('play-choice-$i'), value: i, groupValue: a is int ? a : null, onChanged: (v) => _set(v), title: Text(bidiSafe(c))),
            ],
          QType.fix => [
              for (final (i, l) in pq.lines.indexed)
                RadioListTile<int>(
                    key: Key('play-line-$i'),
                    value: i,
                    groupValue: a is int ? a : null,
                    onChanged: (v) => _set(v),
                    title: Text(bidiSafe(l), style: const TextStyle(fontFamily: 'monospace'))),
            ],
          QType.tf => [
              Row(children: [
                Expanded(
                    child: (a == true ? FilledButton.new : OutlinedButton.new)(
                        key: const Key('play-true'), onPressed: () => _set(true), child: Text(ar ? 'صح' : 'True'))),
                const SizedBox(width: 12),
                Expanded(
                    child: (a == false ? FilledButton.new : OutlinedButton.new)(
                        key: const Key('play-false'), onPressed: () => _set(false), child: Text(ar ? 'خطأ' : 'False'))),
              ]),
            ],
          QType.match => [
              for (final (i, l) in pq.left.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Expanded(child: Text(bidiSafe(l), style: TextStyle(fontWeight: FontWeight.w700, color: fg))),
                    const Icon(Icons.link_rounded, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButton<String>(
                        key: Key('play-match-$i'),
                        isExpanded: true,
                        value: a is List && i < a.length && a[i] is String && (a[i] as String).isNotEmpty ? a[i] as String : null,
                        hint: Text(ar ? 'اختر' : 'Choose'),
                        items: [for (final r in pq.right) DropdownMenuItem(value: r, child: Text(bidiSafe(r)))],
                        onChanged: (v) {
                          final list = a is List ? List<Object?>.from(a) : List<Object?>.filled(pq.left.length, '');
                          while (list.length < pq.left.length) {
                            list.add('');
                          }
                          list[i] = v ?? '';
                          _set(list);
                        },
                      ),
                    ),
                  ]),
                ),
            ],
        },
        const SizedBox(height: 20),
        Row(children: [
          if (_i > 0) OutlinedButton(key: const Key('play-prev'), onPressed: () => setState(() => _i--), child: Text(ar ? 'السابق' : 'Back')),
          const Spacer(),
          if (_i < q.questions.length - 1)
            FilledButton(key: const Key('play-next'), onPressed: () => setState(() => _i++), child: Text(ar ? 'التالي' : 'Next'))
          else
            FilledButton.icon(
              key: const Key('play-submit'),
              onPressed: _sending ? null : _submit,
              icon: const Icon(Icons.check_rounded),
              label: Text(ar ? 'سلّم' : 'Hand in'),
            ),
        ]),
      ]),
    );
  }

  String _answerText(PlayQuestion pq, Object? ans, bool ar) {
    if (ans == null) return '';
    return switch (pq.type) {
      QType.mc => ans is num && ans.toInt() < pq.choices.length ? pq.choices[ans.toInt()] : '',
      QType.fix => ans is num && ans.toInt() < pq.lines.length ? pq.lines[ans.toInt()] : '',
      QType.tf => ans == true ? (ar ? 'صح' : 'True') : (ar ? 'خطأ' : 'False'),
      QType.match => matchAnswerText(pq.left, ans), // Session 1 (13)
    };
  }

  Widget _resultView(BuildContext context, QuizToPlay q, QuizResult r) {
    final ar = context.isAr;
    final fg = widget.dark ? Colors.white : AppColors.ink;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Center(child: Text('${r.percent}%', key: const Key('play-percent'), style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: fg))),
      Center(child: Text(r.scoreText, style: const TextStyle(color: AppColors.text2))),
      if (r.band.isNotEmpty) ...[
        const SizedBox(height: 8),
        Center(child: Pill(bandText(r.band, ar: ar), key: const Key('play-band'))),
        const SizedBox(height: 6),
        Center(child: Text(bandAdvice(r.band, ar: ar), textAlign: TextAlign.center, style: TextStyle(color: fg))),
      ],
      if (widget.homeworkId != null) Center(child: Text(ar ? 'وصلت النتيجة لمدرّسك.' : 'Your tutor got the result.', style: const TextStyle(color: AppColors.text2))),
      const SizedBox(height: 16),
      for (var i = 0; i < q.questions.length && i < r.marks.length; i++)
        Card(
          elevation: 0,
          color: widget.dark ? const Color(0xFF1B2538) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.line)),
          child: ListTile(
            leading: Icon(
              (r.marks[i]['score'] as num? ?? 0) >= 1 ? Icons.check_circle_rounded : ((r.marks[i]['score'] as num? ?? 0) > 0 ? Icons.adjust_rounded : Icons.cancel_rounded),
              color: (r.marks[i]['score'] as num? ?? 0) >= 1 ? AppColors.success : ((r.marks[i]['score'] as num? ?? 0) > 0 ? AppColors.accent : AppColors.danger),
            ),
            title: Text('${i + 1}. ${q.questions[i].q.isEmpty ? qTypeName(q.questions[i].type, ar: ar) : bidiSafe(q.questions[i].q)}', style: TextStyle(color: fg)),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${ar ? 'إجابتك' : 'Your answer'}: ${bidiSafe(_answerText(q.questions[i], i < _answers.length ? _answers[i] : null, ar))}'),
              Text('${ar ? 'الصحيح' : 'Right'}: ${bidiSafe(_answerText(q.questions[i], r.marks[i]['answer'], ar))}', style: const TextStyle(color: AppColors.success)),
              if ('${r.marks[i]['why'] ?? ''}'.isNotEmpty) Text('${r.marks[i]['why']}', style: const TextStyle(color: AppColors.text2)),
            ]),
          ),
        ),
    ]);
  }
}

// ───────────────────────────────────────────── picking an item

/// Picks one of my items of this kind (with [withLibrary], also from the library). Null when cancelled.
Future<TeachItem?> pickTeachItem(BuildContext context, {required String kind, bool withLibrary = true}) async {
  final ar = context.isAr;
  final live = _live(context);
  List<TeachItem> mine;
  List<TeachItem> lib = const [];
  try {
    mine = live ? await Backend.I.myTeachItems(kind) : TeachDemo.items.where((x) => x.kind == kind).toList();
    if (live && withLibrary) lib = await Backend.I.libraryItems(kind: kind);
  } catch (e) {
    if (context.mounted) toast(context, _err(e), icon: Icons.error_outline);
    return null;
  }
  if (!context.mounted) return null;
  return showModalBottomSheet<TeachItem>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        builder: (c, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
          Text(
            switch (kind) { 'quiz' => ar ? 'اختر لعبة' : 'Choose a game', 'plan' => ar ? 'اختر قالباً' : 'Choose a template', _ => ar ? 'اختر مادة' : 'Choose a material' },
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (mine.isEmpty && lib.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(ar ? 'لا شيء بعد. اصنعه من «أدوات التدريس».' : 'Nothing yet. Make one in "Teaching tools".', style: const TextStyle(color: AppColors.text2)),
            ),
          if (mine.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(ar ? 'من أدواتي' : 'Mine', style: const TextStyle(color: AppColors.text2))),
          for (final it in mine)
            ListTile(key: Key('pick-${it.id}'), leading: Icon(kindIcon(kind)), title: Text(it.title), subtitle: Text(itemInfo(context, it)), onTap: () => Navigator.pop(c, it)),
          if (lib.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(ar ? 'من المكتبة' : 'From the library', style: const TextStyle(color: AppColors.text2))),
          for (final it in lib)
            ListTile(key: Key('pick-${it.id}'), leading: Icon(kindIcon(kind)), title: Text(it.title), subtitle: Text(itemInfo(context, it)), onTap: () => Navigator.pop(c, it)),
        ]),
      ),
    ),
  );
}
