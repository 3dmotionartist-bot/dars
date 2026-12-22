// Feature 7 (21 Dec 2026): lesson recording, board and voice.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/recording/recording_logic.dart';
import 'package:my_tutor_app/recording/room_recording.dart';
import 'package:my_tutor_app/recording/upload_queue.dart';
import 'package:my_tutor_app/recording/voice_device.dart';

const rid = '11111111-2222-4333-8444-555555555555';
const uid = '66666666-7777-4888-8999-aaaaaaaaaaaa';

Map<String, dynamic> stateJson({
  bool enabled = true,
  String iAm = 'tutor',
  bool tutorOk = true,
  bool studentOk = true,
  String? reason,
  Map<String, dynamic>? active,
  String serverNow = '2026-12-21T10:00:05.000Z',
}) =>
    {
      'enabled': enabled,
      'server_now': serverNow,
      'i_am': iAm,
      'tutor_ok': tutorOk,
      'student_ok': studentOk,
      'parent_needed': false,
      'parent_ok': true,
      'can_record': reason == null,
      'reason': reason,
      'keep_days': 30,
      'max_minutes': 120,
      'active': active,
    };

RecPiece piece(String kind, String role, int at, int len, {int seq = 0}) =>
    RecPiece(kind: kind, role: role, seq: seq, path: '$rid/$uid/$seq-$kind-$role-$at', offsetMs: at, durationMs: len, mime: 'audio/mp4');

Map<String, dynamic> addOp(String id, String page, {double x = 0.1}) => {
      'o': 'add',
      'it': {'id': id, 'by': 't', 'pg': page, 'k': 'pen', 'c': 0xFF000000, 'w': 3, 'p': [[x * 1000, 100], [x * 1000 + 50, 150]]},
    };

class FakeApi extends RecordingApi {
  FakeApi(this.json);
  Map<String, dynamic> json;
  final calls = <String>[];
  @override
  String? get uid => '66666666-7777-4888-8999-aaaaaaaaaaaa';
  // this device's clock is 4 s behind the server's
  RecState _s() {
    final t = DateTime.parse(json['server_now'] as String).millisecondsSinceEpoch - 4000;
    return RecState.fromJson(json, sentAtMs: t, gotAtMs: t);
  }
  @override
  Future<RecState> state(String lesson) async {
    calls.add('state');
    return _s();
  }

  @override
  Future<RecState> consent(String lesson, bool yes) async {
    calls.add('consent:$yes');
    json = {...json, json['i_am'] == 'tutor' ? 'tutor_ok' : 'student_ok': yes};
    return _s();
  }

  @override
  Future<(String, DateTime)> start(String lesson) async {
    calls.add('start');
    json = {...json, 'active': {'id': rid, 'started_at': '2026-12-21T10:00:00.000Z'}};
    return (rid, DateTime.parse('2026-12-21T10:00:00.000Z'));
  }

  @override
  Future<void> stop(String id) async {
    calls.add('stop');
    json = {...json, 'active': null};
  }
}

class FakeVoice extends VoiceApi {
  FakeVoice({this.can = true});
  final bool can;
  final started = <String>[];
  final stopped = <String>[];
  final muted = <bool>[];
  @override
  bool get canRecord => can;
  @override
  Future<String> start(String kind, {required String name, Object? localStream, Object? remoteStream}) async {
    if (!can) return 'unsupported';
    started.add('$kind:$name');
    return 'ok';
  }

  @override
  Future<VoicePiece?> stop(String kind) async {
    stopped.add(kind);
    return VoicePiece(bytes: Uint8List.fromList([1, 2, 3]), ms: 4000, ext: 'webm');
  }

  @override
  Future<void> setMuted(bool m) async => muted.add(m);
  @override
  Future<String> saveText(String name, String text) async => '';
}

