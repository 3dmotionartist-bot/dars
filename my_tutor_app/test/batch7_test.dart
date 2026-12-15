import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/room/board_doc.dart';
import 'package:my_tutor_app/room/lesson_room_screen.dart';
import 'package:my_tutor_app/room/room_files.dart';
import 'package:my_tutor_app/room/room_link.dart';
import 'package:my_tutor_app/room/room_state.dart';

/// Two rooms joined by a pretend realtime channel (each one hears what the other sends, never itself).
class FakeHub {
  final List<FakeTransport> ends = [];
  final List<Map<String, dynamic>> log = [];
  FakeTransport join() {
    final t = FakeTransport(this);
    ends.add(t);
    return t;
  }
}

class FakeTransport implements RoomTransport {
  FakeTransport(this.hub);
  final FakeHub hub;
  void Function(Map<String, dynamic>)? _on;
  bool closed = false;

  @override
  void open(void Function(Map<String, dynamic>) onMessage, void Function(bool) onStatus) {
    _on = onMessage;
    scheduleMicrotask(() => onStatus(true));
  }

  @override
  Future<bool> send(Map<String, dynamic> payload) async {
    if (closed) return false;
    // through JSON, as the server would carry it
    final copy = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
    hub.log.add(copy);
    for (final t in hub.ends) {
      if (t != this && !t.closed) t._on?.call(copy);
    }
    return true;
  }

  @override
  Future<void> close() async => closed = true;
}

BoardItem pen(String id, String me, {String page = 'p1', List<Offset>? pts}) =>
    BoardItem(id: id, by: me, page: page, kind: ItemKind.pen, color: 0xFF111827, width: 3, pts: pts ?? const [Offset(10, 10), Offset(100, 10)]);

