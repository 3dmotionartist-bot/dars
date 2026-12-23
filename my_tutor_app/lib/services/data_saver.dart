// 20 Dec 2026, item 9: data saver for weak internet. Kept on this device only (each phone or computer has its own
// choice). Tested in test/batch20dec_b_test.dart.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// off: normal calls. low: the camera video is sent at a lower quality. voice: voice + board only (no video
/// either way, the other side is asked to stop sending theirs too). With data saver on, nothing in a chat is
/// downloaded by itself (videos only load when tapped).
enum DataSaverMode { off, low, voice }

class DataSaver {
  static const _key = 'dars.data_saver';
  static const _usageKey = 'dars.last_lesson_data';
  static DataSaverMode mode = DataSaverMode.off;
  static bool _loaded = false;

  static DataSaverMode parse(String? s) => DataSaverMode.values.firstWhere((m) => m.name == s, orElse: () => DataSaverMode.off);

  static Future<DataSaverMode> load() async {
    if (_loaded) return mode;
    try {
      final p = await SharedPreferences.getInstance();
      mode = parse(p.getString(_key));
    } catch (_) {}
    _loaded = true;
    return mode;
  }

  static Future<void> set(DataSaverMode m) async {
    mode = m;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, m.name);
    } catch (_) {}
  }

  static bool get on => mode != DataSaverMode.off;

  /// Camera limits in kbit/s for [m], from the admin's normal limit [k] (600 by default): low = a quarter of it,
  /// at most 200, stepping down to 100 and 60 on a bad link.
  static List<int> cameraSteps(DataSaverMode m, int k) {
    if (m == DataSaverMode.off) return [k, (k / 2).round(), (k / 4).round()];
    final top = (k / 4).round().clamp(60, 200);
    return [top, (top / 2).round().clamp(40, 200), (top / 3).round().clamp(30, 200)];
  }

  /// Picture height for [m] (normal limit [h]): low sends at most 240 lines.
  static int capHeight(DataSaverMode m, int h) => m == DataSaverMode.low ? (h < 240 ? h : 240) : h;

  /// Test round 1 (X.16, 23 Dec): how much to shrink the camera picture before it is sent, so it has at most [cap]
  /// lines. [width] x [height] is what the camera really gives (some cameras ignore the size the app asks for:
  /// the tablet gave 640x360 with «lower video» on). 1.0 = send as it is.
  static double downScale(int width, int height, int cap) {
    final lines = width <= 0 || height <= 0 ? 0 : (width < height ? width : height);
    if (cap <= 0 || lines <= cap) return 1.0;
    return lines / cap;
  }

  static String label(DataSaverMode m, bool ar) => switch (m) {
        DataSaverMode.off => ar ? 'إيقاف' : 'Off',
        DataSaverMode.low => ar ? 'فيديو بجودة أقل' : 'Lower video quality',
        DataSaverMode.voice => ar ? 'صوت ولوح فقط' : 'Voice + board only',
      };

  // ---- data used in the last lesson ----
  static Future<void> saveLastLesson({required int bytes, required Duration length, DateTime? at}) async {
    if (bytes <= 0) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_usageKey, jsonEncode({'bytes': bytes, 'min': length.inMinutes, 'at': (at ?? DateTime.now()).toUtc().toIso8601String()}));
    } catch (_) {}
  }

  static Future<({int bytes, int minutes, DateTime at})?> lastLesson() async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_usageKey);
      if (s == null) return null;
      final m = jsonDecode(s) as Map<String, dynamic>;
      return (bytes: (m['bytes'] as num).toInt(), minutes: (m['min'] as num?)?.toInt() ?? 0, at: DateTime.parse(m['at'] as String).toLocal());
    } catch (_) {
      return null;
    }
  }
}

/// "42 MB" / "850 KB" / "1.3 GB".
String dataAmount(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(bytes < 10 * 1024 * 1024 ? 1 : 0)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}
