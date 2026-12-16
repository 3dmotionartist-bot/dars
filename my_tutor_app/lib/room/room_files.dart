import 'dart:typed_data';

import '../data/backend.dart';

/// Batch 7 (13.3): one file of the lesson room (a PDF or a picture), as the server lists it.
class RoomFile {
  const RoomFile({required this.id, required this.path, required this.name, required this.pdf, this.pages, this.mine = false});
  final String id;

  /// "lesson-files/<uploader>/<lesson>/<name>"
  final String path;
  final String name;
  final bool pdf;
  final int? pages;
  final bool mine;

  static RoomFile? fromJson(Map<String, dynamic> j) {
    final id = '${j['id'] ?? ''}', path = '${j['path'] ?? ''}';
    if (id.isEmpty || !path.startsWith('lesson-files/')) return null;
    return RoomFile(
      id: id,
      path: path,
      name: '${j['name'] ?? ''}',
      pdf: j['kind'] == 'pdf',
      pages: (j['pages'] as num?)?.toInt(),
      mine: j['mine'] == true,
    );
  }
}

/// Session 1 (4): sent after a file is added, so the other side reloads the list (older apps ignore it).
const roomFilesChanged = <String, dynamic>{'o': 'files'};

/// The lesson id inside a lesson call room ("lesson-<id>"), or '' for any other room.
String lessonIdOfRoom(String room) => room.startsWith('lesson-') ? room.substring(7) : '';

/// The content type of a file name the room accepts (null: not a PDF or a picture).
String? roomMime(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.pdf')) return 'application/pdf';
  if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
  if (n.endsWith('.png')) return 'image/png';
  if (n.endsWith('.webp')) return 'image/webp';
  if (n.endsWith('.gif')) return 'image/gif';
  if (n.endsWith('.heic')) return 'image/heic';
  return null;
}

/// A storage name with only safe characters (the original name is kept in the list).
String safeFileName(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') : '';
  final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  return ext.isEmpty ? stamp : '$stamp.$ext';
}

/// Server calls of the lesson room (kept here so backend.dart does not grow for the room).
extension RoomBackend on Backend {
  Future<List<RoomFile>> lessonRoomFiles(String lessonId) async {
    final r = await db.rpc('lesson_room_files', params: {'p_lesson': lessonId});
    return [
      for (final x in (r is List ? r : const []))
        if (x is Map) RoomFile.fromJson(Map<String, dynamic>.from(x))
    ].whereType<RoomFile>().toList();
  }

  /// Uploads a file into my folder of the lesson and adds it to the room. Returns the stored path.
  Future<String> addLessonFile(String lessonId, String name, Uint8List bytes, {required bool pdf, int? pages}) async {
    final mime = roomMime(name) ?? (pdf ? 'application/pdf' : 'image/jpeg');
    final stored = await upload('lesson-files', '$lessonId/${safeFileName(name)}', bytes, mime);
    await db.rpc('add_lesson_file', params: {
      'p_lesson': lessonId,
      'p_path': stored,
      'p_name': name,
      'p_kind': pdf ? 'pdf' : 'image',
      'p_size': bytes.length,
      'p_pages': pages,
    });
    return stored;
  }

  /// Uploads a photo for the board (it is also listed with the lesson's files).
  Future<String> addBoardPhoto(String lessonId, String name, Uint8List bytes) => addLessonFile(lessonId, name, bytes, pdf: false);

  Future<void> markLessonRoom(String lessonId) => db.rpc('mark_lesson_room', params: {'p_lesson': lessonId});
}
