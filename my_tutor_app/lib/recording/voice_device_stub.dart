import 'dart:typed_data';

// Not the web: Android uses LessonRecorder.kt through the method channel.
Future<String> start(String kind, Object? stream) async => 'unsupported';
Future<(Uint8List, int, String)?> stop(String kind) async => null;
