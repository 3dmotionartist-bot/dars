/// Feature 6 (21 Dec 2026): the group call through the media server (Cloudflare Realtime SFU).
///
/// One connection to the media server per phone. The phone sends its camera and microphone once (publish) and
/// receives each other person's video and sound from the media server (pull). Who sends what is kept on the
/// server (group_call_publish / group_call_peers); the Cloudflare key stays in the group-call edge function.
///
/// When the media server is not set up yet (the edge function answers not_set_up) the room keeps working without
/// video: the board and the chat do not depend on it.
library;

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/backend.dart';
import 'group_backend.dart';
import 'group_logic.dart';

enum GroupCallState { starting, live, notSetUp, failed, ended }

/// The video of one person in the room.
class GroupTile {
  GroupTile(this.userId, this.renderer);
  final String userId;
  final RTCVideoRenderer renderer;
  /// The sound, when it comes in a stream of its own (a browser plays it through this renderer).
  RTCVideoRenderer? audio;
  bool hasVideo = false;
}

class GroupCall {
  GroupCall({required this.groupId, required this.me, this.video = true, this.onChange});
  final String groupId;
  final String me;
  final bool video;
  final void Function()? onChange;

  final _b = Backend.I;
  RTCPeerConnection? _pc;
  MediaStream? _local;
  String? _session;
  GroupCallState state = GroupCallState.starting;
  String lastError = '';

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final Map<String, GroupTile> tiles = {}; // by user id
  final Set<String> _pulled = {}; // "<session>/<track>"
  final Map<String, RemoteTrack> _byMid = {}; // the media server's mid on this connection -> whose track
  final Map<String, String> _midOfKey = {};
  Future<void> _queue = Future<void>.value(); // one change of the connection at a time
  Timer? _poll;
  bool micOn = true;
  bool camOn = true;
  bool _closed = false;

  Future<void> _serial(Future<void> Function() f) => _queue = _queue.then((_) => _closed ? null : f()).catchError((Object e) {
        lastError = '$e';
      });

  Future<Map<String, dynamic>> _fn(Map<String, dynamic> body) => _b.groupCall({...body, 'group': groupId});

