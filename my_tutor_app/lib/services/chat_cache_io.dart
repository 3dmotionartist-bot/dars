import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// One file per account in the app's private folder (other apps cannot read it). Removed at sign-out.
/// kind 'chats' = the chats (Round G3); 'lists' = the lessons and notifications (tester 18 Dec).
class ChatCache {
  static Future<File> _file(String uid, String kind) async {
    final dir = await getApplicationSupportDirectory();
    final safe = uid.replaceAll(RegExp(r'[^a-zA-Z0-9-]'), '');
    return File('${dir.path}/dars_${kind}_$safe.json');
  }

  static Future<void> save(String uid, Map<String, dynamic> data, {String kind = 'chats'}) async {
    try {
      final f = await _file(uid, kind);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({'v': 1, 'saved': DateTime.now().toUtc().toIso8601String(), ...data}), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> read(String uid, {String kind = 'chats'}) async {
    try {
      final f = await _file(uid, kind);
      if (!await f.exists()) return null;
      final m = jsonDecode(await f.readAsString());
      return m is Map<String, dynamic> && m['v'] == 1 ? m : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final dir = await getApplicationSupportDirectory();
      for (final e in dir.listSync()) {
        if (e is File && (e.path.contains('dars_chats_') || e.path.contains('dars_lists_'))) await e.delete();
      }
    } catch (_) {}
  }
}
