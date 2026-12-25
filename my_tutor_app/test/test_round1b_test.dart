// Test round 1, second part (23 Dec 2026): the small items from the owner's list and the gaps closed in items 1-7.
// Z.7 recording chip pinned, Z.11 admin recordings list refreshes, 3.1 rating box waits for the filter sheet,
// Y.5 group lessons show without pulling down, X.16 shrink follows the camera's size at once, T.5 reconnect groups.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/group/group_screens.dart' show groupListReloadEvery;
import 'package:my_tutor_app/services/call_logic.dart';
import 'package:my_tutor_app/widgets/after_lesson_prompt.dart' show homeIsOnTop;

String _src(String path) => File(path).readAsStringSync();

void main() {
  group('Z.7 the recording chip in the room', () {
    test('is pinned at the start of the top bar, outside the scrolling part, and shown once', () {
      final src = _src('lib/room/lesson_room_screen.dart');
      expect(src, contains("RecordChip(key: const Key('room-record-pinned')"));
      expect('RecordChip('.allMatches(src).length, 1);
      final pinned = src.indexOf("Key('room-record-pinned')");
      final scroll = src.indexOf('scrollDirection: Axis.horizontal', src.indexOf('Widget _topBar('));
      expect(pinned, lessThan(scroll));
    });
  });

  group('Z.11 the admin recordings list', () {
    test('loads again each time its page opens and every 15 s while it is open', () {
      final js = _src('../my_tutor_admin/app.js');
      expect(js, contains('const FRESH = ["agechanges", "deletions", "recordings", "today", "premium"];'), reason: '24 Dec: the Premium plan page too');
      expect(js, contains('const RECORDINGS_REFRESH_MS = 15000;'));
      expect(js, contains('(S.page === "recordings" || S.page === "premium" || S.page === "today") && document.visibilityState === "visible" && idle()'));
    });
  });

  group('3.1 the rating box', () {
    testWidgets('waits while a sheet is open over the home screen', (tester) async {
      late BuildContext home;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        home = c;
        return const SizedBox();
      })));
      expect(homeIsOnTop(ModalRoute.of(home)), isTrue);
      showModalBottomSheet<void>(context: home, builder: (_) => const SizedBox(height: 100, child: Text('filters')));
      await tester.pumpAndSettle();
      expect(homeIsOnTop(ModalRoute.of(home)), isFalse);
      Navigator.of(home).pop();
      await tester.pumpAndSettle();
      expect(homeIsOnTop(ModalRoute.of(home)), isTrue);
    });
    test('the prompt checks it before asking', () {
      expect(_src('lib/widgets/after_lesson_prompt.dart'), contains('if (!homeIsOnTop(ModalRoute.of(context))) return;'));
    });
  });

  group('Y.5 group lessons without pulling down', () {
    test('the home card follows the switch with the regular reload, and the open list reloads every minute', () {
      expect(_src('lib/state/app_state.dart'), contains('await loadGroupLessonsOn();\n      notifyListeners();'));
      expect(groupListReloadEvery, const Duration(seconds: 60));
      expect(_src('lib/group/group_screens.dart'), contains('_load(quiet: true)'));
    });
  });

  group('X.16 gap: the shrink is set as soon as the camera size is known', () {
    test('the preview size change re-applies it', () {
      final src = _src('lib/screens/shared/live_call_screen.dart');
      expect(src, contains('_local.onResize = () {'));
    });
  });

  group('T.5 gap: each reconnect in one of network / turn / server / peer', () {
    final t0 = DateTime(2026, 12, 23, 12);
    test('groups', () {
      expect(reconnectGroup('offline'), 'network');
      expect(reconnectGroup('ice'), 'network');
      expect(reconnectGroup('ice', viaRelay: true), 'turn');
      expect(reconnectGroup('relay'), 'turn');
      expect(reconnectGroup('signal'), 'server');
      expect(reconnectGroup('peer'), 'peer');
    });
    test('a relay that stops answering turns an open reconnect into a turn one', () {
      final log = ReconnectLog()
        ..start('ice', t0)
        ..start('relay', t0.add(const Duration(seconds: 6)))
        ..end(t0.add(const Duration(seconds: 40)))
        ..start('signal', t0.add(const Duration(minutes: 2)))
        ..end(t0.add(const Duration(minutes: 2, seconds: 5)));
      expect(log.summary(), '2 reconnects, 45 s (turn 1, server 1): turn/relay 40s, server/signal 5s');
    });
    test('the call marks the route and the relay', () {
      final src = _src('lib/screens/shared/live_call_screen.dart');
      expect(src, contains("_reconnects.start('ice', DateTime.now(), viaRelay: _diag.selected.contains('relay'));"));
      expect(src, contains("if (_everConnected) _reconnects.start('relay', DateTime.now());"));
    });
  });
}
