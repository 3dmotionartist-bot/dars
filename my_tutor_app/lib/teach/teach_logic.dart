// Batch 11 (14.8–14.11): the plain logic of the teaching tools — games, timed lesson plans, the materials
// library and level tests. One content store on the server ("teach_items") holds all three kinds.
// No Flutter here, so it is tested on its own.

String _s(Object? v) => v == null ? '' : '$v';
int? _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v));
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();

/// The four kinds of question (14.8).
enum QType { mc, tf, match, fix }

QType? qTypeOf(String s) => switch (s) { 'mc' => QType.mc, 'tf' => QType.tf, 'match' => QType.match, 'fix' => QType.fix, _ => null };

String qTypeName(QType t, {required bool ar}) => switch (t) {
      QType.mc => ar ? 'اختيار من متعدد' : 'Multiple choice',
      QType.tf => ar ? 'صح أو خطأ' : 'True or false',
      QType.match => ar ? 'توصيل' : 'Matching',
      QType.fix => ar ? 'اكتشف الخطأ' : 'Spot the mistake',
    };

/// One question as the tutor writes it (with its answer).
class QuizQuestion {
  QuizQuestion({
    required this.type,
    this.q = '',
    this.why = '',
    List<String>? choices,
    this.answerIndex = 0,
    this.answerBool = true,
    List<List<String>>? pairs,
    List<String>? lines,
  })  : choices = choices ?? ['', ''],
        pairs = pairs ?? [['', ''], ['', '']],
        lines = lines ?? ['', ''];

  QType type;
  String q;
  String why;

  /// Multiple choice: the choices and the right one.
  List<String> choices;

  /// Multiple choice: the right choice. Spot the mistake: the wrong line.
  int answerIndex;

  /// True or false.
  bool answerBool;

  /// Matching: [left, right] pairs as they belong together.
  List<List<String>> pairs;

  /// Spot the mistake: the lines of the worked answer.
  List<String> lines;

  Map<String, dynamic> toJson() => {
        't': type.name,
        'q': q.trim(),
        if (why.trim().isNotEmpty) 'why': why.trim(),
        if (type == QType.mc) ...{'choices': [for (final c in choices) c.trim()], 'answer': answerIndex},
        if (type == QType.tf) 'answer': answerBool,
        if (type == QType.match) 'pairs': [for (final p in pairs) [p[0].trim(), p[1].trim()]],
        if (type == QType.fix) ...{'lines': [for (final l in lines) l.trim()], 'answer': answerIndex},
      };

  static QuizQuestion? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = qTypeOf(_s(raw['t']));
    if (t == null) return null;
    List<String> strs(Object? v) => [for (final x in (v is List ? v : const [])) _s(x)];
    return QuizQuestion(
      type: t,
      q: _s(raw['q']),
      why: _s(raw['why']),
      choices: t == QType.mc ? strs(raw['choices']) : null,
      answerIndex: _i(raw['answer']) ?? 0,
      answerBool: raw['answer'] != false,
      pairs: t == QType.match
          ? [
              for (final p in (raw['pairs'] is List ? raw['pairs'] as List : const []))
                if (p is List && p.length == 2) [_s(p[0]), _s(p[1])]
            ]
          : null,
      lines: t == QType.fix ? strs(raw['lines']) : null,
    );
  }

  /// What is wrong with this question (the same rules as the server), or null when it can be saved.
  String? problem({required bool ar}) {
    if (q.length > 600 || why.length > 600) return ar ? 'السؤال طويل جداً' : 'The question is too long';
    if (type != QType.match && q.trim().isEmpty) return ar ? 'اكتب السؤال' : 'Write the question';
    switch (type) {
      case QType.mc:
        if (choices.length < 2 || choices.length > 6) return ar ? 'من 2 إلى 6 خيارات' : '2 to 6 choices';
        if (choices.any((c) => c.trim().isEmpty || c.length > 200)) return ar ? 'اكتب كل الخيارات' : 'Write every choice';
        if (answerIndex < 0 || answerIndex >= choices.length) return ar ? 'حدّد الإجابة الصحيحة' : 'Mark the right answer';
      case QType.tf:
        break;
      case QType.match:
        if (pairs.length < 2 || pairs.length > 8) return ar ? 'من 2 إلى 8 أزواج' : '2 to 8 pairs';
        if (pairs.any((p) => p[0].trim().isEmpty || p[1].trim().isEmpty || p[0].length > 200 || p[1].length > 200)) {
          return ar ? 'اكتب طرفي كل زوج' : 'Write both sides of every pair';
        }
        if (pairs.map((p) => p[1].trim()).toSet().length != pairs.length) {
          return ar ? 'يجب أن تختلف كل الأطراف الثانية' : 'The right sides must all be different';
        }
      case QType.fix:
        if (lines.length < 2 || lines.length > 10) return ar ? 'من 2 إلى 10 أسطر' : '2 to 10 lines';
        if (lines.any((l) => l.trim().isEmpty || l.length > 300)) return ar ? 'اكتب كل الأسطر' : 'Write every line';
        if (answerIndex < 0 || answerIndex >= lines.length) return ar ? 'حدّد السطر الذي فيه الخطأ' : 'Mark the line with the mistake';
    }
    return null;
  }
}

