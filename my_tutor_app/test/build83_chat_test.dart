// Build 83 (full app test, 17 Dec 2026): chat remarks, colour emoji, the camera check, the YouTube tab without a
// WebView, and «مساحتي» loading. Pure functions + source checks + small widget tests.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaDeviceInfo;
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/room/room_video.dart';
import 'package:my_tutor_app/screens/shared/chat_logic.dart';
import 'package:my_tutor_app/screens/shared/chat_screen.dart' show BlockedBanner;
import 'package:my_tutor_app/screens/shared/device_check_screen.dart' show uniqueDevices;
import 'package:my_tutor_app/theme.dart';
import 'package:my_tutor_app/widgets/media.dart' show ViewerKeys, closesViewer;
import 'package:my_tutor_app/workspace/workspace_logic.dart' show LessonSaved;
import 'package:my_tutor_app/workspace/workspace_screen.dart' show lessonSavedCache, lessonSavedCacheMax, rememberLessonSaved;

String _src(String path) => File(path).readAsStringSync();

Widget _app(Widget child, {String lang = 'en'}) => MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: child),
    );

MediaDeviceInfo _dev(String id, String label, {String kind = 'videoinput', String? group}) =>
    MediaDeviceInfo(deviceId: id, label: label, kind: kind, groupId: group);

