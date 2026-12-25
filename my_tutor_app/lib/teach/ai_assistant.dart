import 'dart:async';

import 'package:supabase/supabase.dart' show FunctionException;

import '../data/backend.dart';
import 'teach_logic.dart';

// Feature 8 (22 Dec 2026): the AI assistant for tutors — the plain logic and the two server calls.
// The edge function ai-assistant writes a draft from what the tutor typed only (names, numbers, e-mails and links
// taken out first) and gives it back. Nothing is saved on the server: a plan or a game opens in its editor for the
// tutor to check and save; homework and explanations are text the tutor edits and copies. Students and parents
// never see the assistant.

String _s(Object? v) => v == null ? '' : '$v';
int? _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v));

/// The four kinds of draft.
const aiKinds = ['plan', 'quiz', 'homework', 'explain'];

String aiKindName(String k, {required bool ar}) => switch (k) {
      'plan' => ar ? 'خطة درس' : 'Lesson plan',
      'quiz' => ar ? 'لعبة أو اختبار' : 'Game or test',
      'homework' => ar ? 'واجب' : 'Homework',
      _ => ar ? 'شرح مبسّط' : 'Explanation',
    };

/// May this tutor use it, and how many drafts are left today. Old servers have no ai_assistant_info: hidden.
class AiAssistInfo {
  const AiAssistInfo({this.enabled = false, this.reason = 'off', this.triesLeft = 0, this.daily = 0, this.paused = false, this.provider = ''});
  final bool enabled;

  /// Build 107 (3): 'gemini' or 'deepseek' (empty from servers before migration 062), for the tutor notice.
  final String provider;
  final String reason;
  final int triesLeft;
  final int daily;

  /// The monthly budget is used up.
  final bool paused;

  static AiAssistInfo fromJson(Object? raw) {
    final m = raw is Map ? raw : const {};
    return AiAssistInfo(
      enabled: m['enabled'] == true,
      reason: _s(m['reason']),
      triesLeft: _i(m['tries_left']) ?? 0,
      daily: _i(m['daily']) ?? 0,
      paused: m['paused'] == true,
      provider: _s(m['provider']),
    );
  }

  /// Demo mode (no server): on, so every screen can be tried.
  static const demo = AiAssistInfo(enabled: true, reason: '', triesLeft: 20, daily: 20, provider: 'gemini');
}

/// What the tutor asks for.
class AiAsk {
  AiAsk({required this.kind, required this.topic, this.subject = '', this.grade, this.notes = '', this.minutes = 60, this.count = 8, this.types = const ['mc', 'tf']});
  final String kind;
  final String topic;

  /// The subject's name as the tutor reads it (not an id).
  final String subject;
  final int? grade;
  final String notes;
  final int minutes;
  final int count;
  final List<String> types;

  Map<String, dynamic> toJson({required bool ar}) => {
        'kind': kind,
        'lang': ar ? 'ar' : 'en',
        'topic': topic.trim(),
        if (subject.trim().isNotEmpty) 'subject': subject.trim(),
        if (grade != null) 'grade': grade,
        if (notes.trim().isNotEmpty) 'notes': notes.trim(),
        if (kind == 'plan') 'minutes': minutes,
        if (kind == 'quiz') ...{'count': count, 'types': types},
      };

  /// What is missing before it can be sent, or null.
  String? problem({required bool ar}) {
    if (!aiKinds.contains(kind)) return ar ? 'اختر نوع المسودة' : 'Pick what to draft';
    if (topic.trim().isEmpty) return ar ? 'اكتب الموضوع' : 'Write the topic';
    if (topic.length > 200) return ar ? 'الموضوع طويل جداً' : 'The topic is too long';
    if (notes.length > 1000) return ar ? 'الملاحظات طويلة جداً' : 'The notes are too long';
    if (kind == 'quiz' && types.isEmpty) return ar ? 'اختر نوع سؤال واحداً على الأقل' : 'Pick at least one kind of question';
    return null;
  }
}

/// The answer: a draft, or why there is none.
class AiAssistResult {
  const AiAssistResult({this.kind = '', this.draft, this.error, this.triesLeft});
  final String kind;
  final Map<String, dynamic>? draft;
  final String? error;
  final int? triesLeft;

  String get title => _s(draft?['title']);

  /// Homework: the details. Explanation: the text.
  String get text => _s(draft?['details'] ?? draft?['text']);
}

extension AiAssistBackend on Backend {
  Future<AiAssistInfo> aiAssistantInfo() async {
    try {
      return AiAssistInfo.fromJson(await db.rpc('ai_assistant_info'));
    } catch (_) {
      return const AiAssistInfo(); // an older server, or offline: no assistant
    }
  }

  Future<AiAssistResult> aiAssist(AiAsk ask, {required bool ar}) async {
    try {
      final r = await db.functions.invoke('ai-assistant', body: ask.toJson(ar: ar)).timeout(const Duration(seconds: 75));
      return aiAssistFromReply(r.status, r.data);
    } on FunctionException catch (e) {
      return aiAssistFromReply(e.status, e.details);
    } on TimeoutException {
      return const AiAssistResult(error: 'timeout'); // Build 107 (2): said plainly, with Try again
    } catch (_) {
      return const AiAssistResult(error: 'ai_failed');
    }
  }
}

/// Reads the edge function's reply. A function that is not deployed yet answers 404 with no code of ours.
AiAssistResult aiAssistFromReply(int status, dynamic data) {
  final m = data is Map ? data : const {};
  final left = _i(m['tries_left']);
  final d = m['draft'];
  if (status == 200 && d is Map && d.isNotEmpty) {
    return AiAssistResult(kind: _s(m['kind']), draft: Map<String, dynamic>.from(d), triesLeft: left);
  }
  final code = m['error'] is String ? m['error'] as String : (status == 404 ? 'not_configured' : 'ai_failed');
  return AiAssistResult(error: code, triesLeft: left);
}

