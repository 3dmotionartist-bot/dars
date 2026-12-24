// Test round 1 (build 96, 23 Dec 2026): fixes for what the Windows tester found.
// R.6 chat X closed the lesson, Z.13 Dars froze when a student came back during a recording, Z.14 photos missing
// from the replay, X.16 «lower video» did not shrink the tablet's video, J.11 YouTube "Error 152-4" on the Redmi,
// T.5 each «Reconnecting» kept with its cause, I.6 a tap on the «lesson starts now» alert opens the lesson.
// Pure functions + source checks (the Android parts are checked on the devices by the tester).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/recording/recording_logic.dart';
import 'package:my_tutor_app/room/board_doc.dart';
import 'package:my_tutor_app/room/room_video.dart';
import 'package:my_tutor_app/services/call_logic.dart';
import 'package:my_tutor_app/services/data_saver.dart';

String _src(String path) => File(path).readAsStringSync();

void main() {
  group('R.6 the chat inside the lesson room', () {
    test('the side panel has no back / close button and no call buttons', () {
      final room = _src('lib/room/lesson_room_screen.dart');
      expect(room, contains('ChatScreen(key: const Key(\'room-chat-panel\'), conversation: c, inRoom: true, showBack: false)'));
      expect(room, contains('ChatScreen(conversation: c, inRoom: true)')); // the sheet on a phone keeps its back arrow
      final chat = _src('lib/screens/shared/chat_screen.dart');
      expect(chat, contains('automaticallyImplyLeading: widget.showBack'));
      expect(chat, contains('if (!widget.inRoom) ...['));
    });
  });

  group('X.16 lower video quality', () {
    test('a camera that ignores the asked size is shrunk to the limit', () {
      expect(DataSaver.downScale(640, 360, 240), closeTo(1.5, 0.001)); // the tablet: 360 lines → 240
      expect(DataSaver.downScale(1280, 720, 240), closeTo(3.0, 0.001));
      expect(DataSaver.downScale(360, 640, 240), closeTo(1.5, 0.001)); // upright picture: the short side counts
    });
    test('nothing changes when the picture already fits, or its size is not known yet', () {
      expect(DataSaver.downScale(320, 240, 240), 1.0);
      expect(DataSaver.downScale(640, 480, 480), 1.0);
      expect(DataSaver.downScale(0, 0, 240), 1.0);
      expect(DataSaver.downScale(640, 360, 0), 1.0);
    });
    test('the call sets the shrink on the camera sender and follows a change of the choice', () {
      final src = _src('lib/screens/shared/live_call_screen.dart');
      expect(src, contains('e.scaleResolutionDownBy = _camScale();'));
      expect(src, contains('DataSaver.downScale(_local.videoWidth, _local.videoHeight, _capHeight)'));
      expect(src, contains('_capHeight = DataSaver.capHeight(m, _cachedHeight ?? 480); // X.16'));
    });
  });

  group('Z.14 photos in the recording replay', () {
    BoardItem img(String id, {String src = 'room-files/l1/a.jpg', List<Offset>? pts}) =>
        BoardItem(id: id, by: 'u', page: 'p1', kind: ItemKind.image, src: src, pts: pts ?? [const Offset(10, 10), const Offset(200, 150)]);
    test('placed photos with a stored file are shown, the writing is left to the painter', () {
      final pen = BoardItem(id: 'p', by: 'u', page: 'p1', kind: ItemKind.pen, pts: [const Offset(1, 1), const Offset(2, 2)]);
      final list = replayImages([pen, img('a'), img('b', src: ''), img('c', pts: [const Offset(1, 1)])]);
      expect(list.map((i) => i.id), ['a']);
    });
    test('a photo on the board when the recording starts comes back in the replay', () {
      final doc = BoardDoc();
      final op = doc.addOp(img('a'));
      doc.apply(op);
      final log = BoardLog(doc.snapshot());
      final replay = BoardReplay([(RecPiece.fromJson({'path': 'x', 'kind': 'board', 'seq': 0, 'offset_ms': 0, 'duration_ms': 1000})!, BoardLog.decode(log.encode())!)])..seek(0);
      expect(replayImages(replay.doc.itemsOn(replay.page)).map((i) => i.id), ['a']);
    });
    test('the replay screen draws them', () {
      final src = _src('lib/recording/recordings_screen.dart');
      expect(src, contains('for (final it in replayImages(items)) _picture(it, scale)'));
      expect(src, contains('Backend.I.fileUrl(stored)'));
    });
  });

  group('Z.13 the phone recorder never freezes Dars', () {
    test('no lock is held while unhooking, and the audio thread takes none', () {
      final kt = _src('android_src/LessonRecorder.kt');
      expect(kt, contains('ConcurrentHashMap<String, LessonRecorder>()'));
      expect(kt, contains('private fun current(kind: String): LessonRecorder? = live[kind]'));
      expect(kt, contains('return r.finish() // outside [ctl]'));
      expect(kt.contains('@Synchronized\n        fun stop'), isFalse);
    });
    test('start runs off the main thread, and the room never waits for ever', () {
      final main = _src('android_src/MainActivity.kt');
      expect(main, contains('val r = try { LessonRecorder.start(kind, path) } catch (e: Exception) { "error" }'));
      final dart = _src('lib/recording/voice_device.dart');
      expect(dart, contains("'lrecStart', {'kind': kind, 'path': '\$dir/\$name.m4a'}).timeout(recorderWait)"));
      expect(dart, contains(".timeout(recorderWait * 2)"));
    });
  });

  group('J.11 YouTube in the lesson room', () {
    test('the phone player page opens from Dars\'s site (build 100 fix: never as the video\'s origin)', () {
      expect(youtubePlayerOrigin, 'https://3dmotionartist-bot.github.io');
      expect(_src('lib/room/room_video.dart'), isNot(contains('origin: youtubePlayerOrigin')));
      expect(playerPageAddress(web: false), youtubePlayerOrigin);
    });
    test('a refused video shows "Open on YouTube" instead of the player\'s error', () {
      expect(playerRefusedText(ar: false), startsWith("YouTube didn't let this video play inside Dars"));
      expect(playerRefusedText(ar: true), contains('افتحه في يوتيوب'));
      final src = _src('lib/room/room_video.dart');
      expect(src, contains('_refused = value.hasError;'));
      expect(src, contains("key: const Key('room-yt-refused')"));
      expect(src, contains('_refused = false;')); // a new video gets a new chance
    });
  });

  group('T.5 each «Reconnecting» is kept with its cause', () {
    final t0 = DateTime(2026, 12, 23, 12);
    test('cause, seconds and the route it came back on', () {
      final log = ReconnectLog()
        ..start('ice', t0)
        ..end(t0.add(const Duration(seconds: 12)), route: 'relay → srflx')
        ..start('peer', t0.add(const Duration(minutes: 5)))
        ..end(t0.add(const Duration(minutes: 5, seconds: 50)));
      expect(log.summary(), '2 reconnects, 62 s (network 1, peer 1): network/ice 12s (relay → srflx), peer/peer 50s');
    });
    test('a second cause while one is open keeps the first, except "offline" and "relay"', () {
      final log = ReconnectLog()
        ..start('ice', t0)
        ..start('signal', t0.add(const Duration(seconds: 2)))
        ..end(t0.add(const Duration(seconds: 10)));
      expect(log.summary(), '1 reconnect, 10 s (network 1): network/ice 10s');
      final off = ReconnectLog()
        ..start('ice', t0)
        ..start('offline', t0.add(const Duration(seconds: 2)))
        ..close(t0.add(const Duration(seconds: 30)));
      expect(off.summary(), '1 reconnect, 30 s (network 1): network/offline 30s (not back)');
    });
    test('nothing is sent for a call with no reconnects, and it is not counted as a failed call', () {
      expect(ReconnectLog().summary(), '');
      final src = _src('lib/services/crash_report.dart');
      expect(src, contains("'p_context': 'call-reconnects'"));
      expect(_src('lib/screens/shared/live_call_screen.dart'), contains('_reportReconnects();'));
    });
  });

  group('I.6 the lesson alert', () {
    test('a tap anywhere on an alert with Join opens the lesson', () {
      final kt = _src('android_src/LessonAlarm.kt');
      expect(kt, contains('if (lessonId.isNotEmpty() && joinLabel.isNotEmpty()) mapOf("dars_open" to "join_lesson", "lesson_id" to lessonId)'));
      expect('tapExtras(open, lessonId, joinLabel)'.allMatches(kt).length, 2);
    });
  });
}
