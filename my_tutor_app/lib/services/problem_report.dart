// 20 Dec 2026, item 10: "Report a problem". The rules that decide what is sent, tested in
// test/batch20dec_b_test.dart. The server blanks secrets again before saving (scrub_secrets).

/// Blanks anything that looks like a password, token or key, and e-mails, links and phone numbers.
String scrubSecrets(String s) {
  var t = s;
  t = t.replaceAllMapped(
      RegExp(r'(pass(word)?|pwd|token|secret|api[_-]?key|apikey|authorization|bearer|access[_-]?key|refresh[_-]?token)(["' "'" r']?\s*[:=]\s*|\s+)\S+',
          caseSensitive: false),
      (m) => '${m[1]} <hidden>');
  t = t.replaceAll(RegExp(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)?'), '<hidden>');
  t = t.replaceAll(RegExp(r'\b(sb_(publishable|secret)_|sk_|pk_)[A-Za-z0-9_-]+'), '<hidden>');
  t = t.replaceAll(RegExp(r'[A-Za-z0-9_-]{32,}'), '<hidden>');
  t = t.replaceAll(RegExp(r'[\w.+%-]+@[\w-]+\.[\w.-]+'), '<email>');
  t = t.replaceAll(RegExp(r'https?://\S+'), '<link>');
  t = t.replaceAll(RegExp(r'\+?\d[\d\s-]{6,}\d'), '<number>');
  return t;
}

/// What goes to the server with the user's line. Never a password, a token or the sign-in.
Map<String, dynamic> problemParams({
  required String body,
  required String place,
  String? shotPath,
  required int build,
  required String platform,
  required String device,
  required String network,
  required String lastError,
  String? lessonId,
}) =>
    {
      'p_body': scrubSecrets(body.trim()),
      'p_place': place == 'lesson_room' ? 'lesson_room' : 'account',
      if (shotPath != null && shotPath.isNotEmpty) 'p_shot': shotPath,
      'p_build': build,
      'p_platform': platform,
      'p_device': scrubSecrets(device),
      'p_network': network,
      if (lastError.trim().isNotEmpty) 'p_last_error': scrubSecrets(lastError.trim()),
      if (lessonId != null && lessonId.isNotEmpty) 'p_lesson': lessonId,
    };
