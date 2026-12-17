import 'dart:typed_data';

import '../data/backend.dart';
import '../room/room_files.dart' show safeFileName, roomMime;
import 'workspace_logic.dart';

/// Batch 9: server calls of the workspace (kept here so backend.dart does not grow).
extension WorkspaceBackend on Backend {
  // ---- notes and board of a lesson (13.4, 13.7)
  Future<void> saveLessonNotes(String lessonId, String body) => db.rpc('save_lesson_notes', params: {'p_lesson': lessonId, 'p_body': body});

  Future<void> saveLessonBoard(String lessonId, List<Map<String, dynamic>> ops) =>
      db.rpc('save_lesson_board', params: {'p_lesson': lessonId, 'p_doc': {'v': 2, 'ops': ops}});

  Future<LessonSaved> lessonSaved(String lessonId) async => LessonSaved.fromJson(await db.rpc('lesson_saved', params: {'p_lesson': lessonId}));

  // ---- the workspace
  Future<Workspace> studentWorkspace(String studentId) async =>
      Workspace.fromJson(await db.rpc('student_workspace', params: {'p_student': studentId}));

  // ---- review cards (13.6)
  Future<List<ReviewCard>> reviewCards(String studentId) async {
    final rows = await db
        .from('review_cards')
        .select('id, student_id, created_by, lesson_id, front, back, due_at, interval_days, ease, reps, lapses')
        .eq('student_id', studentId)
        .isFilter('archived_at', null)
        .order('due_at')
        .limit(2000);
    return [for (final r in rows) ReviewCard.fromJson(Map<String, dynamic>.from(r))].whereType<ReviewCard>().toList();
  }

  Future<String> addReviewCard({required String studentId, required String front, required String back, String? lessonId}) async =>
      '${await db.rpc('add_review_card', params: {'p_student': studentId, 'p_front': front, 'p_back': back, 'p_lesson': lessonId})}';

  Future<void> answerReviewCard(String cardId, Grade grade) => db.rpc('review_card', params: {'p_card': cardId, 'p_grade': grade.index});

  Future<void> archiveReviewCard(String cardId) => db.rpc('archive_review_card', params: {'p_card': cardId});

  // ---- homework (13.7, 14.4)
  Future<String> assignHomework({String? studentId, required String title, String details = '', DateTime? due, String? lessonId, bool beforeLesson = false}) async =>
      '${await db.rpc('assign_homework', params: {
            'p_student': studentId,
            'p_title': title,
            'p_details': details,
            'p_due': due?.toUtc().toIso8601String(),
            'p_lesson': lessonId,
            'p_kind': beforeLesson ? 'before_lesson' : 'homework',
          })}';

  Future<void> cancelHomework(String id) => db.rpc('cancel_homework', params: {'p_id': id});

  /// The task before this lesson, if the tutor gave one (null otherwise).
  /// Session 2 leftovers (13): one homework by id (a homework notice carries only its id). Null when it is
  /// gone or not mine to read.
  Future<Homework?> homeworkById(String id) async {
    final rows = await db.from('homework').select('*').eq('id', id).limit(1);
    return rows.isEmpty ? null : Homework.fromJson(Map<String, dynamic>.from(rows.first));
  }

  Future<Homework?> taskBeforeLesson(String lessonId) async {
    final rows = await db
        .from('homework')
        .select('*')
        .eq('lesson_id', lessonId)
        .eq('kind', 'before_lesson')
        .isFilter('cancelled_at', null)
        .limit(1);
    return rows.isEmpty ? null : Homework.fromJson(Map<String, dynamic>.from(rows.first));
  }

  /// Uploads one answer photo (or PDF) into my folder of this homework; returns the stored path.
  Future<String> uploadHomeworkFile(String homeworkId, String name, Uint8List bytes) =>
      upload('homework', '$homeworkId/${safeFileName(name)}', bytes, roomMime(name) ?? 'image/jpeg');

  Future<void> answerHomework(String id, String text, List<String> files) =>
      db.rpc('answer_homework', params: {'p_id': id, 'p_text': text, 'p_files': files});

  Future<void> reviewHomework(String id, String feedback) => db.rpc('review_homework', params: {'p_id': id, 'p_feedback': feedback});

  /// The bytes of a stored file (for the PDF download).
  Future<Uint8List?> storedBytes(String stored) async {
    final i = stored.indexOf('/');
    if (i <= 0) return null;
    try {
      return await db.storage.from(stored.substring(0, i)).download(stored.substring(i + 1));
    } catch (_) {
      return null;
    }
  }
}
