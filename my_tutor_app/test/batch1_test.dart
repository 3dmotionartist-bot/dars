import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/safe_picker.dart';

Uint8List bytes(List<int> head, [int size = 64]) => Uint8List.fromList([...head, ...List.filled(size, 0)]);

void main() {
  group('Batch 1 (7.0): a second tap while the picker is open is ignored', () {
    test('only one picker at a time', () async {
      final open = Completer<String?>();
      final first = SafePicker.run(() => open.future);
      expect(SafePicker.busy, isTrue);
      expect(await SafePicker.run(() async => 'second'), isNull);
      open.complete('first');
      expect(await first, 'first');
      expect(SafePicker.busy, isFalse);
    });
    test('"already_active" from the plugin is not a crash', () async {
      expect(await SafePicker.run<String>(() async => throw PlatformException(code: 'already_active')), isNull);
      expect(SafePicker.busy, isFalse);
    });
    test('other errors still reach the screen', () async {
      await expectLater(SafePicker.run<String>(() async => throw PlatformException(code: 'camera_access_denied')), throwsA(isA<PlatformException>()));
    });
  });

  group('Batch 1 (1.6): what the picked file really is', () {
    test('reads the type from the bytes', () {
      expect(sniffMime(bytes([0xFF, 0xD8, 0xFF, 0xE0])), 'image/jpeg');
      expect(sniffMime(bytes([0x89, 0x50, 0x4E, 0x47])), 'image/png');
      expect(sniffMime(bytes('%PDF-1.7'.codeUnits)), 'application/pdf');
      expect(sniffMime(bytes([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, ...'WEBP'.codeUnits])), 'image/webp');
      expect(sniffMime(bytes([0, 0, 0, 0x18, ...'ftypheic'.codeUnits])), 'image/heic');
      expect(sniffMime(bytes([1, 2, 3])), '');
    });
    test('the extension follows the real type', () {
      expect(extForMime('application/pdf'), 'pdf');
      expect(extForMime('image/png'), 'png');
      expect(extForMime('image/jpeg'), 'jpg');
    });
    test('clear reasons instead of a silent refusal', () {
      expect(docProblem(bytes([0xFF, 0xD8, 0xFF]), ar: false), isNull);
      expect(docProblem(bytes('%PDF'.codeUnits), ar: false), isNull);
      expect(docProblem(Uint8List(0), ar: false), contains('empty'));
      expect(docProblem(bytes([0xFF, 0xD8, 0xFF], 10 * 1024 * 1024 + 1), ar: false), contains('10 MB'));
      expect(docProblem(bytes([0, 0, 0, 0x18, ...'ftypheic'.codeUnits]), ar: false), contains('Take a photo'));
      expect(docProblem(bytes([1, 2, 3]), ar: true), contains('PDF'));
    });
  });

  group('Batch 1: wiring', () {
    test('the documents screen offers camera, photo and PDF and shows the real reason', () {
      final s = File('lib/screens/tutor/tutor_documents_screen.dart').readAsStringSync();
      expect(s.contains("Key('doc-camera')"), isTrue);
      expect(s.contains("Key('doc-pdf')"), isTrue);
      expect(s.contains("Key('doc-problem')"), isTrue);
      expect(s.contains('docProblem(bytes, ar: ar)'), isTrue);
      expect(File('lib/state/app_state.dart').readAsStringSync().contains('Future<String?> addTutorDocumentWhy('), isTrue);
    });
    test('every picker in the app goes through SafePicker', () {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        for (final m in RegExp(r'(ImagePicker\(\)|picker|FilePicker\.platform)\.pick\w+\(').allMatches(src)) {
          final before = src.substring((m.start - 30).clamp(0, src.length), m.start);
          expect(before.contains('SafePicker.run(() =>'), isTrue, reason: '${f.path}: ${m.group(0)}');
        }
      }
    });
    test('the call never adds a missing track (crash 30 Nov) and "Join lesson" is never silent', () {
      final c = File('lib/screens/shared/live_call_screen.dart').readAsStringSync();
      expect(c.contains("if (stream == null || t.id == null) continue;"), isTrue);
      expect(c.contains("_note('addTrack', e);"), isTrue);
      final s = File('lib/state/app_state.dart').readAsStringSync();
      expect(s.contains("if (_inCall && !(_callRoute?.isActive ?? false))"), isTrue);
      expect(s.contains("'You are already in a call. End it first.'"), isTrue);
    });
  });
}
