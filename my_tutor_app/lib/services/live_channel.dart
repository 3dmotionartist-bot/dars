/// Batch 8 (file 10): private live channels.
///
/// Every live channel is opened **private** first: Supabase Realtime then lets in only the people the server's
/// rules allow (batch 8 migration, `realtime_can_join`). Until batch L, older builds still use the public
/// channels of the same names, so:
/// - [LiveMode.both] (calls, lesson rooms, typing): the private channel and the public one are open together;
///   every message is sent on both with one id, and a message heard twice is passed on once. An older build
///   on the public channel still hears and is heard.
/// - [LiveMode.fallback] (my own chat / notification and wallet updates): the private channel only; the public
///   one is opened only if the private one is refused (a server without the batch 8 rules).
/// With the server setting `realtime_public_fallback` = false (batch L) only the private channels are opened.
///
/// The parts without Supabase ([LiveMerge], [messageId], [withMessageId]) are tested in test/batch8_test.dart.
library;

import 'dart:async';
import 'dart:math';

import 'package:supabase/supabase.dart'
    show ChannelResponse, PostgresChangePayload, PostgresChangeEvent, PostgresChangeFilter, RealtimeChannel, RealtimeChannelConfig, RealtimeSubscribeStatus, SupabaseClient;

enum LiveMode { both, fallback }

/// Session 1 (3): the name each channel is opened under. The private one is "priv:<topic>" (the server's
/// realtime_can_join reads the same rules from it); the public one keeps the name older builds know.
String channelName(String topic, String which) => which == 'private' ? 'priv:$topic' : topic;

/// The id added to each message so that a message heard on both channels is passed on once.
const liveIdKey = '_m';

final _rnd = Random();
String _newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 30).toRadixString(36)}';

/// [payload] with a message id beside it (older builds ignore the extra key).
Map<String, dynamic> withMessageId(Map<String, dynamic> payload, [String? id]) => {...payload, liveIdKey: id ?? _newId()};

/// The message id of a broadcast as it arrives: on the payload itself or inside {type, event, payload}.
String? messageId(Map<String, dynamic> m) {
  final own = m[liveIdKey];
  if (own is String && own.isNotEmpty) return own;
  final inner = m['payload'];
  if (inner is Map) {
    final v = inner[liveIdKey];
    if (v is String && v.isNotEmpty) return v;
  }
  return null;
}

/// Pure logic of a channel opened twice: which messages to pass on and what status to report.
class LiveMerge {
  LiveMerge({this.remember = 400});
  final int remember;
  final _seen = <String>{};
  final _order = <String>[];

  /// True the first time a message is heard; messages without an id (older builds) always pass.
  bool firstTime(Map<String, dynamic> m) {
    final id = messageId(m);
    if (id == null) return true;
    if (!_seen.add(id)) return false;
    _order.add(id);
    if (_order.length > remember) _seen.remove(_order.removeAt(0));
    return true;
  }

  final Map<String, RealtimeSubscribeStatus> _status = {};
  bool _up = false;

  /// One of the channels ([which]) changed. Returns the status to report, or null when nothing changes for the
  /// screen: "subscribed" when the first channel gets in (again); an error only when every channel opened has
  /// failed.
  RealtimeSubscribeStatus? update(String which, RealtimeSubscribeStatus s, {required int opened}) {
    _status[which] = s;
    if (_status.values.any((v) => v == RealtimeSubscribeStatus.subscribed)) {
      if (_up) return null;
      _up = true;
      return RealtimeSubscribeStatus.subscribed;
    }
    final allFailed = _status.length >= opened && _status.keys.every(failed);
    if (!allFailed) return null;
    _up = false;
    return s;
  }

  void forget(String which) => _status.remove(which);

  bool isUp(String which) => _status[which] == RealtimeSubscribeStatus.subscribed;
  bool failed(String which) {
    final s = _status[which];
    return s == RealtimeSubscribeStatus.channelError || s == RealtimeSubscribeStatus.timedOut || s == RealtimeSubscribeStatus.closed;
  }
}

typedef _PgSetup = RealtimeChannel Function(RealtimeChannel ch);

/// Chat broadcast (19 Dec): new builds get chat messages as private broadcasts ("message" / "message_update" on
/// "priv:dars-<my id>", sent by the server's messages_broadcast trigger) while the server setting `chat_broadcast`
/// is on. On unless the server says false; a server that does not know the setting (no chat broadcast migration)
/// counts as off, so the app stays on postgres_changes there.
bool chatBroadcastOn(Map<String, dynamic> settings) {
  if (!settings.containsKey('chat_broadcast')) return false;
  final v = settings['chat_broadcast'];
  return !(v == false || '$v' == 'false');
}

/// The saved message row inside a chat broadcast as it arrives: {type, event, payload: {row}} or the row itself.
/// Null when it is not a message row.
Map<String, dynamic>? chatRowOf(Map<String, dynamic> m) {
  final inner = m['payload'];
  final row = inner is Map ? Map<String, dynamic>.from(inner) : m;
  if (row['id'] == null || row['conversation_id'] == null) return null;
  return row;
}