/// One step of a lesson plan (14.9).
class PlanStep {
  PlanStep({required this.id, required this.title, required this.min, this.done = false, this.carried = false});
  final String id;
  String title;
  int min;
  bool done;

  /// It was not finished in the last lesson with this student.
  bool carried;

  Map<String, dynamic> toJson() => {'id': id, 'title': title.trim(), 'min': min, if (done) 'done': true, if (carried) 'carried': true};

  PlanStep copy() => PlanStep(id: id, title: title, min: min, done: done, carried: carried);

  static PlanStep? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = _s(raw['title']);
    if (title.trim().isEmpty) return null;
    return PlanStep(
      id: _s(raw['id']).isEmpty ? newStepId() : _s(raw['id']),
      title: title,
      min: (_i(raw['min']) ?? 10).clamp(1, 180),
      done: raw['done'] == true,
      carried: raw['carried'] == true,
    );
  }
}

int _stepSeq = 0;
String newStepId() => 's${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_stepSeq++).toRadixString(36)}';

List<PlanStep> stepsOf(Object? raw) => [for (final x in (raw is List ? raw : const [])) PlanStep.fromJson(x)].whereType<PlanStep>().toList();

int planMinutes(List<PlanStep> steps) => steps.fold(0, (a, s) => a + s.min);

/// What is wrong with a plan (the server's rules), or null.
String? planProblem(List<PlanStep> steps, {required bool ar}) {
  if (steps.isEmpty || steps.length > 30) return ar ? 'أضف من 1 إلى 30 خطوة' : 'Add 1 to 30 steps';
  if (steps.any((s) => s.title.trim().isEmpty || s.title.length > 120)) return ar ? 'اكتب كل الخطوات' : 'Write every step';
  if (steps.any((s) => s.min < 1 || s.min > 180)) return ar ? 'مدة كل خطوة من 1 إلى 180 دقيقة' : 'Each step takes 1 to 180 minutes';
  if (planMinutes(steps) > 600) return ar ? 'الخطة 10 ساعات كحد أقصى' : 'A plan is 10 hours at most';
  return null;
}

/// The lesson's plan: the unfinished steps of the last lesson with this student come first (once), then the
/// steps of the template the tutor picked.
List<PlanStep> withCarried(List<PlanStep> carried, List<PlanStep> steps) {
  final have = {for (final s in steps) s.title.trim()};
  return [
    for (final c in carried)
      if (!have.contains(c.title.trim())) (c.copy()..carried = true..done = false),
    ...steps.map((s) => s.copy()),
  ];
}

/// The step that runs now: the first one not done (null when all are done).
PlanStep? currentStep(List<PlanStep> steps) {
  for (final s in steps) {
    if (!s.done) return s;
  }
  return null;
}

/// Ready-made plans the tutor can start from (14.9 templates).
List<(String, List<PlanStep>)> starterPlans({required bool ar}) {
  List<PlanStep> mk(List<(String, String, int)> xs) => [for (final x in xs) PlanStep(id: newStepId(), title: ar ? x.$1 : x.$2, min: x.$3)];
  return [
    (
      ar ? 'درس جديد — 60 دقيقة' : 'New topic — 60 min',
      mk([('مراجعة سريعة للدرس السابق', 'Quick review of the last lesson', 10), ('شرح الفكرة الجديدة', 'Explain the new idea', 20), ('تمارين مع المدرس', 'Exercises together', 20), ('ملخص وواجب', 'Summary and homework', 10)]),
    ),
    (
      ar ? 'حل تمارين — 45 دقيقة' : 'Exercises — 45 min',
      mk([('أسئلة الطالب', "The student's questions", 10), ('تمارين متدرجة', 'Exercises, easy to hard', 25), ('لعبة سريعة للتثبيت', 'A quick game to check', 10)]),
    ),
    (
      ar ? 'مراجعة قبل الامتحان — 90 دقيقة' : 'Before the exam — 90 min',
      mk([('خطة المراجعة', 'The review plan', 5), ('أهم القوانين والأفكار', 'Key rules and ideas', 25), ('نموذج امتحان سابق', 'A past exam paper', 45), ('تصحيح الأخطاء', 'Go over the mistakes', 15)]),
    ),
  ];
}