  Future<void> start() async {
    await localRenderer.initialize();
    try {
      _local = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        // Small video: up to 6 people on Syrian mobile data.
        'video': video ? {'width': {'ideal': 480}, 'height': {'ideal': 360}, 'frameRate': {'ideal': 15, 'max': 15}} : false,
      }).timeout(const Duration(seconds: 12));
    } catch (_) {
      try {
        _local = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false}).timeout(const Duration(seconds: 12));
      } catch (e) {
        lastError = '$e';
      }
    }
    camOn = (_local?.getVideoTracks().isNotEmpty ?? false);
    localRenderer.srcObject = _local;
    _changed();
    await _serial(_publish);
    if (state == GroupCallState.live) {
      unawaited(_serial(_sync));
      _poll = Timer.periodic(const Duration(seconds: 6), (_) => unawaited(_serial(_sync)));
    }
  }

  /// Someone said in the room's channel that they joined or left: look now instead of at the next poll.
  void peersChanged() => unawaited(_serial(_sync));

  Future<void> _publish() async {
    final local = _local;
    if (local == null) {
      state = GroupCallState.failed;
      _changed();
      return;
    }
    final pc = await createPeerConnection({
      'iceServers': await _b.iceServers(),
      'bundlePolicy': 'max-bundle',
      'sdpSemantics': 'unified-plan',
    });
    _pc = pc;
    pc.onTrack = _onTrack;
    pc.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed && !_closed) {
        state = GroupCallState.failed;
        _changed();
      }
    };
    final sent = <(RTCRtpTransceiver, String)>[];
    for (final t in local.getTracks()) {
      if (t.id == null) continue;
      final tr = await pc.addTransceiver(
        track: t,
        kind: t.kind == 'video' ? RTCRtpMediaType.RTCRtpMediaTypeVideo : RTCRtpMediaType.RTCRtpMediaTypeAudio,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendOnly, streams: [local]),
      );
      sent.add((tr, t.kind == 'video' ? 'video' : 'audio'));
    }
    final offer = await pc.createOffer({});
    await pc.setLocalDescription(offer);
    final r = await _fn({
      'action': 'publish',
      'offer': {'type': 'offer', 'sdp': offer.sdp},
      'tracks': [for (final (tr, name) in sent) {'mid': tr.mid, 'trackName': name}],
    });
    if (r['error'] != null) {
      state = r['error'] == 'not_set_up' ? GroupCallState.notSetUp : GroupCallState.failed;
      lastError = '${r['error']}';
      _changed();
      return;
    }
    final answer = r['answer'];
    if (answer is! Map || r['sessionId'] is! String) {
      state = GroupCallState.failed;
      _changed();
      return;
    }
    await pc.setRemoteDescription(RTCSessionDescription('${answer['sdp']}', '${answer['type']}'));
    _session = r['sessionId'] as String;
    await _b.groupCallPublish(groupId, _session!, [
      for (final (_, name) in sent) {'trackName': name, 'kind': name},
    ]);
    state = GroupCallState.live;
    _changed();
  }

  /// Pulls the tracks of people who joined, drops the tiles of people who left.
  Future<void> _sync() async {
    final pc = _pc, session = _session;
    if (pc == null || session == null || state != GroupCallState.live) return;
    final peers = await _b.groupCallPeers(groupId);
    for (final k in tracksGone(peers, _pulled)) {
      _pulled.remove(k);
      final mid = _midOfKey.remove(k);
      final who = mid == null ? null : _byMid.remove(mid)?.userId;
      if (who != null && !_byMid.values.any((t) => t.userId == who)) {
        final tile = tiles.remove(who);
        if (tile != null) await _disposeTile(tile);
      }
    }
    final want = tracksToPull(peers, _pulled, me: me);
    if (want.isEmpty) {
      _changed();
      return;
    }
    final r = await _fn({
      'action': 'pull',
      'session': session,
      'remote': [for (final t in want) {'sessionId': t.sessionId, 'trackName': t.trackName}],
    });
    if (r['error'] != null) {
      lastError = '${r['error']}';
      return;
    }
    for (final t in (r['tracks'] is List ? r['tracks'] as List : const [])) {
      if (t is! Map || t['mid'] == null) continue;
      final match = want.where((w) => w.sessionId == '${t['sessionId']}' && w.trackName == '${t['trackName']}');
      if (match.isEmpty) continue;
      _byMid['${t['mid']}'] = match.first;
      _midOfKey[match.first.key] = '${t['mid']}';
      _pulled.add(match.first.key);
    }
    final offer = r['offer'];
    if (r['renegotiate'] == true && offer is Map) {
      await pc.setRemoteDescription(RTCSessionDescription('${offer['sdp']}', '${offer['type']}'));
      final answer = await pc.createAnswer({});
      await pc.setLocalDescription(answer);
      await _fn({'action': 'renegotiate', 'session': session, 'answer': {'type': 'answer', 'sdp': answer.sdp}});
    }
    _changed();
  }

  Future<void> _onTrack(RTCTrackEvent e) async {
    final mid = e.transceiver?.mid;
    final who = mid == null ? null : _byMid[mid]?.userId;
    if (who == null || e.streams.isEmpty) return;
    final tile = tiles[who] ?? await _newTile(who);
    if (e.track.kind == 'video') {
      tile.renderer.srcObject = e.streams.first;
      tile.hasVideo = true;
    } else {
      // The sound: phones play it as it arrives; a browser needs it attached to a media element.
      final a = tile.audio ?? await _newRenderer();
      tile.audio = a;
      a.srcObject = e.streams.first;
    }
    _changed();
  }

  Future<RTCVideoRenderer> _newRenderer() async {
    final r = RTCVideoRenderer();
    await r.initialize();
    return r;
  }

  Future<GroupTile> _newTile(String who) async => tiles[who] = GroupTile(who, await _newRenderer());

  Future<void> _disposeTile(GroupTile t) async {
    t.renderer.srcObject = null;
    await t.renderer.dispose();
    t.audio?.srcObject = null;
    await t.audio?.dispose();
  }

  void toggleMic() {
    micOn = !micOn;
    for (final t in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = micOn;
    }
    _changed();
  }

  void toggleCam() {
    final v = _local?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (v.isEmpty) return;
    camOn = !camOn;
    for (final t in v) {
      t.enabled = camOn;
    }
    _changed();
  }

  void _changed() {
    if (!_closed) onChange?.call();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    state = GroupCallState.ended;
    _poll?.cancel();
    unawaited(_b.groupCallLeave(groupId).catchError((_) {}));
    try {
      await _pc?.close();
    } catch (_) {}
    for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await _local?.dispose();
    } catch (_) {}
    localRenderer.srcObject = null;
    await localRenderer.dispose();
    for (final t in tiles.values) {
      await _disposeTile(t);
    }
    tiles.clear();
  }
}