/// A live channel opened private first (see the top of this file). Used like a [RealtimeChannel]:
/// add callbacks, then [subscribe]; [send] and [close].
class LiveChannel {
  LiveChannel(this._db, this.topic, {this.mode = LiveMode.both, this.self = false, required this.allowPublic});

  final SupabaseClient _db;
  final String topic;
  final LiveMode mode;
  final bool self;

  /// The server's `realtime_public_fallback` setting (true until batch L).
  final bool allowPublic;

  final _broadcast = <(String, void Function(Map<String, dynamic>))>[];
  final _pg = <(_PgSetup, bool)>[]; // (setup, only on the public channel)
  final _merge = LiveMerge();
  final Map<String, RealtimeChannel> _chs = {};
  void Function(RealtimeSubscribeStatus, Object?)? _onStatus;
  bool _closed = false;
  bool _privateWasUp = false;

  /// The channels open now ("private", "public"): shown in the call's debug line.
  String get opened => _chs.keys.where((k) => _merge.isUp(k)).join('+');

  LiveChannel onBroadcast({required String event, required void Function(Map<String, dynamic>) callback}) {
    _broadcast.add((event, callback));
    return this;
  }

  LiveChannel onPostgresChanges({
    required PostgresChangeEvent event,
    required String schema,
    required String table,
    PostgresChangeFilter? filter,
    required void Function(PostgresChangePayload) callback,
    // Chat broadcast: chat messages come by private broadcast; only if the private channel is refused and the
    // public one opens instead (a server without the batch 8 rules) do they come through postgres_changes there.
    bool onlyOnPublic = false,
  }) {
    _pg.add(((ch) => ch.onPostgresChanges(event: event, schema: schema, table: table, filter: filter, callback: callback), onlyOnPublic));
    return this;
  }

  LiveChannel subscribe([void Function(RealtimeSubscribeStatus status, Object? error)? onStatus]) {
    _onStatus = onStatus;
    _open('private');
    if (mode == LiveMode.both && allowPublic) _open('public');
    return this;
  }

  int get _expected => mode == LiveMode.both && allowPublic ? 2 : 1;

  void _open(String which) {
    if (_closed || _chs.containsKey(which)) return;
    // Session 1 (3): the private channel has its own name. Two channels with the same name on one connection
    // replace each other on the server (the second join closes the first), so only "public" stayed open.
    var ch = _db.channel(channelName(topic, which), opts: RealtimeChannelConfig(self: self, private: which == 'private'));
    for (final (event, cb) in _broadcast) {
      ch = ch.onBroadcast(event: event, callback: (m) {
        if (_merge.firstTime(m)) cb(m);
      });
    }
    for (final (setup, onlyOnPublic) in _pg) {
      if (onlyOnPublic && which != 'public') continue;
      ch = setup(ch);
    }
    _chs[which] = ch;
    ch.subscribe((s, err) {
      if (_closed) return;
      final out = _merge.update(which, s, opened: mode == LiveMode.fallback ? 1 : _expected);
      // Fallback: the private channel was refused before it ever opened (no batch 8 rules on this server).
      if (s == RealtimeSubscribeStatus.subscribed && which == 'private') _privateWasUp = true;
      if (mode == LiveMode.fallback && which == 'private' && !_privateWasUp && _merge.failed('private') && allowPublic && !_chs.containsKey('public')) {
        _drop('private');
        _open('public');
        return;
      }
      if (out != null) _onStatus?.call(out, err);
    });
  }

  void _drop(String which) {
    final ch = _chs.remove(which);
    _merge.forget(which);
    if (ch == null) return;
    unawaited(Future<void>.delayed(Duration.zero).then((_) => _db.removeChannel(ch)).catchError((_) => 'error'));
  }

  /// Sends on every channel that is open (on all when none is yet), with one id. Ok when any of them took it.
  Future<ChannelResponse> sendBroadcastMessage({required String event, required Map<String, dynamic> payload}) async {
    final body = withMessageId(payload);
    final targets = _chs.entries.where((e) => _merge.isUp(e.key)).toList();
    final list = targets.isEmpty ? _chs.entries.where((e) => !_merge.failed(e.key)).toList() : targets;
    var result = ChannelResponse.error;
    for (final e in list) {
      try {
        final r = await e.value.sendBroadcastMessage(event: event, payload: body);
        if (r == ChannelResponse.ok) result = ChannelResponse.ok;
        if (result != ChannelResponse.ok) result = r;
      } catch (_) {}
    }
    return result;
  }

  Future<void> close() async {
    _closed = true;
    final all = _chs.values.toList();
    _chs.clear();
    await Future<void>.delayed(Duration.zero); // never inside a realtime callback (see Backend.closeChannel)
    for (final ch in all) {
      try {
        await _db.removeChannel(ch);
      } catch (_) {}
    }
  }
}