/// Syrian school years (14.10 / 14.11): 1–6 primary, 7–9 middle, 10–12 secondary (12 = baccalaureate).
String gradeName(int g, {required bool ar}) {
  const arNames = ['الأول', 'الثاني', 'الثالث', 'الرابع', 'الخامس', 'السادس', 'السابع', 'الثامن', 'التاسع'];
  if (g >= 1 && g <= 9) return ar ? 'الصف ${arNames[g - 1]}' : 'Grade $g';
  if (g == 10) return ar ? 'الأول الثانوي' : 'Grade 10 (secondary 1)';
  if (g == 11) return ar ? 'الثاني الثانوي' : 'Grade 11 (secondary 2)';
  if (g == 12) return ar ? 'البكالوريا' : 'Grade 12 (baccalaureate)';
  return '';
}

String trackName(String t, {required bool ar}) =>
    switch (t) { 'scientific' => ar ? 'علمي' : 'Scientific', 'literary' => ar ? 'أدبي' : 'Literary', _ => '' };

const materialTypes = ['lesson', 'worksheet', 'summary', 'exam_bac', 'exam_ninth', 'other'];

String materialTypeName(String t, {required bool ar}) => switch (t) {
      'lesson' => ar ? 'شرح درس' : 'Lesson',
      'worksheet' => ar ? 'ورقة عمل' : 'Worksheet',
      'summary' => ar ? 'ملخص' : 'Summary',
      'exam_bac' => ar ? 'امتحان بكالوريا سابق' : 'Past baccalaureate exam',
      'exam_ninth' => ar ? 'امتحان تاسع سابق' : 'Past ninth-grade exam',
      _ => ar ? 'أخرى' : 'Other',
    };

/// One item of the store: a game or test (quiz), a plan template (plan) or a material.
class TeachItem {
  TeachItem({
    required this.id,
    required this.kind,
    required this.title,
    this.ownerId = '',
    this.ownerName = '',
    this.subjectId = '',
    this.levelId = '',
    this.grade,
    this.track = '',
    this.unit = '',
    this.body = const {},
    this.filePath = '',
    this.fileName = '',
    this.materialType = '',
    this.examYear,
    this.levelTest = false,
    this.timeLimitMin,
    this.library = 'no',
    this.rights = '',
    this.reviewNote = '',
    this.reports = 0,
    this.updatedAt,
  });
  final String id;
  final String kind;
  final String title;
  final String ownerId;
  final String ownerName;
  final String subjectId;
  final String levelId;
  final int? grade;
  final String track;
  final String unit;
  final Map<String, dynamic> body;
  final String filePath;
  final String fileName;
  final String materialType;
  final int? examYear;
  final bool levelTest;
  final int? timeLimitMin;

  /// no / pending / approved / rejected
  final String library;
  final String rights;
  final String reviewNote;
  final int reports;
  final DateTime? updatedAt;

  bool get fromDars => ownerId.isEmpty;
  List<QuizQuestion> get questions =>
      [for (final q in (body['questions'] is List ? body['questions'] as List : const [])) QuizQuestion.fromJson(q)].whereType<QuizQuestion>().toList();

  /// The number of questions (a student's library list carries only the count).
  int get questionCount => body['questions'] is List ? (body['questions'] as List).length : (_i(body['count']) ?? 0);
  List<PlanStep> get steps => stepsOf(body['steps']);
  String get note => _s(body['note']);

  static TeachItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _s(raw['id']);
    if (id.isEmpty) return null;
    return TeachItem(
      id: id,
      kind: _s(raw['kind']),
      title: _s(raw['title']),
      ownerId: _s(raw['owner_id']),
      ownerName: _s(raw['owner_name']),
      subjectId: _s(raw['subject_id']),
      levelId: _s(raw['level_id']),
      grade: _i(raw['grade']),
      track: _s(raw['track']),
      unit: _s(raw['unit']),
      body: raw['body'] is Map ? Map<String, dynamic>.from(raw['body'] as Map) : const {},
      filePath: _s(raw['file_path']),
      fileName: _s(raw['file_name']),
      materialType: _s(raw['material_type']),
      examYear: _i(raw['exam_year']),
      levelTest: raw['level_test'] == true,
      timeLimitMin: _i(raw['time_limit_min']),
      library: _s(raw['library']).isEmpty ? 'no' : _s(raw['library']),
      rights: _s(raw['rights']),
      reviewNote: _s(raw['review_note']),
      reports: _i(raw['reports']) ?? 0,
      updatedAt: _t(raw['updated_at']),
    );
  }

  static List<TeachItem> listOf(Object? raw) => [for (final x in (raw is List ? raw : const [])) TeachItem.fromJson(x)].whereType<TeachItem>().toList();
}

