import 'package:shared_preferences/shared_preferences.dart';

/// Batch 3 (3.4): the app font, chosen in Admin → Settings ("app_font": "tajawal" or "plex").
/// The app reads it at start and uses it from the next opening; Tajawal when nothing can be read.
class AppFont {
  static const tajawal = 'tajawal';
  static const plex = 'plex';
  static const _key = 'dars_app_font';

  /// The font family the theme uses now.
  static String family = 'Tajawal';

  /// Batch 2-fix: the other bundled font draws the few signs the main one lacks
  /// (Tajawal has no → ← ↔ ✓; IBM Plex Sans Arabic has them).
  static List<String> get fallback => [family == 'Tajawal' ? 'IBMPlexSansArabic' : 'Tajawal'];

  /// The family for a setting value (anything unknown → Tajawal).
  static String familyOf(Object? value) => '$value'.replaceAll('"', '').trim().toLowerCase() == plex ? 'IBMPlexSansArabic' : 'Tajawal';

  /// Before the app starts: the font saved at the last start. On the web, "?font=plex" previews a font.
  static Future<void> load({Map<String, String> query = const {}}) async {
    final preview = query['font'];
    previewing = preview == tajawal || preview == plex;
    if (previewing) {
      family = familyOf(preview);
      return;
    }
    try {
      final p = await SharedPreferences.getInstance();
      family = familyOf(p.getString(_key));
    } catch (_) {
      family = 'Tajawal';
    }
  }

  /// A web "?font=" preview is shown: the server setting is not used.
  static bool previewing = false;

  /// Batch 3-fix (E.11): at start, the setting as it is on the server now, so a font chosen in Admin → Settings
  /// shows at the very next opening (it took two before). Waits at most [wait]; without an answer by then
  /// (slow or no internet) the saved font is used, and a late answer is kept for the opening after.
  static Future<void> fetchNow(Future<Object?> Function() read, {Duration wait = startWait}) async {
    if (previewing) return;
    final got = read().then<Object?>((v) async {
      await remember(v);
      return v;
    });
    try {
      final v = await got.timeout(wait);
      if (v != null) family = familyOf(v);
    } catch (_) {
      got.ignore(); // late or failed: the saved font stays for this opening
    }
  }

  /// How long the start waits for the font setting.
  static const startWait = Duration(milliseconds: 1500);

  /// The setting read from the server: kept for the next opening.
  static Future<void> remember(Object? value) async {
    if (value == null) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, familyOf(value) == 'IBMPlexSansArabic' ? plex : tajawal);
    } catch (_) {}
  }
}
