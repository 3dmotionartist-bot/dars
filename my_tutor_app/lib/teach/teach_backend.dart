import 'dart:typed_data';

import '../data/backend.dart';
import '../room/room_files.dart' show safeFileName, roomMime;
import 'teach_logic.dart';

/// Batch 11: server calls of the teaching tools (kept here so backend.dart does not grow).
extension TeachBackend on Backend {
  // ---- my items (tutors)
  Future<List<TeachItem>> myTeachItems([String? kind]) async => TeachItem.listOf(await db.rpc('my_teach_items', params: {'p_kind': kind}));

  Future<String> saveTeachItem(Map<String, dynamic> item) async => '${await db.rpc('save_teach_item', params: {'p_item': item})}';

  Future<void> archiveTeachItem(String id) => db.rpc('archive_teach_item', params: {'p_id': id});

  /// Tester 18 Dec: deletes a whole game, material or plan for good (its file too when nothing else uses it).
  /// One already sent as homework or with results is archived instead, so those stay. True = deleted.
  Future<bool> deleteTeachItem(String id) async {
    final r = await db.rpc('delete_teach_item', params: {'p_id': id});
    final m = r is Map ? r : const {};
    final f = m['file_path'];
    if (f is String && f.indexOf('/') > 0) {
      final i = f.indexOf('/');
      try {
        await db.storage.from(f.substring(0, i)).remove([f.substring(i + 1)]);
      } catch (_) {/* the item is gone; a file left behind is harmless */}
    }
    return m['deleted'] == true;
  }

  /// Sends it to the Dars team for the library; [rights] is 'own' (I wrote it) or 'official' (published for everyone).
  Future<void> shareTeachItem(String id, String rights) => db.rpc('share_teach_item', params: {'p_id': id, 'p_rights': rights});

  Future<void> unshareTeachItem(String id) => db.rpc('unshare_teach_item', params: {'p_id': id});

  // ---- the library
  Future<List<TeachItem>> libraryItems({String? kind, String? subject, int? grade, String? materialType, bool? levelTest, String? query}) async =>
      TeachItem.listOf(await db.rpc('library_items', params: {
        'p_kind': kind,
        'p_subject': subject,
        'p_grade': grade,
        'p_material_type': materialType,
        'p_level_test': levelTest,
        'p_query': query,
      }));

  Future<String> copyTeachItem(String id) async => '${await db.rpc('copy_teach_item', params: {'p_id': id})}';

  Future<void> reportTeachItem(String id, String reason) => db.rpc('report_teach_item', params: {'p_id': id, 'p_reason': reason});

  /// Uploads a material's file into my folder of the library bucket; returns "library/<me>/<key>/<name>".
  Future<String> uploadLibraryFile(String key, String name, Uint8List bytes) =>
      upload('library', '$key/${safeFileName(name)}', bytes, roomMime(name) ?? 'application/pdf');

  // ---- playing
  Future<QuizToPlay> quizForPlay(String itemId, {String? homeworkId}) async =>
      QuizToPlay.fromJson(await db.rpc('quiz_for_play', params: {'p_item': itemId, 'p_homework': homeworkId}));

  Future<QuizResult> submitQuiz(String itemId, List<Object?> answers, {String? homeworkId, DateTime? started}) async =>
      QuizResult.fromJson(await db.rpc('submit_quiz', params: {
        'p_item': itemId,
        'p_answers': answers,
        'p_homework': homeworkId,
        'p_started': started?.toUtc().toIso8601String(),
      }));

  Future<List<QuizResult>> quizResultsOf(String studentId) async => QuizResult.listOf(await db.rpc('quiz_results_of', params: {'p_student': studentId}));

  Future<String> assignQuizHomework(String studentId, String itemId, {DateTime? due}) async =>
      '${await db.rpc('assign_quiz_homework', params: {'p_student': studentId, 'p_item': itemId, 'p_due': due?.toUtc().toIso8601String()})}';

  // ---- each lesson's plan (tutor only)
  Future<LessonPlan> lessonPlan(String lessonId) async => LessonPlan.fromJson(await db.rpc('lesson_plan', params: {'p_lesson': lessonId}));

  Future<void> saveLessonPlan(String lessonId, List<PlanStep> steps) =>
      db.rpc('save_lesson_plan', params: {'p_lesson': lessonId, 'p_steps': [for (final s in steps) s.toJson()]});
}

/// A lesson's plan as the server keeps it, with the unfinished steps of the last lesson with this student.
class LessonPlan {
  LessonPlan({this.saved = false, this.steps = const [], this.carried = const [], this.carriedFromAt});
  final bool saved;
  final List<PlanStep> steps;
  final List<PlanStep> carried;
  final DateTime? carriedFromAt;

  static LessonPlan fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    return LessonPlan(
      saved: m['saved'] == true,
      steps: stepsOf(m['steps']),
      carried: stepsOf(m['carried']),
      carriedFromAt: m['carried_from_at'] == null ? null : DateTime.tryParse('${m['carried_from_at']}')?.toLocal(),
    );
  }
}