String libraryStateText(String s, {required bool ar}) => switch (s) {
      'pending' => ar ? 'بانتظار فريق درس' : 'Waiting for the Dars team',
      'approved' => ar ? 'في المكتبة' : 'In the library',
      'rejected' => ar ? 'لم يُضف للمكتبة' : 'Not added to the library',
      _ => ar ? 'خاص بك' : 'Only yours',
    };

/// The rule a tutor agrees to before sharing (suggested; the owner can change it).
String shareRuleText({required bool ar}) => ar
    ? 'شارك فقط ما كتبته بنفسك، أو مواد رسمية منشورة للعموم (مثل امتحانات وزارة التربية السابقة). لا تشارك صفحات من كتب أو ملخصات مدفوعة أو عمل مدرس آخر. يراجع فريق درس كل ما يُشارك قبل نشره، ويُحذف أي عنصر يخالف هذا عند الإبلاغ عنه.'
    : 'Share only what you wrote yourself, or official material published for everyone (such as past Ministry of Education exams). Do not share pages from books, paid summaries or another tutor\'s work. The Dars team checks everything before it is shown, and removes anything that breaks this rule when it is reported.';

// ───────────────────────────────────────────── playing a game or test

/// One question as the student gets it (no answers; matching: the right sides mixed).
class PlayQuestion {
  PlayQuestion({required this.type, required this.q, this.choices = const [], this.lines = const [], this.left = const [], this.right = const []});
  final QType type;
  final String q;
  final List<String> choices;
  final List<String> lines;
  final List<String> left;
  final List<String> right;

  static PlayQuestion? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = qTypeOf(_s(raw['t']));
    if (t == null) return null;
    List<String> strs(Object? v) => [for (final x in (v is List ? v : const [])) _s(x)];
    return PlayQuestion(type: t, q: _s(raw['q']), choices: strs(raw['choices']), lines: strs(raw['lines']), left: strs(raw['left']), right: strs(raw['right']));
  }

  /// The question as it is played, made from the tutor's question (demo mode and the tutor's preview).
  static PlayQuestion of(QuizQuestion x) => PlayQuestion(
        type: x.type,
        q: x.q,
        choices: x.choices,
        lines: x.lines,
        left: [for (final p in x.pairs) p[0]],
        right: ([for (final p in x.pairs) p[1]]..sort()),
      );
}

class QuizToPlay {
  QuizToPlay({required this.id, required this.title, required this.questions, this.levelTest = false, this.timeLimitMin, this.subjectId = '', this.grade});
  final String id;
  final String title;
  final List<PlayQuestion> questions;
  final bool levelTest;
  final int? timeLimitMin;
  final String subjectId;
  final int? grade;

  static QuizToPlay fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    return QuizToPlay(
      id: _s(m['id']),
      title: _s(m['title']),
      questions: [for (final q in (m['questions'] is List ? m['questions'] as List : const [])) PlayQuestion.fromJson(q)].whereType<PlayQuestion>().toList(),
      levelTest: m['level_test'] == true,
      timeLimitMin: _i(m['time_limit_min']),
      subjectId: _s(m['subject_id']),
      grade: _i(m['grade']),
    );
  }
}

/// An answer as the server takes it: mc/fix → the index, tf → true/false, match → for each left side the
/// right side chosen (null where none). Null: not answered.
bool answered(PlayQuestion q, Object? a) => switch (q.type) {
      QType.mc || QType.fix => a is int,
      QType.tf => a is bool,
      QType.match => a is List && a.isNotEmpty && a.every((x) => x is String && x.isNotEmpty),
    };

/// Session 1 (13): a matching answer as lines "left ← right". The player's answer is one right side for each
/// left side; the server's right answer can come as [left, right] pairs, which showed as raw data before.
String matchAnswerText(List<String> left, Object? ans) {
  if (ans is! List) return '';
  final lines = <String>[];
  for (var i = 0; i < ans.length; i++) {
    final x = ans[i];
    final String l, r;
    if (x is List && x.length >= 2) {
      l = '${x[0]}';
      r = '${x[1]}';
    } else {
      if (i >= left.length) break;
      l = left[i];
      r = x == null ? '' : '$x';
    }
    lines.add('$l ← $r');
  }
  return lines.join('\n');
}