void main() {
  group('server state', () {
    test('reads the state and the clock difference', () {
      final s = RecState.fromJson(stateJson(reason: 'student', studentOk: false), sentAtMs: DateTime.parse('2026-12-21T10:00:00Z').millisecondsSinceEpoch, gotAtMs: DateTime.parse('2026-12-21T10:00:02Z').millisecondsSinceEpoch);
      expect(s.enabled, isTrue);
      expect(s.iAmTutor, isTrue);
      expect(s.myOk, isTrue);
      expect(s.otherOk, isFalse);
      expect(s.canRecord, isFalse);
      expect(s.reason, 'student');
      expect(s.skewMs, 4000, reason: 'server 10:00:05, my middle of the round trip 10:00:01');
      expect(s.recording, isFalse);
    });
    test('an active recording', () {
      final s = RecState.fromJson(stateJson(active: {'id': rid, 'started_at': '2026-12-21T09:59:00Z'}), sentAtMs: 0, gotAtMs: 0);
      expect(s.activeId, rid);
      expect(s.activeStartedAt, DateTime.parse('2026-12-21T09:59:00Z'));
    });
    test('broken answer: off', () {
      final s = RecState.fromJson(null, sentAtMs: 0, gotAtMs: 0);
      expect(s.enabled, isFalse);
      expect(s.canRecord, isFalse);
    });
    test('words for each reason, from both sides', () {
      for (final r in ['off', 'group', 'time', 'parent', 'tutor', 'student', 'other']) {
        expect(recReasonText(r, ar: true, iAmTutor: true), isNotEmpty);
        expect(recReasonText(r, ar: false, iAmTutor: false), isNotEmpty);
      }
      expect(recReasonText(null, ar: true, iAmTutor: true), isNull);
      expect(recReasonText('parent', ar: false, iAmTutor: false), contains('Family'));
      expect(recConsentText(ar: false, keepDays: 30), allOf(contains('no video'), contains('30 days'), contains('parent')));
      expect(recConsentText(ar: true, keepDays: 14), contains('14'));
    });
  });

  group('pieces', () {
    test('place on the recording clock, path and type', () {
      final start = DateTime.parse('2026-12-21T10:00:00Z');
      final local = DateTime.parse('2026-12-21T10:00:01Z').millisecondsSinceEpoch;
      expect(pieceOffsetMs(localStartMs: local, skewMs: 4000, recordingStart: start), 5000);
      expect(piecePath(rid, uid, 7, 'voice', 'm4a'), '$rid/$uid/007-voice.m4a');
      expect(pieceMime('m4a'), 'audio/mp4');
      expect(pieceMime('webm'), 'audio/webm');
      expect(pieceMime('ogg'), 'audio/ogg');
      expect(pieceMime('json'), 'application/json');
    });
    test('a piece waiting to go up survives as JSON', () {
      final p = PendingPiece(recordingId: rid, userId: uid, kind: 'voice', seq: 2, ext: 'm4a', offsetMs: 300000, durationMs: 299000, file: '/x/a.m4a', tries: 1, createdAtMs: 5);
      final q = PendingPiece.fromJson(jsonDecode(jsonEncode(p.toJson())))!;
      expect(q.path, '$rid/$uid/002-voice.m4a');
      expect(q.mime, 'audio/mp4');
      expect((q.offsetMs, q.durationMs, q.file, q.tries, q.createdAtMs), (300000, 299000, '/x/a.m4a', 1, 5));
      expect(PendingPiece.fromJson({'r': ''}), isNull);
    });
    test('old pieces are dropped, retries wait longer', () {
      final p = PendingPiece(recordingId: rid, userId: uid, kind: 'voice', seq: 0, ext: 'm4a', offsetMs: 0, durationMs: 1, createdAtMs: 1000);
      expect(pieceTooOld(p, 1000 + const Duration(hours: 22).inMilliseconds), isFalse);
      expect(pieceTooOld(p, 1000 + const Duration(hours: 24).inMilliseconds), isTrue);
      expect(retryAfter(0), const Duration(seconds: 5));
      expect(retryAfter(1), const Duration(seconds: 15));
      expect(retryAfter(2), const Duration(seconds: 45));
      expect(retryAfter(20), const Duration(minutes: 10));
    });
  });

  group('board log', () {
    test('keeps only drawing and page changes, and comes back from JSON', () {
      final log = BoardLog([addOp('a', 'p1')], page: 'p1');
      log.add(100, addOp('b', 'p1'));
      log.add(150, {'o': 'laser', 'x': 1, 'y': 1});
      log.add(200, {'o': 'bpage', 'p': 'p2'});
      log.add(-5, {'o': 'pts', 'id': 'b', 'pts': [[1, 1]]});
      expect(log.ops.length, 3, reason: 'the laser is not kept');
      expect(log.ops.last.$1, 0, reason: 'a time before the piece counts as its start');
      final back = BoardLog.decode(log.encode())!;
      expect(back.snapshot.length, 1);
      expect(back.ops.map((e) => e.$1), [100, 200, 0]);
      expect(BoardLog.decode('not json'), isNull);
    });
    test('the replay moves forward and back, following pages and files', () {
      final p0 = piece('board', 'tutor', 0, 300000);
      final p1 = piece('board', 'tutor', 300000, 300000, seq: 1);
      final log0 = BoardLog([addOp('a', 'p1')], page: 'p1')
        ..add(1000, addOp('b', 'p1', x: 0.3))
        ..add(2000, {'o': 'pages', 'v': 1, 'by': 't', 'list': [{'id': 'p1', 'paper': 'blank'}, {'id': 'p2', 'paper': 'squared'}]})
        ..add(3000, {'o': 'bpage', 'p': 'p2'})
        ..add(4000, addOp('c', 'p2'))
        ..add(5000, {'o': 'file', 'id': 'f9', 'page': 2})
        ..add(5500, {'o': 'tab', 't': 'file'});
      final log1 = BoardLog([addOp('a', 'p1'), addOp('z', 'p1')], page: 'p1');
      final r = BoardReplay([(p1, log1), (p0, log0)]);
      expect(r.seek(0), isTrue);
      expect(r.doc.itemsOn('p1').length, 1);
      r.seek(1500);
      expect(r.doc.itemsOn('p1').length, 2);
      r.seek(3500);
      expect(r.page, 'p2');
      r.seek(4500);
      expect(r.doc.itemsOn('p2').length, 1);
      r.seek(6000);
      expect(r.page, 'f:f9:2', reason: 'the room showed the file\'s second page');
      r.seek(500);
      expect(r.page, 'p1');
      expect(r.doc.itemsOn('p1').length, 1, reason: 'going back starts again from the snapshot');
      r.seek(310000);
      expect(r.doc.itemsOn('p1').map((i) => i.id), ['a', 'z'], reason: 'the second piece\'s board');
      expect(BoardReplay(const []).seek(10), isFalse);
    });
  });

  group('player', () {
    test('own voices play; the heard voice only where the speaker has none', () {
      final all = [
        piece('voice', 'tutor', 0, 300000),
        piece('voice', 'tutor', 300000, 100000, seq: 1),
        piece('peer_voice', 'tutor', 0, 300000), // the student's voice as the tutor heard it
        piece('voice', 'student', 0, 300000),
        piece('peer_voice', 'student', 300000, 100000, seq: 1), // the tutor's voice: the tutor has their own
        piece('peer_voice', 'tutor', 300000, 100000, seq: 1), // the student's voice: the student has none here
        piece('board', 'tutor', 0, 400000),
      ];
      final v = voicesToPlay(all);
      expect(v.length, 4);
      expect(v.where((p) => p.kind == 'peer_voice').single.offsetMs, 300000);
      expect(v.where((p) => p.kind == 'peer_voice').single.speaker, 'student');
      expect(recordingLengthMs(all, serverMs: 390000), 400000);
      expect(recordingLengthMs(const [], serverMs: 5000), 5000);
      final at = playingAt(v, 300500);
      expect(at.length, 2);
      expect(at.every((e) => e.$2 == 500), isTrue);
      expect(playingAt(v, 400000), isEmpty, reason: 'the end of a piece is not part of it');
    });
    test('the tutor\'s board first, the student\'s where the tutor has none', () {
      final b = boardsToPlay([piece('board', 'student', 0, 300000), piece('board', 'tutor', 0, 300000), piece('board', 'student', 300000, 10000, seq: 1)]);
      expect(b.map((p) => p.role), ['tutor', 'student']);
    });
    test('drift and clock text', () {
      expect(needsResync(1000, 1300), isFalse);
      expect(needsResync(1000, 1500), isTrue);
      expect(clockText(0), '0:00');
      expect(clockText(65000), '1:05');
      expect(clockText(3725000), '1:02:05');
      expect(clockText(-5), '0:00');
    });
  });

  group('upload queue', () {
    test('uploads, deletes the phone file, tries again later after a failure', () async {
      var now = 1000;
      var fail = true;
      final sent = <String>[];
      final deleted = <String>[];
      final q = RecordingUploads(
        persist: false,
        now: () => now,
        read: (f) async => Uint8List.fromList(utf8.encode(f)),
        delete: (f) async => deleted.add(f),
        upload: (p, b) async {
          if (fail) throw Exception('offline');
          sent.add(p.path);
        },
      );
      await q.add(PendingPiece(recordingId: rid, userId: uid, kind: 'voice', seq: 0, ext: 'm4a', offsetMs: 0, durationMs: 1, file: '/p/0.m4a', createdAtMs: now));
      await Future<void>.delayed(Duration.zero);
      expect(q.pending.length, 1);
      expect(q.pending.single.tries, 1);
      expect(q.waiting.value, 1);
      fail = false;
      expect(await q.run(), 0, reason: 'not before the wait is over');
      now += 6000;
      expect(await q.run(), 1);
      expect(sent, ['$rid/$uid/000-voice.m4a']);
      expect(deleted, ['/p/0.m4a']);
      expect(q.pending, isEmpty);
      expect(q.waiting.value, 0);
      q.dispose();
    });
    test('web bytes, a missing file and a piece too old', () async {
      var now = 1000;
      final sent = <String>[];
      final q = RecordingUploads(persist: false, now: () => now, read: (f) async => null, delete: (f) async {}, upload: (p, b) async => sent.add('${p.kind}:${b.length}'));
      await q.add(PendingPiece(recordingId: rid, userId: uid, kind: 'board', seq: 0, ext: 'json', offsetMs: 0, durationMs: 1, createdAtMs: now), bytes: Uint8List(9));
      await pumpEventQueue();
      expect(sent, ['board:9']);
      await q.add(PendingPiece(recordingId: rid, userId: uid, kind: 'voice', seq: 1, ext: 'm4a', offsetMs: 0, durationMs: 1, file: '/gone', createdAtMs: now));
      await pumpEventQueue();
      expect(q.pending, isEmpty, reason: 'a file that is gone is dropped');
      now = 1000;
      await q.add(PendingPiece(recordingId: rid, userId: uid, kind: 'voice', seq: 2, ext: 'm4a', offsetMs: 0, durationMs: 1, createdAtMs: 1), bytes: Uint8List(3));
      now = const Duration(hours: 30).inMilliseconds;
      await pumpEventQueue();
      await q.run();
      expect(sent.length, 1, reason: 'a piece older than a day is not sent');
      expect(q.pending, isEmpty);
      q.dispose();
    });
  });

  group('room recorder', () {
    late List<List<Map<String, dynamic>>> sent;
    late RecordingUploads uploads;
    late List<PendingPiece> queued;
    var clock = DateTime.parse('2026-12-21T10:00:01Z').millisecondsSinceEpoch;

    RoomRecorder make(FakeApi api, FakeVoice voice, {bool tutor = true, bool? mic = true}) {
      sent = [];
      queued = [];
      // the queue reads the test's clock too: on the real date, pieces stamped 21 Dec would be "older than a day" and dropped
      uploads = RecordingUploads(persist: false, upload: (p, b) async => queued.add(p), read: (f) async => null, delete: (f) async {}, now: () => clock);
      return RoomRecorder(
        lessonId: 'lesson-1',
        iAmTutor: tutor,
        send: sent.add,
        board: () => ([addOp('a', 'p1')], 'p1'),
        streams: () => (null, null),
        micOn: () => mic,
        uploads: uploads,
        api: api,
        voice: voice,
        now: () => clock,
      );
    }

    test('off: nothing shows, nothing is sent', () async {
      final r = make(FakeApi(stateJson(enabled: false, reason: 'off')), FakeVoice());
      await r.init();
      expect(r.enabled, isFalse);
      expect(sent, isEmpty);
      await r.close();
    });

    test('start, board changes, stop: voice and board pieces go up at their place', () async {
      final api = FakeApi(stateJson());
      final voice = FakeVoice();
      final r = make(api, voice);
      await r.init();
      expect(r.enabled, isTrue);
      expect(await r.start(), isNull);
      expect(r.recording, isTrue);
      expect(sent.last, [{'o': 'rec', 'on': true, 'id': rid}]);
      expect(voice.started.single, startsWith('mic:$rid-000-voice'));
      expect(voice.muted, [false], reason: 'the microphone is on');
      clock += 2000;
      r.onBoardOp(addOp('b', 'p1'));
      r.onBoardOp({'o': 'laser'});
      clock += 2000;
      await r.stop();
      expect(api.calls, contains('stop'));
      expect(sent.last, [{'o': 'rec', 'on': false, 'id': rid}]);
      expect(r.recording, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(queued.map((p) => p.kind), ['voice', 'board']);
      // the server's clock is 4 s ahead (10:00:05 vs 10:00:01) and the recording started 10:00:00
      expect(queued.first.offsetMs, 5000);
      expect(queued.last.durationMs, 4000);
      expect(queued.first.path, '$rid/$uid/000-voice.webm');
      await r.close();
    });

    test('a device that can\'t record says so; the other side then records the voice it hears', () async {
      final cant = make(FakeApi(stateJson()), FakeVoice(can: false), tutor: false);
      await cant.init();
      expect(sent.single, [{'o': 'rec-cap', 'own': false}]);
      await cant.close();

      final voice = FakeVoice();
      final r = make(FakeApi(stateJson()), voice);
      await r.init();
      r.onOp({'o': 'rec-cap', 'own': false});
      await r.start();
      expect(voice.started.map((s) => s.split(':').first), ['mic', 'peer']);
      await r.stop();
      await Future<void>.delayed(Duration.zero);
      expect(queued.map((p) => p.kind), containsAll(['voice', 'peer_voice']));
      await r.close();
    });

    test('the student is asked; agreeing tells the other side; taking it back stops the recording', () async {
      final api = FakeApi(stateJson(iAm: 'student', studentOk: false, reason: 'student'));
      final r = make(api, FakeVoice(), tutor: false);
      await r.init();
      var asked = 0;
      r.asked.addListener(() => asked++);
      r.onOp({'o': 'rec-ask'});
      expect(asked, 1);
      expect(await r.agree(true), isNull);
      expect(api.calls, contains('consent:true'));
      expect(sent.last, [{'o': 'rec-state'}]);
      api.json = {...api.json, 'reason': null, 'active': {'id': rid, 'started_at': '2026-12-21T10:00:00.000Z'}};
      r.onOp({'o': 'rec', 'on': true, 'id': rid});
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(r.recording, isTrue, reason: 'the student\'s app follows the tutor\'s start');
      await r.agree(false);
      expect(r.recording, isFalse);
      expect(sent.any((ops) => ops.first['o'] == 'rec' && ops.first['on'] == false), isTrue);
      await r.close();
    });

    test('a late peer hears that it records; a muted microphone records silence', () async {
      final voice = FakeVoice();
      final r = make(FakeApi(stateJson()), voice, mic: false);
      await r.init();
      await r.start();
      expect(voice.muted, [true]);
      sent.clear();
      r.peerJoined();
      expect(sent, [[{'o': 'rec', 'on': true, 'id': rid}]]);
      await r.close();
    });
  });

  testWidgets('the room chip shows while it records, and the sheet shows the consent text', (tester) async {
    final api = FakeApi(stateJson(studentOk: false, reason: 'student'));
    final rec = RoomRecorder(
      lessonId: 'lesson-1',
      iAmTutor: true,
      send: (_) {},
      board: () => (const [], 'p1'),
      streams: () => (null, null),
      micOn: () => true,
      uploads: RecordingUploads(persist: false, upload: (p, b) async {}, read: (f) async => null, delete: (f) async {}),
      api: api,
      voice: FakeVoice(),
    );
    await tester.runAsync(rec.init);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) {
          ctx = c;
          return RecordChip(rec: rec, onTap: () {});
        }),
      ),
    ));
    expect(find.byKey(const Key('room-record')), findsOneWidget);
    expect(find.text('Record'), findsOneWidget);
    unawaitedSheet(ctx, rec);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rec-consent-text')), findsOneWidget);
    expect(find.byKey(const Key('rec-ask')), findsOneWidget, reason: 'the tutor agreed; the student has not');
    expect(find.byKey(const Key('rec-withdraw')), findsOneWidget);
  });
}

void unawaitedSheet(BuildContext c, RoomRecorder r) {
  showRecordingSheet(c, r);
}
