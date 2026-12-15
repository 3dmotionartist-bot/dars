import '../data/backend.dart';
import '../l10n.dart';
import 'after_lesson.dart';

/// Batch 5: server calls for the one-tap rating (6.3), the profile stats (9.1) and the quality badges (9.2).
extension Batch5Backend on Backend {
  /// Stars alone (one tap), then badges and a comment later; what is left out (null) stays as it was.
  Future<Map<String, dynamic>> rateLesson(String lessonId, int stars, {List<String>? badges, String? comment}) async {
    final r = await db.rpc('rate_lesson', params: {
      'p_lesson': lessonId,
      'p_stars': stars,
      if (badges != null) 'p_badges': badges,
      if (comment != null) 'p_comment': comment,
    });
    return r is Map ? Map<String, dynamic>.from(r) : const {};
  }

  /// What the student already gave for a lesson (null = not rated).
  Future<Map<String, dynamic>?> myLessonReview(String lessonId) async {
    final r = await db.rpc('my_lesson_review', params: {'p_lesson': lessonId});
    return r is Map ? Map<String, dynamic>.from(r) : null;
  }

  /// Stats and badges of the tutors on a screen.
  Future<Map<String, TutorExtras>> tutorExtras(List<String> ids) async {
    if (ids.isEmpty) return const {};
    final r = await db.rpc('tutor_extras', params: {'p_ids': ids});
    return {
      for (final x in (r as List? ?? const []))
        if (x is Map) '${x['id']}': TutorExtras.fromRow(Map<String, dynamic>.from(x)),
    };
  }

  /// The badges a student can give, in the owner's order.
  Future<List<ReviewBadge>> reviewBadges() async {
    final rows = await db.from('review_badges').select('code, name_ar, name_en').eq('active', true).order('sort');
    return [for (final r in rows) ReviewBadge('${r['code']}', L('${r['name_ar']}', '${r['name_en']}'))];
  }
}
