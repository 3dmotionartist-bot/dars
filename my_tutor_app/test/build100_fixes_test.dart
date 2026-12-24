// Build 100 retest (24 Dec 2026): J.11 the in-lesson YouTube player showed a "404" page on phones and the web
// (the player's origin, which is also where it fetches the video, was Dars's site), the "can't play" text ran off
// the Redmi's screen, the reconnect line said "0 min" and was cut in Admin → Today, and the lesson status badge
// ran over the date box on the Redmi.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/room/room_video.dart';
import 'package:my_tutor_app/widgets/common.dart' show Pill;

String _src(String path) => File(path).readAsStringSync();

void main() {
  group('J.11 the in-lesson YouTube player', () {
    test('the video comes from youtube.com: the player has no origin of its own', () {
      expect(darsPlayerParams.origin, isNull); // the library then uses https://www.youtube.com
      expect(darsPlayerParams.toJson(), isNot(contains('"origin"')));
    });
    test('phones open the player page from Dars\'s site; the web keeps its own page', () {
      expect(playerPageAddress(web: false, given: 'https://www.youtube.com'), 'https://3dmotionartist-bot.github.io');
      expect(playerPageAddress(web: true, given: 'https://3dmotionartist-bot.github.io'), 'https://3dmotionartist-bot.github.io');
      expect(playerPageAddress(web: true), isNull);
      final src = _src('lib/room/room_video.dart');
      expect(src, contains('_c = DarsYoutubeController('));
      expect(src, contains('super.load(params: params, baseUrl: playerPageAddress(web: kIsWeb, given: baseUrl), id: id)'));
    });
    test('a page that fails to load shows «Open on YouTube» at once', () {
      final src = _src('lib/room/room_video.dart');
      expect(src, contains('if (mounted && e.isForMainFrame == true) setState(() => _refused = true);'));
    });
    test('a player that does not open no longer says the WebView is missing when it is there', () {
      expect(playerNotLoadingText(ar: false), isNot(contains('WebView')));
      expect(playerNotLoadingText(ar: true), isNot(contains('WebView')));
      expect(playerNotLoadingText(ar: true), contains('افتح الفيديو في يوتيوب'));
      expect(_src('lib/room/room_video.dart'), contains('noWebView: _webView == false, stuck: true'));
    });
    test('the message keeps inside the panel and wraps, in Arabic and English', () {
      expect(noPlayerWidth(380), 380);
      expect(noPlayerWidth(900), 560);
      expect(noPlayerWidth(double.infinity), 560);
      final src = _src('lib/room/room_video.dart');
      expect(src, contains('constraints: BoxConstraints(maxWidth: noPlayerWidth(box.maxWidth))'));
      expect(src, contains('softWrap: true,'));
    });
  });

  group('T.5 the reconnect line', () {
    test('counts the minutes from the first connection, also when the other side left first', () {
      expect(_src('lib/screens/shared/live_call_screen.dart'), contains('final from = _usageStart ?? _connectedAt;'));
    });
    test('Admin → Today shows the whole line on «Show all» and wraps it', () {
      final js = _src('../my_tutor_admin/app.js');
      expect(js, contains('case "crash-full": {'));
      expect(js, contains('crashFull: async (id) => must(await sb.from("app_errors").select("message").eq("id", id).single()).message'));
      expect(js, contains('td_full: "Show all"'));
      expect(js, contains('td_full: "اعرض كاملاً"'));
      expect(_src('../my_tutor_admin/styles.css'), contains('.td-msg { white-space: pre-wrap; }'));
    });
  });

  group('the lesson status badge on a narrow phone', () {
    testWidgets('a long label wraps inside the pill instead of running out of it', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(
              width: 110,
              child: Wrap(children: [Pill('بانتظار موافقة المعلّم على الحجز', wrap: true)]),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(Pill)).width, lessThanOrEqualTo(110));
    });
    test('the lesson card uses it', () {
      expect(_src('lib/screens/student/lessons_screen.dart'), contains("Pill(st, key: Key('lesson-status-\${l.id}'), bg: sbg, fg: sfg, wrap: true)"));
    });
  });
}
