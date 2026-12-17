/// Batch 9: the student's workspace — review cards (13.6), homework and the task before the lesson (13.7,
/// 14.4), the lessons with their saved notes and board (13.7), and the correction mark in the chat (13.5).
///
/// No Flutter widgets here: tested in test/batch9_test.dart.
library;

double _d(Object? v, [double or = 0]) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? or;
int _i(Object? v, [int or = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? or;
DateTime? _t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
String _s(Object? v) => v == null ? '' : '$v';

// ─────────────────────────────────────────────────────────────── review cards (13.6)

/// The four answers to a card.
enum Grade { again, hard, good, easy }

/// The next review of a card: the same rule as the server's review_card (the server's is the one saved;
/// this one shows "in 3 days" on the buttons before the student presses).
class ReviewStep {
  const ReviewStep({required this.intervalDays, required this.ease, required this.reps, required this.lapses, required this.wait});
  final double intervalDays;
  final double ease;
  final int reps;
  final int lapses;
  final Duration wait;
}

double _r3(double x) => (x * 1000).roundToDouble() / 1000;

ReviewStep nextReview({required double intervalDays, required double ease, required int reps, required int lapses, required Grade grade}) {
  if (grade == Grade.again) {
    return ReviewStep(
        intervalDays: 0, ease: _r3((ease - 0.2) < 1.3 ? 1.3 : ease - 0.2), reps: 0, lapses: lapses + 1, wait: const Duration(minutes: 10));
  }
  var iv = intervalDays, e = ease;
  switch (grade) {
    case Grade.hard:
      iv = reps == 0 ? 1 : _max(1, _r3(iv * 1.2));
      e = _max(1.3, _r3(e - 0.15));
    case Grade.good:
      iv = reps == 0 ? 1 : (reps == 1 ? 3 : _r3(iv * e));
    case Grade.easy:
      iv = reps == 0 ? 3 : _r3(iv * e * 1.3);
      e = _r3(e + 0.15) > 3.5 ? 3.5 : _r3(e + 0.15);
    case Grade.again:
      break;
  }
  if (iv > 365) iv = 365;
  return ReviewStep(intervalDays: iv, ease: e, reps: reps + 1, lapses: lapses, wait: Duration(seconds: (iv * 86400).round()));
}

double _max(double a, double b) => a > b ? a : b;

/// "10 min", "1 day", "3.5 days", "2 mo" — the wait shown under each answer button.
String waitText(Duration d, {required bool ar}) {
  final m = d.inMinutes;
  if (m < 60) return ar ? '$m د' : '$m min';
  final h = d.inHours;
  if (h < 24) return ar ? '$h س' : '$h h';
  final days = d.inSeconds / 86400;
  if (days < 30) {
    final n = days == days.roundToDouble() ? days.round().toString() : days.toStringAsFixed(1);
    return ar ? '$n يوم' : (n == '1' ? '1 day' : '$n days');
  }
  final mo = (days / 30).round();
  return ar ? '$mo شهر' : '$mo mo';
}

class ReviewCard {
  ReviewCard({
    required this.id,
    required this.studentId,
    required this.createdBy,
    required this.front,
    required this.back,
    required this.due,
    this.lessonId = '',
    this.intervalDays = 0,
    this.ease = 2.5,
    this.reps = 0,
    this.lapses = 0,
  });
  final String id;
  final String studentId;
  final String createdBy;
  final String lessonId;
  final String front;
  final String back;
  DateTime due;
  double intervalDays;
  double ease;
  int reps;
  int lapses;

  /// Session 2 (K.10): a card just added is due "now" by the server's clock; a phone a little behind said
  /// "0 to review now". Two minutes of leeway.
  bool dueAt(DateTime now) => !due.isAfter(now.add(clockLeeway));
  static const clockLeeway = Duration(minutes: 2);
  bool get isNew => reps == 0 && lapses == 0;

  ReviewStep step(Grade g) => nextReview(intervalDays: intervalDays, ease: ease, reps: reps, lapses: lapses, grade: g);

  /// The card as it is after an answer (shown until the server's copy is read again).
  void answer(Grade g, DateTime now) {
    final s = step(g);
    intervalDays = s.intervalDays;
    ease = s.ease;
    reps = s.reps;
    lapses = s.lapses;
    due = now.add(s.wait);
  }

  static ReviewCard? fromJson(Map<String, dynamic> j) {
    final id = _s(j['id']);
    if (id.isEmpty) return null;
    return ReviewCard(
      id: id,
      studentId: _s(j['student_id']),
      createdBy: _s(j['created_by']),
      lessonId: _s(j['lesson_id']),
      front: _s(j['front']),
      back: _s(j['back']),
      due: _t(j['due_at']) ?? DateTime.now(),
      intervalDays: _d(j['interval_days']),
      ease: _d(j['ease'], 2.5),
      reps: _i(j['reps']),
      lapses: _i(j['lapses']),
    );
  }
}

/// Session 2 (K.10): the line over the cards. The tutor (or a parent) does not review them: it says what is due
/// for the student.
String cardsHeader(int cards, int due, {required bool ar, required bool student}) {
  if (student) return ar ? '$cards بطاقة · $due للمراجعة الآن' : '$cards cards · $due to review now';
  return ar ? '$cards بطاقة · $due على الطالب مراجعتها الآن' : '$cards cards · $due for the student to review now';
}

/// The cards to review now: the due ones, the longest-waiting first; new cards after those, 20 new a day
/// at most (so a big pile added at once does not come back all on the same day).
List<ReviewCard> reviewQueue(List<ReviewCard> cards, DateTime now, {int newPerSession = 20}) {
  final due = cards.where((c) => c.dueAt(now) && !c.isNew).toList()..sort((a, b) => a.due.compareTo(b.due));
  final fresh = cards.where((c) => c.dueAt(now) && c.isNew).take(newPerSession);
  return [...due, ...fresh];
}

// ─────────────────────────────────────────────────────────────── homework (13.7, 14.4)

enum HomeworkState { open, late, answered, reviewed }

class Homework {
  Homework({
    required this.id,
    required this.tutorId,
    required this.title,
    this.tutorName = '',
    this.studentId = '',
    this.lessonId = '',
    this.beforeLesson = false,
    this.details = '',
    this.due,
    this.answerText = '',
    this.answerFiles = const [],
    this.answeredAt,
    this.feedback = '',
    this.reviewedAt,
    this.createdAt,
    this.itemId = '',
  });
  final String id;

  /// Batch 11: a game from the teaching tools (played and marked in the app), '' for ordinary homework.
  final String itemId;
  final String tutorId;
  final String tutorName;
  final String studentId;
  final String lessonId;
  final bool beforeLesson;
  final String title;
  final String details;
  final DateTime? due;
  final String answerText;
  final List<String> answerFiles;
  final DateTime? answeredAt;
  final String feedback;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  HomeworkState stateAt(DateTime now) {
    if (reviewedAt != null) return HomeworkState.reviewed;
    if (answeredAt != null) return HomeworkState.answered;
    if (due != null && due!.isBefore(now)) return HomeworkState.late;
    return HomeworkState.open;
  }

  /// The student may still answer (or answer again) until the tutor has reviewed it.
  bool get canAnswer => reviewedAt == null;

  static Homework? fromJson(Map<String, dynamic> j) {
    final id = _s(j['id']);
    if (id.isEmpty) return null;
    return Homework(
      id: id,
      tutorId: _s(j['tutor_id']),
      tutorName: _s(j['tutor_name']),
      studentId: _s(j['student_id']),
      lessonId: _s(j['lesson_id']),
      beforeLesson: j['kind'] == 'before_lesson',
      title: _s(j['title']),
      details: _s(j['details']),
      due: _t(j['due_at']),
      answerText: _s(j['answer_text']),
      answerFiles: [for (final f in (j['answer_files'] is List ? j['answer_files'] as List : const [])) '$f'],
      answeredAt: _t(j['answered_at']),
      feedback: _s(j['feedback']),
      reviewedAt: _t(j['reviewed_at']),
      createdAt: _t(j['created_at']),
      itemId: _s(j['item_id']),
    );
  }
}

String homeworkStateText(HomeworkState s, {required bool ar}) => switch (s) {
      HomeworkState.open => ar ? 'مطلوب' : 'To do',
      HomeworkState.late => ar ? 'متأخر' : 'Late',
      HomeworkState.answered => ar ? 'أُرسلت الإجابة' : 'Answered',
      HomeworkState.reviewed => ar ? 'تمت المراجعة' : 'Reviewed',
    };

/// The open homework first (the nearest due date first), then the answered, then the reviewed.
List<Homework> sortHomework(List<Homework> list, DateTime now) {
  int rank(Homework h) => switch (h.stateAt(now)) {
        HomeworkState.late => 0,
        HomeworkState.open => 1,
        HomeworkState.answered => 2,
        HomeworkState.reviewed => 3,
      };
  final far = DateTime(9999);
  return [...list]..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      if (rank(a) <= 1) return (a.due ?? far).compareTo(b.due ?? far);
      return (b.createdAt ?? far).compareTo(a.createdAt ?? far);
    });
}

