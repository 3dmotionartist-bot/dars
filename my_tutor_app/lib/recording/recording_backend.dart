import 'dart:typed_data';

import 'package:supabase/supabase.dart' show FileOptions;

import '../data/backend.dart';
import 'recording_logic.dart';

/// Feature 7 (21 Dec 2026): server calls for lesson recording, kept here so backend.dart does not grow.
extension RecordingBackend on Backend {
  static const bucket = 'lesson-recordings';

  Future<bool> recordingEnabled() async {
    final v = await setting('recording_enabled');
    return v == true || v == 'true';
  }

  Future<RecState> recordingState(String lessonId) async {
    final sent = DateTime.now().millisecondsSinceEpoch;
    final r = await db.rpc('lesson_recording_state', params: {'p_lesson': lessonId});
    return RecState.fromJson(r, sentAtMs: sent, gotAtMs: DateTime.now().millisecondsSinceEpoch);
  }

  Future<RecState> setRecordingConsent(String lessonId, bool agree) async {
    final sent = DateTime.now().millisecondsSinceEpoch;
    final r = await db.rpc('set_lesson_recording_consent', params: {'p_lesson': lessonId, 'p_agree': agree});
    return RecState.fromJson(r, sentAtMs: sent, gotAtMs: DateTime.now().millisecondsSinceEpoch);
  }

  /// (recording id, its start on the server)
  Future<(String, DateTime)> startRecording(String lessonId) async {
    final r = await db.rpc('start_lesson_recording', params: {'p_lesson': lessonId});
    final m = r is Map ? r : const {};
    return ('${m['id']}', DateTime.tryParse('${m['started_at'] ?? ''}') ?? DateTime.now());
  }

  Future<void> stopRecording(String recordingId) async {
    await db.rpc('stop_lesson_recording', params: {'p_recording': recordingId});
  }

  /// Uploads one piece, then lists it on the server (the server checks the file is there).
  Future<void> uploadRecordingPiece(PendingPiece p, Uint8List bytes) async {
    try {
      await db.storage.from(bucket).uploadBinary(p.path, bytes, fileOptions: FileOptions(contentType: p.mime, upsert: false));
    } catch (e) {
      // already uploaded by an earlier try whose answer was lost: go on and list it
      if (!'$e'.contains('already exists') && !'$e'.contains('Duplicate') && !'$e'.contains('409')) rethrow;
    }
    await db.rpc('add_lesson_recording_part', params: {
      'p_recording': p.recordingId,
      'p_kind': p.kind,
      'p_seq': p.seq,
      'p_path': p.path,
      'p_offset_ms': p.offsetMs,
      'p_duration_ms': p.durationMs,
      'p_bytes': bytes.length,
      'p_mime': p.mime,
    });
  }

  Future<List<Map<String, dynamic>>> myRecordings({String? lessonId}) async {
    final r = await db.rpc('my_lesson_recordings', params: {'p_lesson': lessonId});
    return [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)];
  }

  /// (pieces, the server's start-to-stop length in ms)
  Future<(List<RecPiece>, int)> recordingPieces(String recordingId) async {
    final r = await db.rpc('lesson_recording_parts', params: {'p_recording': recordingId});
    final m = r is Map ? r : const {};
    final pieces = [for (final x in (m['parts'] is List ? m['parts'] as List : const [])) RecPiece.fromJson(x)].whereType<RecPiece>().toList();
    final a = DateTime.tryParse('${m['started_at'] ?? ''}'), b = DateTime.tryParse('${m['stopped_at'] ?? ''}');
    return (pieces, a == null || b == null ? 0 : b.difference(a).inMilliseconds);
  }

  /// A link to one piece that works for an hour.
  Future<String> recordingPieceUrl(String path) => db.storage.from(bucket).createSignedUrl(path, 3600);

  Future<Uint8List> recordingPieceBytes(String path) => db.storage.from(bucket).download(path);

  Future<void> deleteRecording(String recordingId) async {
    await db.rpc('delete_lesson_recording', params: {'p_recording': recordingId});
  }

  /// The parent's "Allow lesson recordings" for one linked child.
  Future<bool> childRecordingPermission(String studentId) async => (await db.rpc('child_recording_permission', params: {'p_student': studentId})) == true;
  Future<bool> setChildRecordingPermission(String studentId, bool allow) async =>
      (await db.rpc('set_child_recording_permission', params: {'p_student': studentId, 'p_allow': allow})) == true;
}
