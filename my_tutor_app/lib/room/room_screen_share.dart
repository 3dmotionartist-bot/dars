import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../data/backend.dart';

/// Batch 7 (13.1, was 7.3): camera and screen share at the same time, on computers (owner question 4,
/// chosen for now).
///
/// The normal call (unchanged) sends one video: the camera, or the screen instead of it. In the lesson room a
/// computer can also send its screen over a second connection that only carries the screen, one way, from
/// the person sharing to the other person. It uses the same relay servers as the call (Backend.iceServers),
/// and its offer / answer / ice messages go over the room's channel as "scr" operations. Any device can
/// watch a shared screen; only computers start one.
class ScreenShareLink {
  ScreenShareLink({required this.send, required this.onRemote, required this.onState});

  /// Sends one "scr" operation to the other side.
  final void Function(Map<String, dynamic> op) send;

  /// The other person's screen arrived (or went: null).
  final void Function(MediaStream? stream) onRemote;

  /// Something changed (for the screen to redraw).
  final void Function() onState;

  RTCPeerConnection? _out; // my screen to the other side
  RTCPeerConnection? _in; // the other side's screen to me
  MediaStream? local;
  MediaStream? remote;
  String _outId = '';
  String _inId = '';
  final List<RTCIceCandidate> _early = [];
  bool _inRemoteSet = false;
  String lastError = '';

  bool get sharing => local != null;
  bool get watching => remote != null;

  Future<List<Map<String, dynamic>>> _ice() async {
    try {
      return await Backend.I.iceServers();
    } catch (_) {
      return const [
        {'urls': 'stun:stun.l.google.com:19302'}
      ];
    }
  }

  /// Starts sending [screen] (already captured by the caller, with the same picker as the call).
  Future<void> start(MediaStream screen) async {
    if (local != null && local != screen) await stop();
    // a new offer for the same screen (the viewer asked again): only the connection is replaced
    final old = _out;
    _out = null;
    try {
      await old?.close();
    } catch (_) {}
    local = screen;
    _outId = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final id = _outId;
    final pc = await createPeerConnection({'iceServers': await _ice(), 'sdpSemantics': 'unified-plan'});
    _out = pc;
    pc.onIceCandidate = (c) {
      if (c.candidate == null || _outId != id) return;
      send({'o': 'scr', 't': 'ice', 'sid': id, 'dir': 'out', 'c': c.candidate, 'm': c.sdpMid, 'i': c.sdpMLineIndex});
    };
    for (final t in screen.getVideoTracks()) {
      await pc.addTrack(t, screen);
      t.onEnded = () => unawaited(stop());
    }
    final offer = await pc.createOffer({'offerToReceiveAudio': false, 'offerToReceiveVideo': false});
    await pc.setLocalDescription(offer);
    send({'o': 'scr', 't': 'offer', 'sid': id, 'sdp': offer.sdp, 'type': offer.type});
    onState();
  }

  /// Asks the sharer to send the offer again (the viewer arrived late or reconnected).
  void askAgain() => send({'o': 'scr', 't': 'again'});

  /// Stops my screen.
  Future<void> stop() async {
    final pc = _out, s = local;
    _out = null;
    local = null;
    if (_outId.isNotEmpty) send({'o': 'scr', 't': 'stop', 'sid': _outId});
    _outId = '';
    for (final t in s?.getTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await pc?.close();
    } catch (_) {}
    onState();
  }

  Future<void> _closeIn() async {
    final pc = _in;
    _in = null;
    _inId = '';
    _inRemoteSet = false;
    _early.clear();
    remote = null;
    onRemote(null);
    try {
      await pc?.close();
    } catch (_) {}
  }

  /// An operation from the other side.
  Future<void> onOp(Map<String, dynamic> op) async {
    try {
      switch (op['t']) {
        case 'offer':
          await _closeIn();
          final id = '${op['sid'] ?? ''}';
          _inId = id;
          final pc = await createPeerConnection({'iceServers': await _ice(), 'sdpSemantics': 'unified-plan'});
          _in = pc;
          pc.onTrack = (e) {
            if (_inId != id || e.streams.isEmpty) return;
            remote = e.streams.first;
            onRemote(remote);
          };
          pc.onIceCandidate = (c) {
            if (c.candidate == null || _inId != id) return;
            send({'o': 'scr', 't': 'ice', 'sid': id, 'dir': 'in', 'c': c.candidate, 'm': c.sdpMid, 'i': c.sdpMLineIndex});
          };
          await pc.setRemoteDescription(RTCSessionDescription('${op['sdp']}', '${op['type'] ?? 'offer'}'));
          _inRemoteSet = true;
          for (final c in _early) {
            await pc.addCandidate(c);
          }
          _early.clear();
          final answer = await pc.createAnswer();
          await pc.setLocalDescription(answer);
          send({'o': 'scr', 't': 'answer', 'sid': id, 'sdp': answer.sdp, 'type': answer.type});
        case 'answer':
          if (op['sid'] == _outId && _out != null) {
            await _out!.setRemoteDescription(RTCSessionDescription('${op['sdp']}', '${op['type'] ?? 'answer'}'));
          }
        case 'ice':
          final c = RTCIceCandidate('${op['c']}', op['m'] as String?, (op['i'] as num?)?.toInt());
          if (op['dir'] == 'out') {
            // the sharer's candidate, for my incoming connection
            if (op['sid'] != _inId) return;
            if (_in != null && _inRemoteSet) {
              await _in!.addCandidate(c);
            } else {
              _early.add(c);
            }
          } else if (op['sid'] == _outId && _out != null) {
            await _out!.addCandidate(c);
          }
        case 'stop':
          if (op['sid'] == _inId) await _closeIn();
        case 'again':
          final s = local;
          if (s != null) await start(s);
      }
    } catch (e) {
      lastError = 'screen: $e';
    }
    onState();
  }

  Future<void> dispose() async {
    await stop();
    await _closeIn();
  }
}
