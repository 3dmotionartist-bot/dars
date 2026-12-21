import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Where lesson recording pieces wait on the phone until they are uploaded (deleted once the server has them).
Future<String> piecesDir() async {
  try {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/lesson-recordings');
    if (!await d.exists()) await d.create(recursive: true);
    return d.path;
  } catch (_) {
    return '';
  }
}

Future<Uint8List?> readFile(String path) async {
  try {
    final f = File(path);
    return await f.exists() ? await f.readAsBytes() : null;
  } catch (_) {
    return null;
  }
}

Future<void> deleteFile(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

Future<String> saveText(String name, String text) async {
  try {
    final dir = await piecesDir();
    if (dir.isEmpty) return '';
    final f = File('$dir/$name.json');
    await f.writeAsString(text, flush: true);
    return f.path;
  } catch (_) {
    return '';
  }
}
