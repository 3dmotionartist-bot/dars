import 'dart:async';

import 'package:supabase/supabase.dart' show FunctionException;

import '../data/backend.dart';

/// The AI lesson report draft (batch 10 item 14.5, with Google Gemini's free tier).
/// The edge function ai-lesson-draft writes the draft from the lesson's content only (no names) and saves it on
/// the lesson; the tutor edits it in the report screen. Nothing reaches the student until the tutor presses Send.
class AiDraftResult {
  /// The new draft, or null when it could not be made.
  final String? draft;

  /// Why it could not be made (see [aiDraftMessage]); null when [draft] is set.
  final String? error;

  /// Tries left for this lesson today (null when unknown).
  final int? triesLeft;
  const AiDraftResult({this.draft, this.error, this.triesLeft});
}

extension AiDraftBackend on Backend {
  /// Asks the server for a draft. [points] are the tutor's own quick notes (optional, up to 1000 letters).
  Future<AiDraftResult> aiLessonDraft(String lessonId, String points, {required bool ar}) async {
    try {
      final r = await db.functions
          .invoke('ai-lesson-draft', body: {'lesson_id': lessonId, 'points': points, 'lang': ar ? 'ar' : 'en'})
          .timeout(const Duration(seconds: 45));
      return aiDraftFromReply(r.status, r.data);
    } on FunctionException catch (e) {
      return aiDraftFromReply(e.status, e.details);
    } on TimeoutException {
      return const AiDraftResult(error: 'ai_failed');
    }
  }
}

/// Reads the edge function's reply. A function that is not deployed yet answers 404 with no code of ours.
AiDraftResult aiDraftFromReply(int status, dynamic data) {
  final m = data is Map ? data : const {};
  final draft = (m['draft'] as String?)?.trim() ?? '';
  final left = (m['tries_left'] as num?)?.toInt();
  if (status == 200 && draft.isNotEmpty) return AiDraftResult(draft: draft, triesLeft: left);
  final code = m['error'] is String ? m['error'] as String : (status == 404 ? 'not_configured' : 'ai_failed');
  return AiDraftResult(error: code, triesLeft: left);
}

/// What the tutor reads when no draft could be made.
String aiDraftMessage(String code, {required bool ar}) {
  switch (code) {
    case 'not_configured':
    case 'off':
      return ar ? 'مسودة الذكاء الاصطناعي غير مفعّلة بعد.' : 'The AI draft is not set up yet.';
    case 'consent':
      return ar ? 'تحتاج المسودة موافقة الطرفين من إعدادات الإشعارات في الحساب.' : 'The draft needs both sides to agree, in the account\'s notification settings.';
    case 'not_yet':
      return ar ? 'تُكتب المسودة بعد بدء الدرس.' : 'The draft can be written once the lesson has started.';
    case 'lesson_limit':
      return ar ? 'استُخدمت المحاولات الثلاث لهذا الدرس اليوم. جرّب غداً أو اكتب الملخص بنفسك.' : 'The three tries for this lesson are used up today. Try tomorrow or write the summary yourself.';
    case 'daily_limit':
    case 'busy':
      return ar ? 'الخدمة مزدحمة الآن. جرّب بعد قليل أو اكتب الملخص بنفسك.' : 'The service is busy now. Try again later or write the summary yourself.';
    case 'not_found':
      return ar ? 'لم يُعثر على الدرس.' : 'Lesson not found.';
    case 'sign_in':
      return ar ? 'سجّل الدخول أولاً.' : 'Sign in first.';
    default:
      return ar ? 'تعذّرت كتابة المسودة. جرّب مرة أخرى.' : 'The draft could not be written. Try again.';
  }
}

/// Session 2 leftovers (14): the words under the "AI draft of the lesson report" switch in Account. They said
/// the lesson audio is used and then deleted, but no audio is recorded or sent: only the lesson's written
/// content goes to Google (the same list the report screen shows), without names, numbers, e-mails or links.
String aiReportSwitchText({required bool ar}) => ar
    ? 'لا يُسجَّل صوت الدرس. تُرسل إلى Google محتويات الدرس فقط (المادة، الملاحظات، الخطة، المشاركة ونقاط المعلّم) بلا أسماء أو أرقام أو بريد أو روابط. يجب أن يوافق الطرفان، والمعلّم يراجع المسودة قبل الإرسال.'
    : 'No lesson audio is recorded. Only the lesson\'s content goes to Google (subject, notes, plan, participation and the tutor\'s points), without names, numbers, e-mails or links. Both sides must agree, and the tutor edits the draft before sending.';
