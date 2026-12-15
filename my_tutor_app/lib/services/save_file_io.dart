import 'dart:io';
import 'dart:typed_data';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Writes the file (the Downloads folder on a computer, the app's folder on a phone) and opens it.
Future<bool> saveAndOpenFile(Uint8List bytes, String fileName, String mime) async {
  Directory? dir;
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
  }
  dir ??= await getTemporaryDirectory();
  final f = File('${dir.path}${Platform.pathSeparator}$fileName');
  await f.writeAsBytes(bytes, flush: true);
  final r = await OpenFilex.open(f.path, type: mime);
  // the file is saved even when no app opened it (a computer without a PDF reader)
  return r.type == ResultType.done || Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}
