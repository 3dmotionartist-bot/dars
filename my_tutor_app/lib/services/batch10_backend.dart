import '../data/backend.dart';

/// Batch 10: server calls for duty hours (14.7), the participation meter (14.6) and the lesson report (14.5),
/// kept here so backend.dart does not grow.
extension Batch10Backend on Backend {
  // ---- duty hours for live help (14.7)
  Future<List<Map<String, dynamic>>> myDutyHours() async => List<Map<String, dynamic>>.from(
      await db.from('tutor_duty_slots').select('weekday, start_time, end_time').eq('tutor_id', uid!).order('weekday').order('start_time'));

  Future<void> setDutyHours(int tzOffset, List<Map<String, dynamic>> slots) =>
      db.rpc('set_duty_hours', params: {'p_tz_offset': tzOffset, 'p_slots': slots});

  /// How many tutors are ready now for this subject, and when the next duty period starts.
  Future<Map<String, dynamic>> liveHelpNow(String subject) async =>
      Map<String, dynamic>.from((await db.rpc('live_help_now', params: {'p_subject': subject})) as Map);

  // ---- participation meter (14.6), tutor only
  Future<void> saveLessonParticipation(String lessonId, String session, Map<String, dynamic> data) =>
      db.rpc('save_lesson_participation', params: {'p_lesson': lessonId, 'p_session': session, 'p_data': data});

  // ---- the lesson report screen (14.5 / 14.6)
  Future<Map<String, dynamic>> lessonReportInfo(String lessonId) async =>
      Map<String, dynamic>.from((await db.rpc('lesson_report_info', params: {'p_lesson': lessonId})) as Map);

  Future<void> setAiReportOk(bool ok) => db.rpc('set_ai_report_ok', params: {'p_ok': ok});

  Future<bool> myAiReportOk() async =>
      (await db.from('profiles').select('ai_report_ok').eq('id', uid!).maybeSingle())?['ai_report_ok'] == true;
}
