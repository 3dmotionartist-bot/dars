/// Batch 3 (3.2): the password rules and the reset-link reading, as plain functions (unit-tested).
library;

/// New passwords (sign-up, reset, change): at least 8 characters. Signing in still accepts the older
/// 6-character passwords.
const minNewPassword = 8;
const minSignInPassword = 6;

/// Why a new password cannot be saved yet ('' when it can). Keys of the app's texts.
String newPasswordProblem(String password, String again) {
  if (password.length < minNewPassword) return 'pw_too_short';
  if (password != again) return 'pw_not_same';
  return '';
}

/// What a link opened in the web app says about a password reset.
enum RecoveryLink { none, ok, expired, failed }

/// Supabase sends the reset link back as ".../app/#access_token=…&type=recovery", or with
/// "#error=…&error_code=otp_expired" when the link is old or used.
RecoveryLink recoveryLinkOf(Uri url) {
  final f = url.fragment;
  if (f.isEmpty) return RecoveryLink.none;
  Map<String, String> q;
  try {
    q = Uri.splitQueryString(f.startsWith('/') ? f.substring(1) : f);
  } catch (_) {
    return RecoveryLink.none;
  }
  if (q['type'] == 'recovery' && (q['access_token'] ?? '').isNotEmpty) return RecoveryLink.ok;
  final code = q['error_code'] ?? '';
  if (code.isNotEmpty || (q['error'] ?? '').isNotEmpty) {
    return code == 'otp_expired' || (q['error_description'] ?? '').toLowerCase().contains('expired')
        ? RecoveryLink.expired
        : RecoveryLink.failed;
  }
  return RecoveryLink.none;
}

/// A phone-only account (signs in with a code) has no password yet: it needs an email first.
bool needsEmailForPassword(String? email) => email == null || !email.contains('@');
