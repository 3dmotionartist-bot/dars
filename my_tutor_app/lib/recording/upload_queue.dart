import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/backend.dart';
import 'recording_backend.dart';
import 'recording_logic.dart';
import 'voice_device.dart';

/// Feature 7 (21 Dec 2026): pieces of a lesson recording waiting to go up.
///
/// A piece is kept on the phone (Android: its file and this list in the app's settings) until the server has it,
/// then the file is deleted. A failed upload is tried again later (5 s, 15 s, 45 s … up to 10 minutes), also after
/// the app is opened again. The server takes pieces up to a day after the recording stopped; older ones are dropped
/// with their file. On the web the bytes stay in memory only.
class RecordingUploads {
  RecordingUploads({
    Future<void> Function(PendingPiece p, Uint8List bytes)? upload,
    Future<Uint8List?> Function(String file)? read,
    Future<void> Function(String file)? delete,
    int Function()? now,
    this.persist = true,
  })  : _upload = upload ?? ((p, b) => Backend.I.uploadRecordingPiece(p, b)),
        _read = read ?? VoiceDevice.readFile,
        _delete = delete ?? VoiceDevice.deleteFile,
        _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  static final RecordingUploads I = RecordingUploads();
  static const _key = 'dars_rec_pending';

  final Future<void> Function(PendingPiece p, Uint8List bytes) _upload;
  final Future<Uint8List?> Function(String file) _read;
  final Future<void> Function(String file) _delete;
  final int Function() _now;
  final bool persist;

  final List<PendingPiece> _pending = [];
  final Map<String, Uint8List> _bytes = {}; // web: the piece's bytes by its path
  final Map<String, int> _notBefore = {};
  bool _loaded = false;
  bool _running = false;
  Timer? _retry;

  /// How many pieces are still waiting (the room shows it while it is not zero).
  final ValueNotifier<int> waiting = ValueNotifier(0);

  List<PendingPiece> get pending => List.unmodifiable(_pending);

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    if (!persist) return;
    try {
      final s = (await SharedPreferences.getInstance()).getString(_key);
      if (s == null) return;
      for (final x in (jsonDecode(s) as List)) {
        final p = PendingPiece.fromJson(x);
        if (p != null && p.file.isNotEmpty && !_pending.any((q) => q.path == p.path)) _pending.add(p);
      }
    } catch (_) {}
    waiting.value = _pending.length;
  }

  Future<void> _save() async {
    waiting.value = _pending.length;
    if (!persist) return;
    try {
      final keep = [for (final p in _pending) if (p.file.isNotEmpty) p.toJson()];
      final prefs = await SharedPreferences.getInstance();
      if (keep.isEmpty) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, jsonEncode(keep));
      }
    } catch (_) {}
  }

  /// Adds a finished piece and starts uploading. [bytes]: the web's piece (no file).
  Future<void> add(PendingPiece p, {Uint8List? bytes}) async {
    await _load();
    if (_pending.any((q) => q.path == p.path)) return;
    _pending.add(p);
    if (bytes != null) _bytes[p.path] = bytes;
    await _save();
    unawaited(run());
  }

  /// Picks up what was left from before (call when the app opens and when a room opens).
  Future<void> resume() async {
    await _load();
    unawaited(run());
  }

  /// Uploads everything that is due. Returns how many went up.
  Future<int> run() async {
    if (_running) return 0;
    _running = true;
    var sent = 0;
    try {
      await _load();
      for (final p in List.of(_pending)) {
        final now = _now();
        if (pieceTooOld(p, now)) {
          await _drop(p);
          continue;
        }
        if ((_notBefore[p.path] ?? 0) > now) continue;
        final bytes = _bytes[p.path] ?? await _read(p.file);
        if (bytes == null || bytes.isEmpty) {
          await _drop(p); // the file is gone: nothing to send
          continue;
        }
        try {
          await _upload(p, bytes);
          await _drop(p);
          sent++;
        } catch (_) {
          p.tries++;
          _notBefore[p.path] = now + retryAfter(p.tries - 1).inMilliseconds;
          await _save();
        }
      }
    } finally {
      _running = false;
    }
    _scheduleNext();
    return sent;
  }

  Future<void> _drop(PendingPiece p) async {
    _pending.removeWhere((q) => q.path == p.path);
    _bytes.remove(p.path);
    _notBefore.remove(p.path);
    if (p.file.isNotEmpty) await _delete(p.file);
    await _save();
  }

  void _scheduleNext() {
    _retry?.cancel();
    if (_pending.isEmpty) return;
    final now = _now();
    var soonest = -1;
    for (final p in _pending) {
      final t = _notBefore[p.path] ?? now;
      if (soonest < 0 || t < soonest) soonest = t;
    }
    final wait = Duration(milliseconds: (soonest - now).clamp(1000, 600000));
    _retry = Timer(wait, () => unawaited(run()));
  }

  @visibleForTesting
  void dispose() {
    _retry?.cancel();
  }
}
