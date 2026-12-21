import 'dart:typed_data';

// The web keeps pieces in memory; nothing is written to a disk.
Future<String> piecesDir() async => '';
Future<Uint8List?> readFile(String path) async => null;
Future<void> deleteFile(String path) async {}
Future<String> saveText(String name, String text) async => '';
