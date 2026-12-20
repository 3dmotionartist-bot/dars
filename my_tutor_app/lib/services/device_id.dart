import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Feature 4 (20 Dec 2026): an id for this phone, used only against invite-code abuse (a second account on the
/// same phone gets no discount; no reward when both accounts used one phone). The server keeps a hash of it.
///
/// Android: the phone's own app id (Settings.Secure.ANDROID_ID), which stays after the app is reinstalled.
/// Web and Windows: a random id kept on this device ('w:' / 'p:'), lost if the browser data is cleared.
class DeviceId {
  static const _ch = MethodChannel('dars/ring');
  static const _key = 'dars_device_id';
  static String? _cached;

  static Future<String?> get() async {
    if (_cached != null) return _cached;
    if (!kIsWeb) {
      try {
        final a = await _ch.invokeMethod<String>('deviceId').timeout(const Duration(seconds: 3));
        if (a != null && a.length >= 8) return _cached = 'a:$a';
      } catch (_) {/* Windows, or an older phone build: the saved id below */}
    }
    try {
      final p = await SharedPreferences.getInstance();
      var id = p.getString(_key);
      if (id == null || id.length < 8) {
        final r = Random.secure();
        id = '${kIsWeb ? 'w' : 'p'}:${List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
        await p.setString(_key, id);
      }
      return _cached = id;
    } catch (_) {
      return null;
    }
  }
}
