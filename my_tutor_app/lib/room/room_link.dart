import 'dart:async';
import 'dart:math';

import 'package:supabase/supabase.dart' show RealtimeChannel, RealtimeChannelConfig, RealtimeSubscribeStatus;

import '../data/backend.dart';
import 'board_doc.dart' show opChunks;

/// Batch 7: how the lesson room's two apps talk, besides the call itself.
///
/// The call (live_call_screen.dart, unchanged) keeps its own realtime channel "dars-call-<room>", its
/// connection, relay, attendance and old board. The room adds a second channel, "dars-room-<room>", for the
/// board v2, the timer, YouTube, file pages, reactions and the computer screen share's signalling. An older
/// app never joins this channel, so it never receives anything it does not understand; it talks to the room
/// through the call as before.
///
/// Every message is {from, tutor, ops: [...]}. The first message of each side is a "hi"; the other side
/// answers with its own "hi" and everything already on the board ("snapshot"), so a person who joins late
/// or reconnects sees the same room.
abstract class RoomTransport {
  /// Starts listening. [onStatus] gets true once messages can be sent.
  void open(void Function(Map<String, dynamic> payload) onMessage, void Function(bool ready) onStatus);
  Future<bool> send(Map<String, dynamic> payload);
  Future<void> close();
}

/// Batch 9: the practice room's link — nothing is sent anywhere and nothing comes back.
class NoRoomTransport implements RoomTransport {
  @override
  void open(void Function(Map<String, dynamic>) onMessage, void Function(bool) onStatus) => onStatus(true);
  @override
  Future<bool> send(Map<String, dynamic> payload) async => true;
  @override
  Future<void> close() async {}
}

class SupabaseRoomTransport implements RoomTransport {
  SupabaseRoomTransport(this.room);
  final String room;
  RealtimeChannel? _ch;

  @override
  void open(void Function(Map<String, dynamic>) onMessage, void Function(bool) onStatus) {
    final ch = Backend.I.db.channel('dars-room-$room', opts: const RealtimeChannelConfig(self: false));
    _ch = ch;
    ch.onBroadcast(event: 'r', callback: (m) {
      final inner = m['payload'];
      onMessage(inner is Map ? Map<String, dynamic>.from(inner) : m);
    }).subscribe((status, err) => onStatus(status == RealtimeSubscribeStatus.subscribed));
  }

  @override
  Future<bool> send(Map<String, dynamic> payload) async {
    final ch = _ch;
    if (ch == null) return false;
    try {
      final r = await ch.sendBroadcastMessage(event: 'r', payload: {'payload': payload});
      return '$r' == 'ChannelResponse.ok';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> close() async {
    final ch = _ch;
    _ch = null;
    if (ch != null) await Backend.I.closeChannel(ch);
  }
}

/// The room's link to the other side: batching, chunking, "hi" and late-joiner snapshots.
class RoomLink {
  RoomLink({required this.transport, required this.iAmTutor, required this.snapshot, required this.onOps, this.onPeer});

  final RoomTransport transport;
  final bool iAmTutor;

  /// Everything on my side now, sent to a person who just arrived.
  final List<Map<String, dynamic>> Function() snapshot;

  /// Operations from the other side ([fromTutor]: sent by the tutor's app).
  final void Function(List<Map<String, dynamic>> ops, {required bool fromTutor, required String from}) onOps;

  /// The other side's room said hello (first time, or again after reconnecting).
  final void Function(String peer, {required bool tutor})? onPeer;

  final String me = _newId();
  bool ready = false;
  String? peer;
  final List<Map<String, dynamic>> _queue = [];
  Timer? _flush;
  Timer? _hello;
  int sent = 0;
  int heard = 0;

  static String _newId() {
    final r = Random.secure();
    return List.generate(10, (_) => r.nextInt(36).toRadixString(36)).join();
  }

  void open() {
    transport.open(_onMessage, (ok) {
      ready = ok;
      if (ok) {
        _sayHi();
        // Hellos repeat until the other side answers (it may open the room after me).
        _hello?.cancel();
        _hello = Timer.periodic(const Duration(seconds: 4), (_) {
          if (peer == null) _sayHi();
        });
      }
    });
  }

  void _sayHi({bool answer = false}) => _post([
        {'o': 'hi', 'v': 2, 'answer': answer}
      ]);

  /// Sends operations soon (several within 60 ms go as one message).
  void send(List<Map<String, dynamic>> ops) {
    _queue.addAll(ops);
    _flush ??= Timer(const Duration(milliseconds: 60), flushNow);
  }

  void flushNow() {
    _flush?.cancel();
    _flush = null;
    if (_queue.isEmpty) return;
    final ops = List<Map<String, dynamic>>.from(_queue);
    _queue.clear();
    for (final chunk in opChunks(ops)) {
      _post(chunk);
    }
  }

  void _post(List<Map<String, dynamic>> ops) {
    sent++;
    unawaited(transport.send({'from': me, 'tutor': iAmTutor, 'ops': ops}));
  }

  void _onMessage(Map<String, dynamic> m) {
    final from = '${m['from'] ?? ''}';
    if (from.isEmpty || from == me) return;
    final to = m['to'];
    if (to != null && to != me) return;
    heard++;
    final fromTutor = m['tutor'] == true;
    final raw = m['ops'];
    if (raw is! List) return;
    final ops = <Map<String, dynamic>>[];
    for (final o in raw) {
      if (o is! Map) continue;
      final op = Map<String, dynamic>.from(o);
      if (op['o'] == 'hi') {
        final isNew = peer != from;
        peer = from;
        onPeer?.call(from, tutor: fromTutor);
        // A new person (or the same person back with a new app id): answer and send what is on the board.
        if (isNew || op['answer'] != true) {
          if (op['answer'] != true) _sayHi(answer: true);
          for (final chunk in opChunks(snapshot())) {
            sent++;
            unawaited(transport.send({'from': me, 'to': from, 'tutor': iAmTutor, 'ops': chunk}));
          }
        }
        continue;
      }
      ops.add(op);
    }
    if (ops.isNotEmpty) onOps(ops, fromTutor: fromTutor, from: from);
  }

  Future<void> close() async {
    flushNow();
    _hello?.cancel();
    _flush?.cancel();
    await transport.close();
  }
}