void main() {
  group('Batch 7 (13.2): the board', () {
    test('a stroke drawn in pieces arrives whole on the other side', () {
      final a = BoardDoc(), b = BoardDoc();
      final add = a.addOp(pen('s1', 'me', pts: const [Offset(0, 0)]));
      final more = a.ptsOp('s1', const [Offset(5, 5), Offset(9, 9)]);
      for (final op in [add, more]) {
        a.apply(op);
        b.apply(jsonDecode(jsonEncode(op)) as Map<String, dynamic>);
      }
      expect(b.item('s1')!.pts.length, 3);
      expect(a.item('s1')!.pts, b.item('s1')!.pts);
    });

    test('undo takes away my own last mark only, and the eraser removes what it touches', () {
      final d = BoardDoc();
      d.apply(d.addOp(pen('a1', 'me')));
      d.apply(d.addOp(pen('b1', 'them', pts: const [Offset(10, 300), Offset(200, 300)])));
      expect(d.lastOf('me'), 'a1');
      d.apply(d.delOp([d.lastOf('me')!]));
      expect(d.item('a1'), isNull);
      expect(d.item('b1'), isNotNull);
      expect(d.lastOf('me'), isNull);
      final hit = d.hitTest('p1', const Offset(100, 302));
      expect(hit, ['b1']);
      expect(d.hitTest('p1', const Offset(100, 600)), isEmpty);
    });

    test('a shape keeps two corners; moving the pointer replaces the second corner', () {
      final d = BoardDoc();
      d.apply(d.addOp(BoardItem(id: 'r1', by: 'me', page: 'p1', kind: ItemKind.rect, pts: const [Offset(10, 10), Offset(20, 20)])));
      d.apply(d.ptsOp('r1', const [Offset(300, 200)]));
      expect(d.item('r1')!.pts, const [Offset(10, 10), Offset(300, 200)]);
    });

    test('clearing a page clears that page only, and an old clear message does not clear again', () {
      final d = BoardDoc();
      d.apply(d.addOp(pen('a', 'me')));
      d.apply(d.addOp(pen('b', 'me', page: 'p2')));
      final clear = d.clearOp('p1');
      d.apply(clear);
      expect(d.itemsOn('p1'), isEmpty);
      expect(d.itemsOn('p2').length, 1);
      d.apply(d.addOp(pen('c', 'me')));
      d.apply(clear); // the same clear heard twice
      expect(d.itemsOn('p1').length, 1);
    });

    test('pages: up to 20, each with its paper; the newest list wins on both sides', () {
      final a = BoardDoc(), b = BoardDoc();
      final id = a.newPageId('me');
      final op = a.pagesOp([...a.pages, BoardPage(id, Paper.squared)], 'me')!;
      a.apply(op);
      b.apply(jsonDecode(jsonEncode(op)) as Map<String, dynamic>);
      expect(b.pages.map((p) => p.id), ['p1', id]);
      expect(b.pages.last.paper, Paper.squared);
      // an older list heard late changes nothing
      final stale = Map<String, dynamic>.from(op)..['v'] = 0;
      stale['pages'] = [BoardPage('p1', Paper.axes).toJson()];
      b.apply(stale);
      expect(b.pages.length, 2);
      final many = [for (var i = 0; i < 21; i++) BoardPage('x$i', Paper.blank)];
      expect(a.pagesOp(many, 'me'), isNull);
      expect(a.pagesOp([], 'me'), isNull);
    });

    test('unknown or broken items are skipped, not crashed on (a newer app may send more kinds)', () {
      final d = BoardDoc();
      expect(d.apply({'o': 'add', 'it': {'id': 'z', 'k': 'hologram', 'pg': 'p1', 'p': []}}), isFalse);
      expect(d.apply({'o': 'add', 'it': 'nonsense'}), isFalse);
      expect(d.apply({'o': 'warp'}), isFalse);
      expect(d.itemCount, 0);
    });

    test('a late joiner gets the whole board (pages and items) from the snapshot', () {
      final a = BoardDoc();
      a.apply(a.pagesOp([...a.pages, BoardPage('p2-me', Paper.lined)], 'me')!);
      a.apply(a.addOp(pen('a', 'me')));
      a.apply(a.addOp(BoardItem(id: 't', by: 'me', page: 'p2-me', kind: ItemKind.text, pts: const [Offset(50, 50)], text: 'x² + √9')));
      final b = BoardDoc();
      for (final op in a.snapshot()) {
        b.apply(jsonDecode(jsonEncode(op)) as Map<String, dynamic>);
      }
      expect(b.pages.length, 2);
      expect(b.item('t')!.text, 'x² + √9');
      expect(b.itemCount, 2);
    });

    test('big strokes are cut into messages under the size limit and join up again', () {
      final pts = [for (var i = 0; i < 3000; i++) Offset(i % 1000 + 0.5, (i * 7) % 750 + 0.25)];
      final d = BoardDoc();
      final op = d.addOp(pen('big', 'me', pts: pts));
      final chunks = opChunks([op], maxBytes: 8000);
      expect(chunks.length, greaterThan(1));
      for (final c in chunks) {
        expect(utf8.encode(jsonEncode(c)).length, lessThanOrEqualTo(8000));
      }
      final b = BoardDoc();
      for (final c in chunks) {
        for (final o in c) {
          b.apply(jsonDecode(jsonEncode(o)) as Map<String, dynamic>);
        }
      }
      expect(b.item('big')!.pts.length, 3000);
    });

    test('a file page has its own writing, apart from the board pages', () {
      expect(filePage('abc', 3), 'f:abc:3');
      final d = BoardDoc();
      d.apply(d.addOp(pen('w', 'me', page: filePage('abc', 3))));
      expect(d.itemsOn('p1'), isEmpty);
      expect(d.itemsOn('f:abc:3').length, 1);
    });
  });

  group('Batch 7 (14.1): the timer', () {
    test('counts down from the time it was set, pauses, resumes and adds a minute', () {
      var t = RoomTimer.off.start(5 * 60000, 1000);
      expect(t.leftAt(1000 + 60000), 4 * 60000);
      t = t.pause(1000 + 60000);
      expect(t.leftAt(1000 + 10 * 60000), 4 * 60000); // paused: stays
      t = t.resume(2000000);
      expect(t.leftAt(2000000 + 30000), 4 * 60000 - 30000);
      t = t.add(60000, 2000000 + 30000);
      expect(t.leftAt(2000000 + 30000), 5 * 60000 - 30000);
      expect(t.doneAt(2000000 + 30000 + 5 * 60000), isTrue);
      expect(timerText(65000), '01:05');
      expect(timerText(3 * 3600000 + 5000), '3:00:05');
    });

    test('the other side reads the time left, not the clock (phones with wrong clocks still agree)', () {
      final t = RoomTimer.off.start(10 * 60000, 1000);
      final op = jsonDecode(jsonEncode(t.toOp(1000 + 120000))) as Map<String, dynamic>;
      // the other phone's clock is an hour off
      final other = RoomTimer.fromOp(op, 999999999);
      expect(other.leftAt(999999999), 8 * 60000);
      expect(other.leftAt(999999999 + 60000), 7 * 60000);
      expect(RoomTimer.fromOp({'o': 'timer', 'total': 'x'}, 5).isSet, isFalse);
    });
  });

  group('Batch 7 (14.2): YouTube in sync', () {
    test('reads the video from every usual kind of link', () {
      const id = 'dQw4w9WgXcQ';
      for (final s in [
        id,
        'https://www.youtube.com/watch?v=$id',
        'https://youtube.com/watch?v=$id&t=90',
        'https://youtu.be/$id?t=1m30s',
        'https://m.youtube.com/shorts/$id',
        'https://www.youtube.com/embed/$id',
        'https://www.youtube.com/live/$id',
      ]) {
        expect(youtubeId(s), id, reason: s);
      }
      expect(youtubeId('https://example.com/watch?v=$id'), isNull);
      expect(youtubeId('hello'), isNull);
      expect(youtubeStart('https://youtu.be/$id?t=1m30s'), 90);
      expect(youtubeStart('https://youtube.com/watch?v=$id&t=90'), 90);
      expect(youtubeStart('https://youtube.com/watch?v=$id'), 0);
    });

    test('the follower jumps only when more than 2 seconds apart', () {
      const v = RoomVideo(id: 'dQw4w9WgXcQ', playing: true, posSec: 30, atMs: 0);
      expect(v.posAt(10000), 40);
      final heard = RoomVideo.fromOp(jsonDecode(jsonEncode(v.toOp(10000))) as Map<String, dynamic>, 50000);
      expect(heard.posAt(51000), closeTo(41, 0.01));
      expect(needsSeek(40.5, 41), isFalse);
      expect(needsSeek(37, 41), isTrue);
      expect(RoomVideo.fromOp({'o': 'yt', 'v': 'bad id!'}, 0).isSet, isFalse);
    });
  });

  group('Batch 7: who leads, limits and when the room opens', () {
    test('the tutor leads tabs, pages, files, timer and video; both may draw and react', () {
      for (final o in ['tab', 'bpage', 'file', 'timer', 'yt']) {
        expect(acceptOp(o, fromTutor: false), isFalse, reason: o);
        expect(acceptOp(o, fromTutor: true), isTrue, reason: o);
      }
      for (final o in ['add', 'pts', 'del', 'clear', 'pages', 'react', 'laser', 'scr', 'share']) {
        expect(acceptOp(o, fromTutor: false), isTrue, reason: o);
      }
    });

    test('the shared view follows the tutor and a late joiner gets it', () {
      final tutor = RoomView()
        ..tab = RoomTab.file
        ..fileId = 'f1'
        ..filePageNo = 4
        ..timer = RoomTimer.off.start(60000, 0);
      final student = RoomView();
      for (final op in tutor.snapshot(10000)) {
        student.apply(jsonDecode(jsonEncode(op)) as Map<String, dynamic>, 777);
      }
      expect(student.tab, RoomTab.file);
      expect(student.fileId, 'f1');
      expect(student.filePageNo, 4);
      expect(student.timer.leftAt(777), 50000);
    });

    test('the room opens for booked lessons only, unless the Dars team turns it off', () {
      expect(useLessonRoom('lesson-123', setting: null), isTrue);
      expect(useLessonRoom('lesson-123', setting: 'true'), isTrue);
      expect(useLessonRoom('lesson-123', setting: '"false"'), isFalse);
      expect(useLessonRoom('lesson-123', setting: 'off'), isFalse);
      expect(useLessonRoom('lesson-123', setting: false), isFalse);
      expect(useLessonRoom('a1b2c3d4e5', setting: 'true'), isFalse); // chat call
      expect(useLessonRoom('help-xyz', setting: 'true'), isFalse);
    });

    test('camera and screen together on computers only', () {
      expect(camAndScreenTogether(desktopApp: true, web: false, mobileBrowser: false), isTrue);
      expect(camAndScreenTogether(desktopApp: false, web: true, mobileBrowser: false), isTrue);
      expect(camAndScreenTogether(desktopApp: false, web: true, mobileBrowser: true), isFalse);
      expect(camAndScreenTogether(desktopApp: false, web: false, mobileBrowser: false), isFalse);
      expect(wideRoom(800), isFalse);
      expect(wideRoom(1280), isTrue);
    });

    test('file limits: PDF 20 MB and 60 pages, pictures 10 MB', () {
      expect(fileProblem(pdf: true, bytes: 1000, pages: 10, ar: false), isNull);
      expect(fileProblem(pdf: true, bytes: 21 * 1024 * 1024, ar: false), contains('20 MB'));
      expect(fileProblem(pdf: true, bytes: 1000, pages: 61, ar: true), contains('60'));
      expect(fileProblem(pdf: false, bytes: 11 * 1024 * 1024, ar: false), contains('10 MB'));
      expect(fileProblem(pdf: false, bytes: 0, ar: false), isNotNull);
    });

    test('lesson files: only paths in the lesson-files bucket are read; names are made safe', () {
      expect(lessonIdOfRoom('lesson-abc'), 'abc');
      expect(lessonIdOfRoom('xyz'), '');
      expect(RoomFile.fromJson({'id': '1', 'path': 'avatars/x.png', 'name': 'x', 'kind': 'image'}), isNull);
      final f = RoomFile.fromJson({'id': '1', 'path': 'lesson-files/u/l/a.pdf', 'name': 'a.pdf', 'kind': 'pdf', 'pages': 3, 'mine': true});
      expect(f!.pdf, isTrue);
      expect(f.pages, 3);
      final safe = safeFileName('../../my homework (1).PDF');
      expect(safe.contains('/'), isFalse);
      expect(safe.contains('..'), isFalse);
      expect(safe.toLowerCase().endsWith('.pdf'), isTrue);
    });
  });

  group('Batch 7: the room link', () {
    test('two rooms find each other, the late one gets the board, ops flow both ways', () async {
      final hub = FakeHub();
      final tutorDoc = BoardDoc();
      tutorDoc.apply(tutorDoc.addOp(pen('early', 'tutor')));
      final heardByStudent = <Map<String, dynamic>>[];
      final heardByTutor = <Map<String, dynamic>>[];
      final tutor = RoomLink(
        transport: hub.join(),
        iAmTutor: true,
        snapshot: tutorDoc.snapshot,
        onOps: (ops, {required fromTutor, required from}) => heardByTutor.addAll(ops),
      )..open();
      await Future<void>.delayed(Duration.zero);
      final student = RoomLink(
        transport: hub.join(),
        iAmTutor: false,
        snapshot: () => [],
        onOps: (ops, {required fromTutor, required from}) {
          expect(fromTutor, isTrue);
          heardByStudent.addAll(ops);
        },
      )..open();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(student.peer, tutor.me);
      expect(tutor.peer, student.me);
      expect(heardByStudent.where((o) => o['o'] == 'add' && o['it']['id'] == 'early'), isNotEmpty);

      student.send([
        {'o': 'react', 'e': '👍'}
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(heardByTutor.single['e'], '👍');
      await tutor.close();
      await student.close();
    });
  });

  group('Batch 7: the lesson room screen', () {
    Future<void> openRoom(WidgetTester tester, FakeHub hub, {required bool tutor, Size size = const Size(1280, 800)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open'),
                onPressed: () async {
                  final r = await Navigator.of(context).push<Object?>(MaterialPageRoute(
                    builder: (_) => LessonRoomScreen(
                      room: 'lesson-test',
                      video: true,
                      iAmTutor: tutor,
                      transport: hub.join(),
                      callBuilder: (k) => Container(key: k, color: Colors.black, child: const Text('the call', key: Key('fake-call'))),
                    ),
                  ));
                  if (r == RoomExit.normalCall && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('normal call opened')));
                  }
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
    }

    tearDown(() {
      final v = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      v.resetPhysicalSize();
      v.resetDevicePixelRatio();
    });

    testWidgets('a computer shows the call and chat at the side, the board in the middle', (tester) async {
      final hub = FakeHub();
      await openRoom(tester, hub, tutor: true);
      expect(find.byKey(const Key('fake-call')), findsOneWidget);
      expect(find.byKey(const Key('room-board-canvas')), findsOneWidget);
      expect(find.byKey(const Key('room-tab-file')), findsOneWidget);
      expect(find.byKey(const Key('room-tab-video')), findsOneWidget);
      expect(find.byKey(const Key('room-normal-call')), findsOneWidget);
      expect(find.byKey(const Key('room-video-bubble')), findsNothing);
      expect(find.byKey(const Key('room-timer')), findsOneWidget); // the tutor can start a timer

      // drawing sends the stroke to the other side
      final canvas = tester.getCenter(find.byKey(const Key('room-board-canvas')));
      final g = await tester.startGesture(canvas);
      await g.moveBy(const Offset(40, 10));
      await g.moveBy(const Offset(40, 10));
      await g.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(hub.log.any((m) => (m['ops'] as List).any((o) => o['o'] == 'add')), isTrue);

      // a new page with squared paper
      await tester.tap(find.byKey(const Key('room-page-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Squared').last);
      await tester.pumpAndSettle();
      expect(find.text('Page 2 / 2'), findsOneWidget);

      // the timer goes to both sides
      await tester.tap(find.byKey(const Key('room-timer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-timer-5')));
      await tester.pumpAndSettle();
      expect(find.text('05:00'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(hub.log.any((m) => (m['ops'] as List).any((o) => o['o'] == 'timer' && o['total'] == 300000)), isTrue);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a phone shows the work area full screen with a video bubble; the bubble opens the call big', (tester) async {
      final hub = FakeHub();
      await openRoom(tester, hub, tutor: false, size: const Size(400, 800));
      expect(find.byKey(const Key('room-video-bubble')), findsOneWidget);
      expect(find.byKey(const Key('room-chat')), findsOneWidget);
      expect(find.byKey(const Key('room-timer')), findsNothing); // the student does not start timers
      await tester.tap(find.byKey(const Key('room-video-bubble')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-back-to-board')), findsOneWidget);
      await tester.tap(find.byKey(const Key('room-back-to-board')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-video-bubble')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the student follows the tutor\'s tab and timer; an older app on the other side gets a note', (tester) async {
      final hub = FakeHub();
      final tutor = hub.join();
      tutor.open((_) {}, (_) {});
      await openRoom(tester, hub, tutor: false);
      await tutor.send({
        'from': 'tutor-app',
        'tutor': true,
        'ops': [
          {'o': 'tab', 't': 'video'},
          {'o': 'timer', 'total': 120000, 'left': 60000, 'run': false},
        ]
      });
      await tester.pump();
      expect(find.text('01:00'), findsOneWidget);
      expect(find.byKey(const Key('room-yt-link')), findsNothing); // the student does not pick the video

      // a student cannot drive the tutor's room
      final hub2 = FakeHub();
      final student = hub2.join();
      student.open((_) {}, (_) {});
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await openRoom(tester, hub2, tutor: true);
      await student.send({
        'from': 'student-app',
        'tutor': false,
        'ops': [
          {'o': 'tab', 't': 'video'}
        ]
      });
      await tester.pump();
      expect(find.byKey(const Key('room-board-canvas')), findsOneWidget);

      // nobody answers for 20 seconds (an older app): the note shows, the call stays
      final hub3 = FakeHub();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      await openRoom(tester, hub3, tutor: true);
      expect(find.byKey(const Key('room-old-peer')), findsNothing);
      await tester.pump(const Duration(seconds: 21));
      expect(find.byKey(const Key('room-old-peer')), findsOneWidget);
      expect(find.byKey(const Key('fake-call')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('«open the normal call» asks once, then leaves the room for the normal call', (tester) async {
      final hub = FakeHub();
      await openRoom(tester, hub, tutor: true);
      await tester.tap(find.byKey(const Key('room-normal-call')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-normal-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fake-call')), findsNothing);
      expect(find.text('normal call opened'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
