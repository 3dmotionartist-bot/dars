/// Backend connection.
///
/// Leave both values empty → the app runs in DEMO mode with sample data (no account needed).
/// Fill them → the app uses your real Supabase backend: real sign-in, tutors, bookings, chat,
/// live help and payments, all visible in the admin dashboard.
///
/// Where to find them: Supabase → Project Settings → API → "Project URL" and "anon public" key.
/// The anon key is safe to ship inside the app — every rule is enforced by the database.
///
/// You can also pass them at build time instead of editing this file:
///   flutter build apk --dart-define=SUPABASE_URL=https://xxxx.supabase.co --dart-define=SUPABASE_ANON_KEY=eyJ...
class DarsConfig {
  // ▼ Paste your values here (or leave empty for demo mode).
  static const _url = 'https://upfaylwpfnqplmqqngoj.supabase.co';
  static const _anonKey = 'sb_publishable_e4P1x5mV9AWkdWJGJKfvXg_W5_6ex2h';

  static const _envUrl = String.fromEnvironment('SUPABASE_URL');
  static const _envKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const supabaseUrl = _envUrl != '' ? _envUrl : _url;
  static const supabaseAnonKey = _envKey != '' ? _envKey : _anonKey;

  /// How the sign-in code is sent to phones: 'sms' or 'whatsapp' (needs Twilio WhatsApp in Supabase Auth).
  static const otpChannel = String.fromEnvironment('OTP_CHANNEL', defaultValue: 'sms');

  /// Length of the sign-in code Supabase sends (6 by default).
  static const otpLength = 6;

  /// The website (Terms, Privacy and other pages).
  static const siteUrl = 'https://3dmotionartist-bot.github.io/dars/';
  static String legalUrl(String doc, String lang) => '$siteUrl$lang/legal/$doc/';

  /// Voice / video call page (published with the website). Calls open there in the phone's browser.
  /// Batch 3 (3.2): password-reset links open the web app (works on a phone and a laptop).
  static const webAppUrl = '${siteUrl}app/';

  static const callPageUrl = 'https://3dmotionartist-bot.github.io/dars/call/';

  /// Build number set by the build server (--dart-define=DARS_BUILD=<run number>); 0 for local / older builds.
  static const build = int.fromEnvironment('DARS_BUILD');

  /// App version shown in Account (test 1d): "1.0.0 (69)" with the build number, "1.0.0" for local builds.
  static const versionName = '1.0.0';
  static String versionText([int b = build]) => b > 0 ? '$versionName ($b)' : versionName;

  /// Latest Android app files, attached to every GitHub release: Dars-arm64.apk (most phones),
  /// Dars-arm32.apk (older 32-bit phones) and Dars.apk (works on all, larger).
  /// (Builds up to 25 downloaded https://3dmotionartist-bot.github.io/dars/Dars.apk; that copy was removed in Round H6.)
  static const apkBase = 'https://github.com/3dmotionartist-bot/dars/releases/latest/download/';
  static const apkUrl = '${apkBase}Dars.apk';

  /// Round W: the Windows installer, attached to the same releases.
  static const windowsSetupUrl = '${apkBase}Dars-Setup.exe';

  /// The file that fits a phone with these processor types (Android Build.SUPPORTED_ABIS, best first).
  /// Version numbers: arm32 file 1000 + build, arm64 file 2000 + build, all-phones file 3000 + build.
  /// Android refuses a lower number over a higher one, so a phone that has the all-phones file
  /// ([installedCode] 3000 or more) keeps getting the all-phones file.
  static String apkUrlFor(List<String> abis, {int installedCode = 0}) {
    if (installedCode >= 3000) return apkUrl;
    for (final a in abis) {
      if (a == 'arm64-v8a') return '${apkBase}Dars-arm64.apk';
      if (a == 'armeabi-v7a') return '${apkBase}Dars-arm32.apk';
    }
    return apkUrl;
  }

  static bool get live => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
