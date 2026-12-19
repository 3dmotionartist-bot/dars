import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/live_channel.dart';
import 'package:supabase/supabase.dart' show RealtimeSubscribeStatus;

void main() {
  group(
      'Batch 8 (file 10): one message heard on two channels is passed on once',
      () {
    test('a message gets an id beside its payload, which older builds ignore',
        () {
      final m = withMessageId({
        'payload': {'from': 'a', 'sdp': 'x'}
      }, 'id1');
      expect(m[liveIdKey], 'id1');
      expect(m['payload'],
          {'from': 'a', 'sdp': 'x'}); // what an older build reads is unchanged
      expect(withMessageId({'u': 'me'})[liveIdKey], isNotEmpty);
      expect(withMessageId({})[liveIdKey] == withMessageId({})[liveIdKey],
          isFalse);
    });

    test('the id is found on the payload or inside {type, event, payload}', () {
      expect(messageId({'_m': 'a1', 'payload': {}}), 'a1');
      expect(
          messageId({
            'type': 'broadcast',
            'event': 'offer',
            'payload': {'_m': 'a2', 'payload': {}}
          }),
          'a2');
      expect(
          messageId({
            'payload': {'from': 'old build'}
          }),
          isNull);
    });

    test(
        'the second copy is dropped; messages from older builds (no id) always pass',
        () {
      final merge = LiveMerge();
      final msg = {
        '_m': 'x1',
        'payload': {'n': 1}
      };
      expect(merge.firstTime(msg), isTrue);
      expect(merge.firstTime({'type': 'broadcast', 'payload': msg}), isFalse);
      expect(
          merge.firstTime({
            'payload': {'n': 2}
          }),
          isTrue);
      expect(
          merge.firstTime({
            'payload': {'n': 2}
          }),
          isTrue);
    });

    test('old ids are forgotten after a while (memory stays small)', () {
      final merge = LiveMerge(remember: 3);
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(merge.firstTime({'_m': id}), isTrue);
      }
      expect(merge.firstTime({'_m': 'd'}), isFalse);
      expect(merge.firstTime({'_m': 'a'}),
          isTrue); // forgotten: long gone from the channel anyway
    });
  });

  group('Batch 8 (file 10): what the screen hears about the two channels', () {
    const sub = RealtimeSubscribeStatus.subscribed,
        err = RealtimeSubscribeStatus.channelError,
        timeout = RealtimeSubscribeStatus.timedOut;

    test('"connected" once, when the first channel is in', () {
      final m = LiveMerge();
      expect(m.update('private', sub, opened: 2), sub);
      expect(m.update('public', sub, opened: 2), isNull);
    });

    test(
        'a refused private channel (older server, or a call link from outside the chat) is not an error while the public one works',
        () {
      final m = LiveMerge();
      expect(m.update('private', err, opened: 2), isNull);
      expect(m.update('public', sub, opened: 2), sub);
      expect(m.isUp('public'), isTrue);
      expect(m.failed('private'), isTrue);
    });

    test(
        'an error only when every channel failed, and "connected" again when one comes back',
        () {
      final m = LiveMerge();
      expect(m.update('private', sub, opened: 2), sub);
      expect(m.update('public', sub, opened: 2), isNull);
      expect(m.update('public', timeout, opened: 2), isNull);
      expect(m.update('private', err, opened: 2), err);
      expect(m.update('private', sub, opened: 2), sub);
    });

    test('private only (after batch L): its error is reported', () {
      final m = LiveMerge();
      expect(m.update('private', err, opened: 1), err);
      m.forget('private');
      expect(m.update('public', sub, opened: 1), sub);
    });
  });

  group('Batch 8 (file 10): wiring', () {
    test('every live channel of the app goes through the private-first channel',
        () {
      final b = File('lib/data/backend.dart').readAsStringSync();
      expect(
          b,
          contains(
              "LiveChannel callChannel(String room) => liveChannel('dars-call-\$room');"));
      expect(
          b,
          contains(
              "liveChannel('dars-\${uid ?? 'anon'}', mode: LiveMode.fallback)"));
      expect(
          b,
          contains(
              "liveChannel('dars-wallet-\${uid ?? 'anon'}', mode: LiveMode.fallback)"));
      expect(
          b,
          contains(
              "LiveChannel typingChannel(String conversationId) => liveChannel('dars-typing-\$conversationId');"));
      expect(File('lib/room/room_link.dart').readAsStringSync(),
          contains("Backend.I.liveChannel('dars-room-\$room')"));
      // nothing opens a channel on its own any more
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        if (f.path.endsWith('live_channel.dart')) continue;
        expect(f.readAsStringSync().contains('db.channel('), isFalse,
            reason: f.path);
      }
      final live = File('lib/services/live_channel.dart').readAsStringSync();
      expect(
          live,
          contains(
              "RealtimeChannelConfig(self: self, private: which == 'private')"));
    });

    test(
        'the server setting turns the public channels on or off; unknown means off (18 Dec)',
        () {
      final b = File('lib/data/backend.dart').readAsStringSync();
      // Chat broadcast (19 Dec): read together with chat_broadcast in one query, before the channel opens.
      expect(b, contains("inFilter('key', ['realtime_public_fallback', 'chat_broadcast'])"));
      expect(b, contains("final v = m['realtime_public_fallback'];"));
      expect(b, contains("realtimePublic = v == true || '\$v' == 'true';"));
      expect(b, contains('bool realtimePublic = false;'));
      expect(File('lib/state/app_state.dart').readAsStringSync(),
          contains('unawaited(_b.refreshRealtimeMode().catchError((_) {}).whenComplete(() {'));
    });
  });
}