/// The mark of one answer: 1 right, 0 wrong; matching gives part marks (right pairs / pairs). Same as the server.
double scoreOf(QuizQuestion x, Object? a) {
  switch (x.type) {
    case QType.mc:
    case QType.fix:
      return a is int && a == x.answerIndex ? 1 : 0;
    case QType.tf:
      return a is bool && a == x.answerBool ? 1 : 0;
    case QType.match:
      if (a is! List || x.pairs.isEmpty) return 0;
      var ok = 0;
      for (var i = 0; i < x.pairs.length && i < a.length; i++) {
        if (a[i] is String && (a[i] as String).trim() == x.pairs[i][1].trim()) ok++;
      }
      return ok / x.pairs.length;
  }
}

/// Level test bands (14.11): under 40% start, 40–74% middle, 75% and up strong.
String bandOf(int percent) => percent < 40 ? 'start' : (percent < 75 ? 'middle' : 'strong');

String bandText(String band, {required bool ar}) => switch (band) {
      'start' => ar ? 'بداية' : 'Starting',
      'middle' => ar ? 'متوسط' : 'Middle',
      'strong' => ar ? 'متقدّم' : 'Strong',
      _ => '',
    };

String bandAdvice(String band, {required bool ar}) => switch (band) {
      'start' => ar ? 'ابدأ بدروس تأسيس لهذه المادة.' : 'Start with lessons that build the basics of this subject.',
      'middle' => ar ? 'تحتاج مراجعة لبعض الوحدات مع تمارين.' : 'Some units need review with exercises.',
      'strong' => ar ? 'مستواك جيد: ركّز على نماذج الامتحانات.' : 'You are doing well: focus on exam papers.',
      _ => '',
    };

/// The result of one hand-in, as the server marks it.
class QuizResult {
  QuizResult({
    required this.id,
    required this.kind,
    required this.score,
    required this.total,
    required this.percent,
    this.band = '',
    this.marks = const [],
    this.title = '',
    this.subjectId = '',
    this.grade,
    this.itemId = '',
    this.finishedAt,
  });
  final String id;

  /// level / homework / practice
  final String kind;
  final double score;
  final int total;
  final int percent;
  final String band;

  /// Per question: {score, answer, why}.
  final List<Map<String, dynamic>> marks;
  final String title;
  final String subjectId;
  final int? grade;
  final String itemId;
  final DateTime? finishedAt;

  String get scoreText => '${score % 1 == 0 ? score.toInt() : score.toStringAsFixed(1)} / $total';

  static QuizResult fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    return QuizResult(
      id: _s(m['id']),
      kind: _s(m['kind']),
      score: (m['score'] is num ? (m['score'] as num).toDouble() : double.tryParse(_s(m['score']))) ?? 0,
      total: _i(m['total']) ?? 0,
      percent: _i(m['percent']) ?? 0,
      band: _s(m['band']),
      marks: [for (final x in (m['marks'] is List ? m['marks'] as List : const [])) if (x is Map) Map<String, dynamic>.from(x)],
      title: _s(m['title']),
      subjectId: _s(m['subject_id']),
      grade: _i(m['grade']),
      itemId: _s(m['item_id']),
      finishedAt: _t(m['finished_at']),
    );
  }

  static List<QuizResult> listOf(Object? raw) => [for (final x in (raw is List ? raw : const [])) QuizResult.fromJson(x)];
}

/// Marks a game on the phone (demo mode and the tutor's own try-out); the real marks come from the server.
QuizResult markLocally(TeachItem it, List<Object?> answers) {
  final qs = it.questions;
  var total = 0.0;
  final marks = <Map<String, dynamic>>[];
  for (var i = 0; i < qs.length; i++) {
    final s = scoreOf(qs[i], i < answers.length ? answers[i] : null);
    total += s;
    final x = qs[i];
    marks.add({
      'score': s,
      'answer': switch (x.type) {
        QType.mc || QType.fix => x.answerIndex,
        QType.tf => x.answerBool,
        QType.match => [for (final p in x.pairs) p[1]],
      },
      'why': x.why,
    });
  }
  final pct = qs.isEmpty ? 0 : (total * 100 / qs.length).round();
  return QuizResult(
    id: '',
    kind: it.levelTest ? 'level' : 'practice',
    score: (total * 100).round() / 100,
    total: qs.length,
    percent: pct,
    band: it.levelTest ? bandOf(pct) : '',
    marks: marks,
    title: it.title,
  );
}

/// "3:05" for a countdown.
String clock(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
