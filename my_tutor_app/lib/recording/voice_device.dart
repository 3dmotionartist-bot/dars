import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../services/platform_caps.dart';
import 'voice_device_stub.dart' if (dart.library.js_interop) 'voice_device_web.dart' as web;
import 'voice_files_stub.dart' if (dart.library.io) 'voice_files_io.dart' as files;

/// A finished piece of voice: a file on the phone (Android) or bytes (web).
class VoicePiece {
  const VoicePiece({this.file = '', this.bytes, required this.ms, required this.ext});
  final String file;
  final Uint8List? bytes;
  final int ms;
  final String ext;
}

/// Feature 7 (21 Dec 2026): records the call's own sound for a lesson recording.
/// kind "mic" = my voice (as the call sends it), "peer" = the other person's voice (as the call plays it).
/// Android: LessonRecorder.kt hooks the call's sound. Web: the browser records the call's own sound tracks.
/// The Windows app can't record: the other side records both voices then.
class VoiceDevice {
  static const _ch = MethodChannel('dars/ring');

  /// The longest the room waits for the phone's recorder to start (stop: twice this).
  static const recorderWait = Duration(seconds: 5);

  /// Whether this device can record its own voice in a lesson.
  static bool get canRecord => Caps.kind == AppKind.web || Caps.android;

  /// 'ok', 'unsupported' or 'error'. [localStream] / [remoteStream]: the call's streams (web only).
  static Future<String> start(String kind, {required String name, Object? localStream, Object? remoteStream}) async {
    if (!canRecord) return 'unsupported';
    try {
      if (kIsWeb) return await web.start(kind, kind == 'mic' ? localStream : remoteStream);
      final dir = await files.piecesDir();
      if (dir.isEmpty) return 'error';
      // Z.13 (23 Dec): never wait for ever on the phone's recorder (a stuck recorder must not hold up the room)
      return (await _ch.invokeMethod<String>('lrecStart', {'kind': kind, 'path': '$dir/$name.m4a'}).timeout(recorderWait)) ?? 'error';
    } catch (_) {
      return 'error';
    }
  }

  static Future<VoicePiece?> stop(String kind) async {
    try {
      if (kIsWeb) {
        final r = await web.stop(kind);
        return r == null ? null : VoicePiece(bytes: r.$1, ms: r.$2, ext: r.$3);
      }
      final m = await _ch.invokeMethod<Map<dynamic, dynamic>>('lrecStop', {'kind': kind}).timeout(recorderWait * 2);
      if (m == null || m['path'] is! String) return null;
      return VoicePiece(file: m['path'] as String, ms: (m['ms'] as num?)?.toInt() ?? 0, ext: 'm4a');
    } catch (_) {
      return null;
    }
  }

  /// The call's microphone is off: my voice pieces record silence (the web does this by itself).
  static Future<void> setMuted(bool muted) async {
    if (kIsWeb || !canRecord) return;
    try {
      await _ch.invokeMethod('lrecMute', {'muted': muted});
    } catch (_) {}
  }

  static Future<Uint8List?> readFile(String path) => kIsWeb || path.isEmpty ? Future.value(null) : files.readFile(path);
  static Future<void> deleteFile(String path) => kIsWeb || path.isEmpty ? Future.value() : files.deleteFile(path);

  /// A board log saved next to the voice pieces (Android), so it survives the app closing. '' on the web.
  static Future<String> saveText(String name, String text) => kIsWeb ? Future.value('') : files.saveText(name, text);
}