/// What the tutor reads when no draft could be made.
String aiAssistMessage(String code, {required bool ar}) {
  switch (code) {
    case 'not_configured':
    case 'off':
      return ar ? 'المساعد غير مفعّل بعد.' : 'The assistant is not set up yet.';
    case 'not_chosen':
    case 'not_tutor':
      return ar ? 'المساعد غير متاح لحسابك الآن.' : 'The assistant is not open to your account yet.';
    case 'daily_limit':
      return ar ? 'استخدمت كل مسودات اليوم. جرّب غداً.' : 'You have used today\'s drafts. Try again tomorrow.';
    case 'budget_limit':
      return ar ? 'المساعد متوقف حتى بداية الشهر القادم.' : 'The assistant is paused until next month.';
    case 'busy':
      return ar ? 'الخدمة مزدحمة الآن. جرّب بعد قليل.' : 'The service is busy now. Try again in a little while.';
    case 'timeout':
      return ar
          ? 'تأخّر الرد أكثر من دقيقة ولم تصل مسودة. اضغط «حاول مجدداً».'
          : 'No draft came back within a minute. Press Try again.';
    case 'sign_in':
      return ar ? 'سجّل الدخول أولاً.' : 'Sign in first.';
    case 'bad_request':
      return ar ? 'اكتب الموضوع ثم جرّب مجدداً.' : 'Write the topic, then try again.';
    default:
      return ar ? 'تعذّرت كتابة المسودة. جرّب مرة أخرى.' : 'The draft could not be written. Try again.';
  }
}

/// Build 107 (3): the fixed notice on top of the panel. [provider] is 'gemini', 'deepseek' or '' (unknown).
String aiAssistProviderName(String provider) => switch (provider) { 'deepseek' => 'DeepSeek', 'gemini' => 'Google Gemini', _ => '' };

String aiAssistNotice(String provider, {required bool ar}) {
  final who = aiAssistProviderName(provider);
  if (ar) {
    return 'ما تكتبه هنا يُرسَل إلى ${who.isEmpty ? 'خدمة ذكاء اصطناعي' : who}. لا تكتب أبداً اسم طالب أو رقم هاتفه أو أي معلومات شخصية عنه.';
  }
  return 'What you write is sent to ${who.isEmpty ? 'an AI service' : who}. Never write a student\'s name, phone or personal details.';
}

/// The line under the form: what is sent, and that the tutor checks everything.
String aiAssistNote({required bool ar}) => ar
    ? 'تُرسل إلى خدمة الذكاء الاصطناعي المادة والصف والموضوع وملاحظاتك فقط، بعد حذف الأسماء والأرقام والبريد والروابط. لا تكتب أسماء طلابك. المسودة قد تحتوي أخطاء: راجعها قبل أن يراها أي طالب. لا يُحفظ شيء حتى تحفظه أنت.'
    : 'Only the subject, school year, topic and your notes go to the AI service, with names, numbers, e-mails and links taken out. Don\'t write your students\' names. A draft can have mistakes: check it before any student sees it. Nothing is saved until you save it.';

/// A plan or game draft as an unsaved item for its editor (no id: saving makes a new one).
TeachItem aiDraftItem(String kind, Map<String, dynamic> draft, {String subjectId = '', int? grade}) => TeachItem(
      id: '',
      kind: kind,
      title: _s(draft['title']),
      subjectId: subjectId,
      grade: grade,
      body: kind == 'plan'
          ? {
              'steps': [
                for (final s in (draft['steps'] is List ? draft['steps'] as List : const []))
                  if (s is Map) {'id': newStepId(), 'title': _s(s['title']), 'min': _i(s['min']) ?? 10},
              ],
            }
          : {'questions': draft['questions'] is List ? draft['questions'] : const []},
    );

/// Demo mode (no server): a fixed draft of each kind, so the screens can be tried.
AiAssistResult demoAiDraft(AiAsk ask, {required bool ar}) {
  final topic = ask.topic.trim();
  final Map<String, dynamic> d = switch (ask.kind) {
    'plan' => {
        'title': topic,
        'steps': [
          {'title': ar ? 'مراجعة سريعة' : 'Quick review', 'min': 10},
          {'title': ar ? 'شرح الفكرة مع مثال' : 'Explain the idea with an example', 'min': 20},
          {'title': ar ? 'تمارين مع المعلّم' : 'Exercises together', 'min': 20},
          {'title': ar ? 'ملخص وواجب' : 'Summary and homework', 'min': 10},
        ],
      },
    'quiz' => {
        'title': topic,
        'questions': [
          {'t': 'tf', 'q': ar ? 'نصف + ربع = ثلاثة أرباع' : 'A half plus a quarter is three quarters', 'answer': true, 'why': ar ? 'نوحّد المقامات: 2/4 + 1/4.' : 'Same denominator: 2/4 + 1/4.'},
          {'t': 'mc', 'q': ar ? 'أي كسر أكبر؟' : 'Which fraction is larger?', 'choices': ['1/2', '1/3', '1/4'], 'answer': 0},
        ],
      },
    'homework' => {
        'title': topic,
        'details': ar ? '1. حلّ التمارين 1 إلى 5.\n2. اكتب مثالاً من عندك.' : '1. Do exercises 1 to 5.\n2. Write one example of your own.',
      },
    _ => {
        'title': topic,
        'text': ar ? 'الفكرة الأساسية…\nمثال محلول…\nخطأ شائع…' : 'The main idea…\nA worked example…\nA common mistake…',
      },
  };
  return AiAssistResult(kind: ask.kind, draft: d, triesLeft: 19);
}