void main() {
  group('Chat remark (a): a PDF keeps its name', () {
    test('a file message with its name shows and saves under that name', () {
      final m = Message(mine: true, text: 'Homework 3.pdf', time: DateTime(2026), type: MsgType.file, url: 'chat-files/u/c/1765000000000.pdf');
      expect(fileLabel(m, ar: false), 'Homework 3.pdf');
      expect(docFileName(m), 'Homework 3.pdf');
    });
    test('the app sends the picked name (the server must keep it: see the report)', () {
      expect(_src('lib/screens/shared/chat_screen.dart'), contains("name: f.name.isNotEmpty ? f.name : 'file.\$ext'"));
    });
  });

  group('Chat remark (b): voice notes and videos on Windows open in the computer\'s player, not Chrome', () {
    test('the saved copy has a clear name and the right type', () {
      expect(mediaFileName(voice: true, stored: 'voice-notes/u/c/1765000000000.m4a', id: 812), 'Dars-voice-812.m4a');
      expect(mediaFileName(voice: false, stored: 'chat-files/u/c/1765000000000.mp4', id: 77), 'Dars-video-77.mp4');
      expect(mediaFileName(voice: true, stored: 'https://x.supabase.co/a/b.webm?token=1', id: 5), 'Dars-voice-5.webm');
      expect(mediaFileName(voice: true, stored: 'voice-notes/u/c/noext'), startsWith('Dars-voice-'));
      expect(mediaFileName(voice: true, stored: 'voice-notes/u/c/noext'), endsWith('.m4a'));
      expect(mediaMime('Dars-voice-1.m4a'), 'audio/mp4');
      expect(mediaMime('Dars-video-1.mp4'), 'video/mp4');
      expect(mediaMime('Dars-video-1.webm'), 'video/webm');
      expect(mediaMime('x'), 'application/octet-stream');
    });
    test('the desktop downloads the file and opens it, the link only when that fails', () {
      final src = _src('lib/widgets/media.dart');
      expect(src, contains('Future<DocOpen> openInComputerPlayer('));
      expect(src, contains('await openDocument(url, fileName, mediaMime(fileName), kind: kind)'));
      expect(src, contains('openInComputerPlayer(url, mediaFileName(voice: true'));
      expect(src, contains(': _openOnComputer(context, m)'));
      // the voice note no longer goes straight to the browser
      expect(src, isNot(contains('if (mounted) setState(() => _busy = false);\n      await launchUrl(')));
    });
  });

  group('Chat remark (c): Esc closes a full-screen photo', () {
    test('Esc and Back close; other keys do not', () {
      expect(closesViewer(LogicalKeyboardKey.escape), isTrue);
      expect(closesViewer(LogicalKeyboardKey.browserBack), isTrue);
      expect(closesViewer(LogicalKeyboardKey.goBack), isTrue);
      expect(closesViewer(LogicalKeyboardKey.enter), isFalse);
      expect(closesViewer(LogicalKeyboardKey.space), isFalse);
    });
    testWidgets('pressing Esc in the viewer closes it', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ViewerKeys(child: Scaffold(body: Text('photo'))))),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('photo'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('photo'), findsNothing);
    });
    test('the photo and video viewers use it, with a close button', () {
      final src = _src('lib/widgets/media.dart');
      expect(RegExp(r'ViewerKeys\(').allMatches(src).length, greaterThanOrEqualTo(3)); // class + photo + video
      expect(src, contains("Key('photo-close')"));
    });
  });

  group('Chat remark (d): "You blocked this person" with Unblock', () {
    testWidgets('the banner says so in both languages and Unblock calls back', (tester) async {
      var unblocked = 0;
      await tester.pumpWidget(_app(BlockedBanner(onUnblock: () => unblocked++)));
      expect(find.text('You blocked this person. No messages or calls between you.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-unblock')));
      expect(unblocked, 1);
      await tester.pumpWidget(_app(BlockedBanner(onUnblock: () {}), lang: 'ar'));
      expect(find.text('لقد حظرت هذا الشخص. لا رسائل ولا مكالمات بينكما.'), findsOneWidget);
      expect(find.text('إلغاء الحظر'), findsOneWidget);
    });
    test('the chat shows it while the other person is blocked, and Unblock uses setBlocked', () {
      final src = _src('lib/screens/shared/chat_screen.dart');
      expect(src, contains('app.isBlocked(c.counterpartId!))\n            BlockedBanner(onUnblock: () => app.setBlocked(c.counterpartId!, false))'));
    });
  });

  group('Colour emoji on the laptop', () {
    test('the colour emoji fonts come after the app fonts everywhere the theme sets fonts', () {
      expect(emojiFontFallback, ['Segoe UI Emoji', 'Apple Color Emoji', 'Noto Color Emoji']);
      expect(appFontFallback.take(appFontFallback.length - 3), isNotEmpty);
      expect(appFontFallback.sublist(appFontFallback.length - 3), emojiFontFallback);
      final theme = buildTheme();
      expect(theme.textTheme.bodyMedium?.fontFamilyFallback, containsAll(emojiFontFallback));
      expect(_src('lib/theme.dart'), isNot(contains('fontFamilyFallback: AppFont.fallback')));
    });
    test('the web app uses colour emoji', () {
      expect(_src('tool/prepare_android.sh'), contains('useColorEmoji: true'));
    });
  });

  group('Camera check: each camera once', () {
    test('the same id, the same name, or the same phone camera name is listed once', () {
      final cams = uniqueDevices([
        _dev('1', 'Camera 1, Facing front, Orientation 270'),
        _dev('1', 'Camera 1, Facing front, Orientation 270'),
        _dev('0', 'Camera 0, Facing back, Orientation 90'),
        _dev('3', 'Camera 3, Facing front, Orientation 270'),
      ], camera: true);
      expect([for (final d in cams) d.deviceId], ['1', '0']);
      final pc = uniqueDevices([
        _dev('a', 'Integrated Webcam (0bda:5520)', group: 'g1'),
        _dev('b', 'Integrated Webcam (0bda:5520)', group: 'g2'),
        _dev('c', 'Logitech C920'),
      ], camera: true);
      expect([for (final d in pc) d.deviceId], ['a', 'c']);
      final mics = uniqueDevices([
        _dev('default', 'Default - Microphone (Realtek)', kind: 'audioinput'),
        _dev('communications', 'Communications - Microphone (Realtek)', kind: 'audioinput'),
        _dev('x1', 'Microphone (Realtek)', kind: 'audioinput'),
        _dev('x2', 'Headset (USB)', kind: 'audioinput'),
      ], camera: false);
      expect([for (final d in mics) d.deviceId], ['default', 'x2']);
      // nameless devices (no permission yet) are kept, one per id
      expect(uniqueDevices([_dev('a', ''), _dev('b', ''), _dev('a', '')], camera: true).length, 2);
    });
    test('the device check lists cameras and microphones through it', () {
      final src = _src('lib/screens/shared/device_check_screen.dart');
      expect(src, contains("_cams = uniqueDevices(all.where((d) => d.kind == 'videoinput').toList(), camera: true)"));
      expect(src, contains("_mics = uniqueDevices(all.where((d) => d.kind == 'audioinput').toList(), camera: false)"));
    });
  });

  group('YouTube tab on a device with no WebView', () {
    test('the message says it plainly in both languages, with Open on YouTube', () {
      expect(noPlayerText(ar: false, noWebView: true), startsWith("This device can't show videos inside Dars. Open it on YouTube."));
      expect(noPlayerText(ar: true, noWebView: true), startsWith('لا يستطيع هذا الجهاز عرض الفيديو داخل درس. افتحه في يوتيوب.'));
      expect(noPlayerText(ar: false, noWebView: true), contains('Android System WebView'));
      final src = _src('lib/room/room_video.dart');
      expect(src, contains("label: Text(ar ? 'افتح في يوتيوب' : 'Open on YouTube')"));
    });
    test('a player that never answers shows the message after a while instead of a blank tab', () {
      expect(playerStuckAfter, const Duration(seconds: 25));
      final src = _src('lib/room/room_video.dart');
      expect(src, contains('_stuckTimer = Timer(playerStuckAfter'));
      expect(src, contains('if (_inApp && _stuck)'));
      expect(src, contains('_noPlayer(ar, v, noWebView: _webView == false, stuck: true)')); // build 100: says WebView only when it is missing
      expect(src, contains('_heard = true;'));
    });
  });

  group('«مساحتي» opens faster', () {
    test('the three asks start together and the list shows first', () {
      final src = _src('lib/workspace/workspace_screen.dart');
      final cards = src.indexOf('final cardsF = Backend.I.reviewCards(');
      final results = src.indexOf('final resultsF = Backend.I.quizResultsOf(');
      final ws = src.indexOf('final ws = await Backend.I.studentWorkspace(');
      expect(cards, greaterThan(0));
      expect(results, greaterThan(cards));
      expect(ws, greaterThan(results)); // started before the first wait
      expect(src, isNot(contains('final cards = await Backend.I.reviewCards(')));
    });
    test('a lesson opened again shows at once from memory while the newest copy loads', () {
      lessonSavedCache.clear();
      for (var i = 0; i < lessonSavedCacheMax + 5; i++) {
        rememberLessonSaved('l$i', LessonSaved(notes: 'n$i'));
      }
      expect(lessonSavedCache.length, lessonSavedCacheMax);
      expect(lessonSavedCache.containsKey('l0'), isFalse);
      expect(lessonSavedCache['l${lessonSavedCacheMax + 4}']?.notes, 'n${lessonSavedCacheMax + 4}');
      rememberLessonSaved('l10', const LessonSaved(notes: 'new'));
      expect(lessonSavedCache.keys.last, 'l10');
      expect(lessonSavedCache['l10']?.notes, 'new');
      lessonSavedCache.clear();
      final src = _src('lib/workspace/workspace_screen.dart');
      expect(src, contains('final had = lessonSavedCache[widget.lesson.id];'));
    });
  });
}