const maxAnswerPhotos = 6;
const maxAnswerBytes = 10 * 1024 * 1024;

// ─────────────────────────────────────────────────────────────── the workspace (13.7)

class WorkspaceLesson {
  const WorkspaceLesson({
    required this.id,
    required this.start,
    this.number = 0,
    this.minutes = 0,
    this.status = '',
    this.tutorId = '',
    this.tutorName = '',
    this.studentName = '',
    this.subjectId = '',
    this.hasNotes = false,
    this.hasBoard = false,
    this.files = 0,
  });
  final String id;
  final DateTime start;
  final int number;
  final int minutes;
  final String status;
  final String tutorId;
  final String tutorName;
  final String studentName;
  final String subjectId;
  final bool hasNotes;
  final bool hasBoard;
  final int files;

  bool get hasSaved => hasNotes || hasBoard || files > 0;

  static WorkspaceLesson? fromJson(Map<String, dynamic> j) {
    final id = _s(j['id']);
    final start = _t(j['starts_at']);
    if (id.isEmpty || start == null) return null;
    return WorkspaceLesson(
      id: id,
      start: start,
      number: _i(j['number']),
      minutes: _i(j['duration_min']),
      status: _s(j['status']),
      tutorId: _s(j['tutor_id']),
      tutorName: _s(j['tutor_name']),
      studentName: _s(j['student_name']),
      subjectId: _s(j['subject_id']),
      hasNotes: j['has_notes'] == true,
      hasBoard: j['has_board'] == true,
      files: _i(j['files']),
    );
  }
}

