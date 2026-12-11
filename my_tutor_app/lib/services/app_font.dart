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
    if (preview == tajawal || preview == plex) {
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

  /// The setting read from the server: kept for the next opening.
  static Future<void> remember(Object? value) async {
    if (value == null) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, familyOf(value) == 'IBMPlexSansArabic' ? plex : tajawal);
    } catch (_) {}
  }
}
