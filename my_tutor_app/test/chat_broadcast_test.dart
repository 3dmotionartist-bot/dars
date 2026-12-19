import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/live_channel.dart';

void main() {
  group('Chat broadcast (19 Dec): chat messages by private broadcast', () {
    test('on when the server says true, off when it says false or does not know the setting', () {
      expect(chatBroadcastOn({'chat_broadcast': true}), isTrue);
      expect(chatBroadcastOn({'chat_broadcast': 'true'}), isTrue);
      expect(chatBroadcastOn({'chat_broadcast': false}), isFalse);
      expect(chatBroadcastOn({'chat_broadcast': 'false'}), isFalse);
      // A server without the chat broadcast migration sends no broadcasts: stay on postgres_changes there.
      expect(chatBroadcastOn({'realtime_public_fallback': true}), isFalse);
      expect(chatBroadcastOn({}), isFalse);
    });

    test('the message row is read from {type, event, payload} or as it is', () {
      final row = {'id': 7, 'conversation_id': 'c1', 'sender_id': 's1', 'body': 'hi'};
      expect(chatRowOf({'type': 'broadcast', 'event': 'message', 'payload': row}), row);
      expect(chatRowOf(row), row);
      expect(chatRowOf({'type': 'broadcast', 'event': 'message', 'payload': {'u': 'x'}}), isNull);
      expect(chatRowOf({'payload': {'id': 1}}), isNull); // no chat: not a message row
    });

    test('the app listens for "message" and "message_update" broadcasts, postgres_changes only on the public channel', () {
      final src = File('lib/data/backend.dart').readAsStringSync();
      expect(src.contains("onBroadcast(event: 'message',"), isTrue);
      expect(src.contains("onBroadcast(event: 'message_update',"), isTrue);
      expect(RegExp(r"table: 'messages', onlyOnPublic: bc").allMatches(src).length, 2,
          reason: 'insert and update on messages stay for the public fallback channel (and switch off with bc false)');
      expect(src.contains("'chat_broadcast'"), isTrue);
      final live = File('lib/services/live_channel.dart').readAsStringSync();
      expect(live.contains("if (onlyOnPublic && which != 'public') continue;"), isTrue);
    });

    test('the settings are read before the channel opens, and a stop in between opens nothing', () {
      final src = File('lib/state/app_state.dart').readAsStringSync();
      final start = src.indexOf('void _startRealtime() {');
      final body = src.substring(start, src.indexOf('void _openRealtime() {', start));
      expect(body.contains('refreshRealtimeMode()'), isTrue);
      expect(body.contains('gen == _realtimeGen && _channel == null'), isTrue);
      final stop = src.substring(src.indexOf('void _stopRealtime() {'));
      expect(stop.substring(0, 80).contains('_realtimeGen++'), isTrue);
    });

    test('the server migration sends to priv:dars-<member> and keeps older builds on postgres_changes', () {
      final sql = File('../my_tutor_backend/supabase/migrations/20261219000049_chat_broadcast.sql').readAsStringSync();
      expect(sql.contains("'priv:dars-' || member::text"), isTrue);
      expect(sql.contains('alter publication'), isFalse, reason: 'messages stays in the live change feed for older builds');
      expect(sql.contains("continue when new.blocked and member is distinct from new.sender_id"), isTrue);
    });
  });
}
