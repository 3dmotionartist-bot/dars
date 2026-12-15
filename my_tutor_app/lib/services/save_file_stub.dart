import 'dart:typed_data';

/// No file system here: nothing is saved.
Future<bool> saveAndOpenFile(Uint8List bytes, String fileName, String mime) async => false;