class Workspace {
  const Workspace({this.lessons = const [], this.homework = const [], this.cardsTotal = 0, this.cardsDue = 0});
  final List<WorkspaceLesson> lessons;
  final List<Homework> homework;
  final int cardsTotal;
  final int cardsDue;

  static Workspace fromJson(Object? raw) {
    final j = raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};
    List<Map<String, dynamic>> rows(Object? v) => [for (final x in (v is List ? v : const [])) if (x is Map) Map<String, dynamic>.from(x)];
    final cards = j['cards'] is Map ? Map<String, dynamic>.from(j['cards'] as Map) : const <String, dynamic>{};
    return Workspace(
      lessons: rows(j['lessons']).map(WorkspaceLesson.fromJson).whereType<WorkspaceLesson>().toList(),
      homework: rows(j['homework']).map(Homework.fromJson).whereType<Homework>().toList(),
      cardsTotal: _i(cards['total']),
      cardsDue: _i(cards['due']),
    );
  }
}

/// One lesson's saved notes, board and files (lesson_saved).
class LessonSaved {
  const LessonSaved({this.notes = '', this.boardOps = const [], this.files = const []});
  final String notes;
  final List<Map<String, dynamic>> boardOps;

  /// [{path, name, kind}] of the lesson's files.
  final List<Map<String, dynamic>> files;

  bool get isEmpty => notes.trim().isEmpty && boardOps.isEmpty && files.isEmpty;

  static LessonSaved fromJson(Object? raw) {
    final j = raw is Map ? Map<String, dynamic>.from(raw) : const <String, dynamic>{};
    final board = j['board'] is Map ? Map<String, dynamic>.from(j['board'] as Map) : const <String, dynamic>{};
    return LessonSaved(
      notes: _s(j['notes']),
      boardOps: [for (final x in (board['ops'] is List ? board['ops'] as List : const [])) if (x is Map) Map<String, dynamic>.from(x)],
      files: [for (final x in (j['files'] is List ? j['files'] as List : const [])) if (x is Map) Map<String, dynamic>.from(x)],
    );
  }
}

// ─────────────────────────────────────────────────────────────── corrections in the chat (13.5)

/// A correction is a reply to the other person's text message whose text starts with this mark. An older
/// app shows it as a normal reply: the quoted message, then "✏️ the corrected text".
const correctionMark = '✏️ ';

bool isCorrection(String text, {int? replyTo}) => (replyTo ?? 0) > 0 && text.startsWith(correctionMark) && text.length > correctionMark.length;

String correctionBody(String text) => text.startsWith(correctionMark) ? text.substring(correctionMark.length) : text;

String makeCorrection(String corrected) => '$correctionMark${corrected.trim()}';

/// Short video clips recorded in the chat: one minute at most.
const clipMaxSeconds = 60;
