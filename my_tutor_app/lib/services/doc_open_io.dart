import 'dart:io';
import 'dart:typed_data';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'file_safety.dart';

/// Downloads a chat document, voice note or video into the app's cache and opens it in a viewer app (PDF
/// reader, Word, the computer's player, ...). 18 Dec (review 1): only a known kind of file whose first bytes fit
/// its extension is opened, never a program: [DocOpen.blocked] then, and the caller must not open the link either.
/// [DocOpen.failed] when it could not be downloaded or no app opens it — the caller then opens the link.
Future<DocOpen> openDocument(String url, String fileName, String mime, {required ChatFileKind kind}) async {
  final ext = fileExt(fileName);
  if (!fileTypeAllowed(ext, kind)) return DocOpen.blocked;
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/${stripBidi(fileName)}');
  if (!await f.exists() || await f.length() == 0) {
    final client = HttpClient();
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) return DocOpen.failed;
      await res.pipe(f.openWrite());
    } finally {
      client.close();
    }
  }
  final raf = await f.open();
  final Uint8List head;
  try {
    head = await raf.read(64);
  } finally {
    await raf.close();
  }
  if (!bytesFitExt(head, ext)) {
    try {
      await f.delete();
    } catch (_) {}
    return DocOpen.blocked;
  }
  final r = await OpenFilex.open(f.path, type: mime);
  return r.type == ResultType.done ? DocOpen.opened : DocOpen.failed;
}
