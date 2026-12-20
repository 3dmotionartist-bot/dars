import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:my_tutor_app/services/data_saver.dart';
import 'package:my_tutor_app/services/problem_report.dart';
import 'package:my_tutor_app/services/tutor_link.dart';
import 'package:my_tutor_app/widgets/data_saver_ui.dart';
import 'package:my_tutor_app/widgets/tutor_start.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  group('20 Dec item 7: tutor profile link', () {
    const id = '2f1d0c3e-5a6b-4c7d-8e9f-0a1b2c3d4e5f';
    test('the link is the public page with the tutor id', () {
      expect(tutorShareLink(id), 'https://3dmotionartist-bot.github.io/dars/tutor/?id=$id');
    });
    test('links that open the app or the web app give the tutor id; anything else gives none', () {
      expect(tutorIdFromLink(Uri.parse(tutorShareLink(id))), id);
      expect(tutorIdFromLink(Uri.parse('dars://tutor?id=$id')), id);
      expect(tutorIdFromLink(Uri.parse('https://3dmotionartist-bot.github.io/dars/app/?tutor=$id')), id);
      expect(tutorIdFromLink(Uri.parse('https://3dmotionartist-bot.github.io/dars/call/?room=abcd-efgh')), isNull);
      expect(tutorIdFromLink(Uri.parse('https://evil.example/dars/tutor/?id=$id')), isNull, reason: 'another site');
      expect(tutorIdFromLink(Uri.parse('dars://tutor?id=not-an-id')), isNull);
      expect(tutorIdFromLink(null), isNull);
    });
    test('the shared message has the name, subjects and the link, and nothing else', () {
      final ar = tutorShareText(name: 'سارة', subjects: ['الرياضيات', 'الفيزياء'], ar: true, link: 'L');
      expect(ar, contains('سارة'));
      expect(ar, contains('الرياضيات، الفيزياء'));
      expect(ar.endsWith('L'), isTrue);
      final en = tutorShareText(name: 'Sara', subjects: const [], ar: false, link: 'L');
      expect(en, "I'm Sara, a tutor on Dars. Book a lesson with me here:\nL");
      expect(whatsappShareUrl('a b'), 'https://wa.me/?text=a%20b');
      expect(facebookShareUrl('https://x.y/?id=1'), startsWith('https://www.facebook.com/sharer/sharer.php?u=https%3A%2F%2F'));
    });
    test('Android opens the tutor link in the app; the app opens the tutor page', () {
      final prep = _src('tool/prepare_android.sh');
      expect(prep, contains('android:pathPrefix="/dars/tutor"'));
      expect(prep, contains('android:host="tutor"'));
      expect(_src('android_src/MainActivity.kt'), contains('(data.path ?: "").contains("/tutor")'));
      final state = _src('lib/state/app_state.dart');
      expect(state, contains('final tutorId = tutorIdFromLink(u);'));
      expect(state, contains('TutorProfileScreen(tutor: t)'));
      expect(_src('lib/services/media_bridge_web.dart'), contains("q['tutor']"));
    });
    test('the public page shows no phone or contact and has a link preview', () {
      final page = _src('../my_tutor_tutor/index.html');
      expect(page, contains('property="og:image"'));
      expect(page, contains('public_tutor_card'));
      expect(page.toLowerCase().contains('phone'), isFalse);
      expect(page, contains('Book in Dars'));
      expect(_src('../.github/workflows/build.yml'), contains('cp -r src/my_tutor_tutor _site/tutor'));
    });
    test('the share card is on the tutor home (approved tutors)', () {
      final home = _src('lib/screens/tutor/tutor_dashboard_screen.dart');
      expect(home, contains("key: const Key('share-profile')"));
      expect(home, contains("app.tutorVerification == 'approved'"));
    });
  });

  group('20 Dec item 8: tutor start checklist', () {
    test('six steps in order, each opens its screen', () {
      expect(tutorStartSteps.map((s) => s.$1), ['photo', 'bio', 'subjects', 'documents', 'hours', 'room']);
      final src = _src('lib/widgets/tutor_start.dart');
      for (final s in ["'documents' => const TutorDocumentsScreen()", "'hours' => const WorkingHoursScreen()", "'room' => LessonRoomScreen.practiceRoom", '_ => const EditProfileScreen()']) {
        expect(src, contains(s));
      }
      expect(_src('lib/screens/tutor/tutor_dashboard_screen.dart'), contains('const TutorChecklistCard()'));
      expect(_src('lib/screens/tutor/tutor_dashboard_screen.dart'), contains('app.markRoomTried();'));
    });
  });

  group('20 Dec item 9: data saver', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));
    test('off by default, kept on the device', () async {
      DataSaver.mode = DataSaverMode.off;
      expect(DataSaver.parse(null), DataSaverMode.off);
      await DataSaver.set(DataSaverMode.low);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('dars.data_saver'), 'low');
      expect(DataSaver.parse('voice'), DataSaverMode.voice);
    });
    test('lower video: smaller limits and picture; off keeps the admin limits', () {
      expect(DataSaver.cameraSteps(DataSaverMode.off, 600), [600, 300, 150]);
      final low = DataSaver.cameraSteps(DataSaverMode.low, 600);
      expect(low.first, 150);
      expect(low.every((k) => k <= 200), isTrue);
      expect(DataSaver.capHeight(DataSaverMode.low, 480), 240);
      expect(DataSaver.capHeight(DataSaverMode.off, 480), 480);
    });
    test('voice + board only starts the call without video on both sides', () {
      final call = _src('lib/screens/shared/live_call_screen.dart');
      expect(call, contains('if (m == DataSaverMode.voice) _weak = true;'));
      expect(call, contains("if (_weak) _send('weak', {'on': true});"));
      expect(call, contains('static void setDataSaver(GlobalKey key, DataSaverMode m)'));
      expect(_src('lib/room/lesson_room_screen.dart'), contains('LiveCallScreen.setDataSaver(_callKey, m);'));
    });
    test('chat videos only load when tapped (no player in the bubble)', () {
      final media = _src('lib/widgets/media.dart');
      final bubble = media.substring(media.indexOf('class ChatVideo'), media.indexOf('/// Build 83: the Windows app opens a chat video'));
      expect(bubble.contains('VideoPlayerController'), isFalse);
      expect(bubble, contains('onTap:'));
    });
    test('the data used in the last lesson is kept and shown in Account', () async {
      await DataSaver.saveLastLesson(bytes: 42 * 1024 * 1024, length: const Duration(minutes: 35));
      final l = await DataSaver.lastLesson();
      expect(l!.bytes, 42 * 1024 * 1024);
      expect(l.minutes, 35);
      expect(dataAmount(l.bytes), '42 MB');
      expect(dataAmount(850 * 1024), '850 KB');
      expect(dataAmount(3 * 1024 * 1024 * 1024 ~/ 2), '1.5 GB');
      expect(_src('lib/screens/shared/account_screen.dart'), contains('const DataSaverRows()'));
      expect(_src('lib/screens/shared/live_call_screen.dart'), contains("if (!widget.room.startsWith('lesson-') || start == null) return;"));
    });
  });

  group('20 Dec item 10: report a problem', () {
    test('passwords, tokens and keys never leave the phone', () {
      final s = scrubSecrets('login failed password=hunter2 token: abc.def Bearer xyz '
          'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig sb_publishable_e4P1x5mV9AWk mail me a@b.co +963 933 123 456');
      for (final bad in ['hunter2', 'abc.def', 'xyz', 'eyJ', 'sb_publishable', 'a@b.co', '933 123']) {
        expect(s.contains(bad), isFalse, reason: bad);
      }
      expect(s, startsWith('login failed password <hidden>'));
    });
    test('what is sent: the line, place, build, device, network, last error; a screenshot only when chosen', () {
      final p = problemParams(body: ' froze ', place: 'lesson_room', build: 91, platform: 'android', device: 'Xiaomi Redmi', network: 'wifi', lastError: '', lessonId: 'L1');
      expect(p['p_body'], 'froze');
      expect(p['p_place'], 'lesson_room');
      expect(p.containsKey('p_shot'), isFalse);
      expect(p.containsKey('p_last_error'), isFalse);
      expect(p['p_lesson'], 'L1');
      expect(problemParams(body: 'x', place: 'other', build: 1, platform: 'web', device: '', network: '', lastError: 'e', shotPath: 'u/x.png')['p_place'], 'account');
    });
    test('in Account and in the lesson room; the screenshot is taken of the screen, before the sheet opens', () {
      expect(_src('lib/screens/shared/account_screen.dart'), contains('showReportProblem(context)'));
      expect(_src('lib/room/lesson_room_screen.dart'), contains("place: 'lesson_room'"));
      final sheet = _src('lib/screens/shared/report_problem_sheet.dart');
      expect(sheet.indexOf('final shot = await captureScreen();') < sheet.indexOf('showModalBottomSheet'), isTrue);
      expect(_src('lib/main.dart'), contains('RepaintBoundary(key: problemShotKey'));
      expect(_src('lib/state/app_state.dart'), contains('lastError: CrashReport.lastError'));
    });
  });

  testWidgets('20 Dec item 9: the data-saver sheet offers the three choices', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => Scaffold(body: Center(child: ElevatedButton(onPressed: () => _open(ctx), child: const Text('go')))))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('data-saver-off')), findsOneWidget);
    expect(find.byKey(const Key('data-saver-low')), findsOneWidget);
    expect(find.byKey(const Key('data-saver-voice')), findsOneWidget);
    await tester.tap(find.byKey(const Key('data-saver-voice')));
    await tester.pumpAndSettle();
    expect(DataSaver.mode, DataSaverMode.voice);
    DataSaver.mode = DataSaverMode.off;
  });
}

Future<void> _open(BuildContext ctx) => showDataSaverSheet(ctx);
