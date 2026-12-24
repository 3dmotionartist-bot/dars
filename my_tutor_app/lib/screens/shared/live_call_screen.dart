import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart' show RealtimeSubscribeStatus;

import '../../data/backend.dart';
import '../../data/models.dart' show UserRole;
import '../../l10n.dart';
import '../../room/participation.dart' show AudioLevelReader;
import '../../services/crash_report.dart';
import '../../services/data_saver.dart';
import '../../services/media_choice.dart';
import '../../services/board_sync.dart';
import '../../services/call_logic.dart';
import '../../services/call_native.dart';
import '../../services/call_window.dart';
import '../../services/net_check.dart';
import '../../services/platform_caps.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/screen_picker.dart';

/// Real voice / video call inside the app (Android and web app).
///
/// Both people open the same "room". They find each other through Supabase Realtime
/// (hello / offer / answer / ice / bye messages) and then talk directly with WebRTC.
/// When a direct route is impossible (most mobile networks), the TURN relay set in the
/// admin dashboard carries the call. The browser call page (my_tutor_call/) speaks the same protocol.
///
/// Round D: when the connection fails, both sides rebuild it ("restart" with a counter, D3) and retry by
/// themselves for a minute, then offer "Try again"; the reason is kept (D0, long-press the status text);
/// "declined" / "cancelled" reach the other side at once (D4); a call service keeps the microphone working
/// outside the app (D2).
/// Batch 2-fix: how long the call screen may stay on "preparing" before it says the call could not start.
const callStartTimeoutSeconds = 30;

class LiveCallScreen extends StatefulWidget {
  const LiveCallScreen({
    super.key,
    required this.room,
    required this.video,
    this.peerName = '',
    this.myName = '',
    this.testMode = false,
    this.outgoing = false,
    this.direct = false,
    this.callWindow,
    this.onAudioLevels,
  });

  /// Batch 10 (14.6): every second while connected, the sound level of my microphone and of the other
  /// person's voice (0–1, null when not known). Only the tutor's lesson room asks for it.
  final void Function(double? mine, double? peer)? onAudioLevels;

  /// Round I1b (1.2): the lesson window of a chat call. When the lesson time is over the call is not
  /// dropped: both people see a notice, and it closes after the grace minutes.
  final Future<CallWindow?>? callWindow;

  final String room;
  final bool testMode;
  final bool video;
  final String peerName;
  final String myName;

  /// A call I started that rings the other person ("No answer" after a minute, "missed call" if it ends
  /// before they join). Meetings and lessons just wait.
  final bool outgoing;

  /// A one-to-one call from a chat (either side): when the other person hangs up, the call ends here too.
  /// Meetings and lessons keep waiting, so people can leave and come back.
  final bool direct;

  @override
  State<LiveCallScreen> createState() => _LiveCallScreenState();

  /// Session 1 (1): set while a call screen frees the camera and the microphone. A new call waits for it
  /// before it asks for the camera: asked too early, the camera is still held ("Camera error: 2") and the
  /// tablet hung on «جارٍ التحضير…».
  static Future<void> _mediaFree = Future<void>.value();

  /// For tests: a call that is still freeing the camera until [f] completes.
  @visibleForTesting
  static void debugHoldMedia(Future<void> f) => _mediaFree = f;

  /// Waits until the last call screen has let go of the camera and microphone (at most [max]).
  static Future<void> waitMediaFree({Duration max = const Duration(seconds: 4)}) =>
      _mediaFree.timeout(max, onTimeout: () {});

  /// Session 1 (1): the lesson room's call ends here before the normal call opens: says goodbye to the other
  /// person and frees the camera and microphone, then returns (at most [max]).
  static Future<void> endIn(GlobalKey key, {Duration max = const Duration(seconds: 4)}) async {
    final st = key.currentState;
    if (st is _LiveCallScreenState) await st._endForHandOver().timeout(max, onTimeout: () {});
  }

  /// Session 2 (J.8): "Take a photo" in the lesson room. On Android the call holds the camera, so the
  /// phone's camera app could not open it. This lets go of the call's camera (the voice and the board go
  /// on) and returns what gives it back once the photo is taken. Null when this call has no camera.
  static Future<Future<void> Function()?> lendCamera(GlobalKey key) async {
    final st = key.currentState;
    if (st is _LiveCallScreenState) return st._lendCamera();
    return null;
  }

  /// Feature 7 (21 Dec): the call's own sound for a lesson recording (the web records these streams):
  /// (my stream, the other person's stream). Nulls when there is no call yet.
  static (MediaStream?, MediaStream?) streams(GlobalKey key) {
    final st = key.currentState;
    if (st is _LiveCallScreenState) return (st._stream, st._remote.srcObject);
    return (null, null);
  }

  /// Feature 7 (21 Dec): whether my microphone is on in the call (null: no call). A recording keeps silence while
  /// it is off.
  static bool? micOn(GlobalKey key) {
    final st = key.currentState;
    if (st is _LiveCallScreenState) return st._micOn;
    return null;
  }

  /// 20 Dec (9): the lesson room's data-saver switch, applied to the call that is on now.
  static void setDataSaver(GlobalKey key, DataSaverMode m) {
    final st = key.currentState;
    if (st is _LiveCallScreenState) st._setDataSaver(m);
  }
}

/// Session 1 (1): how long a new call waits for the camera before it carries on as a voice call.
const cameraWait = Duration(seconds: 12);

enum _Phase { starting, waiting, connecting, connected, reconnecting, failed, noAnswer, declined, denied, offline, full, ended }

class _LiveCallScreenState extends State<LiveCallScreen> {
  static const _ringSeconds = 60;
  static const _connectSeconds = 25;

  final _me = _newId();
  final _local = RTCVideoRenderer();
  final _remote = RTCVideoRenderer();

  LiveChannel? _ch;
  RTCPeerConnection? _pc;
  MediaStream? _stream;
  List<Map<String, dynamic>> _ice = const [];
  bool _hasRelay = false;

  String? _peer;
  String _peerName = '';
  bool _peerWentAway = false; // Test 1d (T3): the other person was here and left (shown while waiting)
  int _peerSeen = 0;
  final _joinedAt = DateTime.now().millisecondsSinceEpoch;
  bool _remoteSet = false;
  final List<RTCIceCandidate> _pendingIce = [];

  _Phase _phase = _Phase.starting;

  Timer? _startWatch;
  bool _micOn = true;
  bool _camOn = true;
  bool _speaker = true;
  bool _remoteVideo = false;
  bool _closing = false;
  DateTime? _connectedAt;

  // screen sharing
  MediaStream? _screen;
  bool _sharing = false;
  bool _peerSharing = false;

  // shared notes board: my lines in teal, the other person's in orange
  bool _board = false;
  bool _boardUnseen = false;
  final List<_Stroke> _strokes = [];
  _Stroke? _drawing;
  int _sentPoints = 0;
  int _strokeNo = 0;
  Timer? _flush;

  // connection diagnostics (shown small at the bottom of the call screen; long-press the status to show)
  int _sent = 0;
  int _heard = 0;
  String _chStatus = '…';
  String _lastError = '';
  final IceDiag _diag = IceDiag();
  final ReconnectLog _reconnects = ReconnectLog(); // T.5: each «Reconnecting» with its cause
  bool _showDiag = false;

  // Round D (D3): rebuilding the connection on both sides; automatic retries for a minute
  int _gen = 0; // which connection this is (both sides move to the higher number on a restart)
  int _peerGen = 0;
  bool _peerRestart = false; // the other side understands "restart" (new apps); older ones get an ICE restart
  String _peerUid = ''; // the other person's account (to recognise them rejoining with a new id)
  bool _pcUsed = false; // the current connection already took part in an offer / answer
  final Map<int, List<RTCIceCandidate>> _futureIce = {};
  DateTime? _failStart;
  int _retryN = 0;
  Timer? _retryTimer;
  Timer? _discTimer;
  bool _iceRefreshed = false;
  bool _relayWarn = false;

  // Build 83: this device's own internet is off (then the relay is not blamed), and the look every 2 s for
  // its return, which retries the call at once.
  bool _netOff = false;
  Timer? _netWatch;

  /// Build 83: is this device online? (null: can't tell; never asked in tests)
  Future<bool?> _online() => widget.testMode ? Future<bool?>.value(null) : deviceOnline();

  /// Build 83: while the internet is off, look every 2 s; when it is back, retry the call straight away with a
  /// fresh minute of retries (it used to wait for the next step of a 20-second back-off).
  void _watchNetwork() {
    if (_netWatch != null) return;
    var asking = false;
    _netWatch = Timer.periodic(netWatchEvery, (t) async {
      if (asking) return;
      asking = true;
      try {
        final online = await _online();
        if (!mounted || _closing) {
          t.cancel();
          return;
        }
        if (online == false) return;
        t.cancel();
        _netWatch = null;
        _netOff = false;
        _failStart = DateTime.now();
        _retryN = 0;
        _iceRefreshed = false;
        _relayWarn = false;
        if (mounted) setState(() {});
        if (_peer == null) {
          if (_phase == _Phase.offline) _set(_Phase.waiting);
          _sayHello();
        } else if (_phase != _Phase.connected) {
          _reconnects.start('signal', DateTime.now());
          _set(_Phase.reconnecting);
          _retryTimer?.cancel();
          unawaited(_restartCall());
        }
      } finally {
        asking = false;
      }
    });
  }

  // Round D (D4)
  bool _everConnected = false;
  bool _declined = false;
  bool _missedSent = false;
  bool _videoFallback = false; // camera unavailable: this video call continues as a voice call
  bool _weak = false; // weak-internet mode: voice + board only
  bool _peerWeak = false;
  RTCRtpSender? _shareSender; // screen share in a voice call (a video track added for it)

  bool get _video => widget.video && !_videoFallback;
  String get _myUid => widget.testMode ? '' : (Backend.I.uid ?? '');

  /// Test 1d (T3): whether I am the tutor of this lesson (the test screen has no account: not a tutor).
  bool get _iAmTutor {
    try {
      return Provider.of<AppState>(context, listen: false).role == UserRole.tutor;
    } catch (_) {
      return false;
    }
  }

  Timer? _hello;
  Timer? _ring;
  Timer? _connectTimer;
  Timer? _clock;

  static String _newId() {
    final r = Random.secure();
    return List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
  }

  @override
  void initState() {
    super.initState();
    _peerName = widget.peerName;
    _speaker = widget.video;
    // only a video call may turn sideways; a voice call is held to the ear and stays upright
    if (!kIsWeb && widget.video) SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _start();
    widget.callWindow?.then(_watchLessonEnd, onError: (_) {});
    if (widget.onAudioLevels != null) _levelTimer = Timer.periodic(const Duration(seconds: 1), (_) => _readLevels());
  }

  // Batch 10 (14.6): sound levels for the tutor's participation meter.
  Timer? _levelTimer;
  final _soundLevels = AudioLevelReader();
  bool _readingLevels = false;

  Future<void> _readLevels() async {
    final pc = _pc, cb = widget.onAudioLevels;
    if (pc == null || cb == null || _phase != _Phase.connected || _readingLevels) return;
    _readingLevels = true;
    try {
      final stats = await pc.getStats();
      final l = _soundLevels.read([for (final r in stats) (r.type, r.values)]);
      if (mounted && !_closing) cb(_micOn ? l.mine : 0, l.peer);
    } catch (_) {
      // no statistics on this phone: the meter shows only the board and the notes
    } finally {
      _readingLevels = false;
    }
  }

  Timer? _lessonEndTimer;
  Timer? _lessonCloseTimer;

  void _watchLessonEnd(CallWindow? w) {
    if (!mounted || w == null || w.anytime || w.endsAt == null) return;
    final now = DateTime.now();
    final close = w.endsAt!.add(Duration(minutes: w.graceMinutes));
    Duration left(DateTime t) => t.isAfter(now) ? t.difference(now) : Duration.zero;
    _lessonEndTimer = Timer(left(w.endsAt!), () {
      if (!mounted || _closing) return;
      final mins = close.difference(DateTime.now()).inMinutes.clamp(0, w.graceMinutes);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(lessonEndedText(mins == 0 ? 1 : mins, ar: Localizations.localeOf(context).languageCode == 'ar')),
        duration: const Duration(seconds: 8),
        behavior: SnackBarBehavior.floating,
      ));
    });
    _lessonCloseTimer = Timer(left(close), () {
      if (mounted && !_closing) _hangUp();
    });
  }

  // ------------------------------------------------------------------ setup
  Future<void> _start() async {
    await Backend.I.init();
    await _local.initialize();
    await _remote.initialize();
    if (widget.video) await _loadVideoCap();
    const audio = {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true};
    // Batch 4 (12.5): the camera / microphone picked on the check screen; if it is gone, the usual ones.
    final choice = await MediaChoice.load();
    _backCam = widget.video && choice.cameraId.isNotEmpty && choice.cameraFacing == 'environment'; // Session 1 (8)
    // Session 1 (1): the call that was open before (the lesson room's) may still be freeing the camera.
    await LiveCallScreen.waitMediaFree();
    if (!mounted) return;
    Map<String, dynamic> videoBase() => {
          'facingMode': 'user',
          'width': {'ideal': (_capHeight * 4 / 3).round()},
          'height': {'ideal': _capHeight},
          'frameRate': {'ideal': 24, 'max': 24},
        };
    try {
      try {
        _stream = await navigator.mediaDevices.getUserMedia({
          'audio': choice.audio(audio),
          // Camera at most 640×480 at 24 frames a second by default ("ideal": phones pick the nearest they have).
          'video': widget.video ? choice.video(videoBase()) : false,
        }).timeout(cameraWait); // Session 1 (1): a camera that never answers is not a screen stuck on «جارٍ التحضير…»
      } catch (e) {
        if (choice.cameraId.isEmpty && choice.micId.isEmpty) rethrow;
        _note('media-choice', e);
        _stream = await navigator.mediaDevices.getUserMedia({'audio': audio, 'video': widget.video ? videoBase() : false}).timeout(cameraWait);
      }
    } catch (e) {
      _note('media', e);
      if (widget.video) {
        // D4: the camera is busy, broken or not allowed — continue as a voice call instead of failing.
        try {
          _stream = await navigator.mediaDevices.getUserMedia({'audio': audio, 'video': false}).timeout(cameraWait);
          _videoFallback = true;
        } catch (e2) {
          _note('media', e2);
        }
      }
      if (_stream == null && !widget.testMode) {
        _set(_Phase.denied);
        return;
      }
    }
    if (!mounted) return _cleanup();
    if (choice.startCameraOff && widget.video) {
      // Batch 4 (12.5): join with the camera off; the camera button turns it on.
      _camOn = false;
      for (final t in _stream?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
        t.enabled = false;
      }
    }
    _local.srcObject = _stream;
    if (_videoFallback) {
      _speaker = false;
      toast(context, context.isAr ? 'الكاميرا غير متاحة — تستمر المكالمة صوتياً' : 'Camera unavailable — continuing as a voice call',
          icon: Icons.videocam_off_rounded);
    }
    if (!kIsWeb) {
      try {
        await Helper.setSpeakerphoneOn(_speaker);
      } catch (_) {}
    }
    // D2: the call service (microphone keeps working outside the app) and the screen kept on.
    CallNative.onHangUp = _hangUp;
    if (mounted) {
      final ar = context.isAr;
      CallNative.active(true,
          video: _video,
          title: _peerName.isNotEmpty ? _peerName : 'Dars',
          text: ar ? 'مكالمة جارية' : 'Call in progress',
          hangUp: ar ? 'إنهاء' : 'Hang up');
    }
    _applyProximity();
    _ice = await Backend.I.iceServers();
    _hasRelay = _ice.any((s) => '${s['urls']}'.contains('turn'));
    _diag.relayHost = relayHostOf(_ice);
    await _newPeer();
    _join();
    // Batch 2-fix: never "preparing" for ever — if the call room cannot be reached in time, say so.
    _startWatch = Timer(const Duration(seconds: callStartTimeoutSeconds), () {
      if (mounted && _phase == _Phase.starting) {
        _note('start', 'the call room did not answer in $callStartTimeoutSeconds s');
        _set(_Phase.failed);
      }
    });
    // Only a call I started rings with a time limit; a meeting or lesson room waits for the other person.
    if (widget.outgoing) {
      _ring = Timer(const Duration(seconds: _ringSeconds), () {
        if (_peer == null && _phase == _Phase.waiting) {
          _set(_Phase.noAnswer);
          _endedUnanswered();
        }
      });
    }
  }

  /// Keeps the reason of a failed step instead of swallowing it (D3); shown in the details line.
  void _note(String where, Object e) {
    _lastError = '$where: $e';
    if (_lastError.length > 160) _lastError = _lastError.substring(0, 160);
    _diag.lastError = _lastError;
  }

  Future<void> _newPeer() async {
    final old = _pc;
    _pc = null;
    if (old != null) {
      _usedBytes += await _bytesOf(old); // 20 Dec (9): the data the old connection used counts too
      try {
        await old.close();
      } catch (_) {}
    }
    _remoteSet = false;
    _pcUsed = false;
    _pendingIce.clear();
    _shareSender = null;
    _diag.resetRoutes();
    final gen = _gen;
    final pc = await createPeerConnection({'iceServers': _ice, 'sdpSemantics': 'unified-plan'});
    await _openBoardChannel(pc);
    // 7.0 (crash 30 Nov, build 55: "addTrack(): track is null"): the camera stream can be replaced or
    // stopped while the connection is being rebuilt. Use one stream for the whole loop, skip a track that
    // is gone, and never let one track stop the call (the next rebuild adds it again).
    final stream = _stream;
    for (final t in stream?.getTracks() ?? const <MediaStreamTrack>[]) {
      if (stream == null || t.id == null) continue;
      final RTCRtpSender sender;
      try {
        sender = await pc.addTrack(t, stream);
      } catch (e) {
        _note('addTrack', e);
        continue;
      }
      final screen = _screen;
      if (t.kind == 'video' && _sharing && screen != null && screen.getVideoTracks().isNotEmpty) {
        await sender.replaceTrack(screen.getVideoTracks().first);
      }
    }
    pc.onIceCandidate = (c) {
      if (c.candidate == null) return;
      _diag.addLocal(c.candidate);
      if (_peer == null) return;
      _send('ice', {
        'to': _peer,
        'gen': gen,
        'candidate': {'candidate': c.candidate, 'sdpMid': c.sdpMid, 'sdpMLineIndex': c.sdpMLineIndex},
      });
    };
    pc.onIceGatheringState = (s) => _diag.gathering = s.name.replaceFirst('RTCIceGatheringState', '').toLowerCase();
    pc.onIceConnectionState = (s) => _diag.iceState = s.name.replaceFirst('RTCIceConnectionState', '').toLowerCase();
    pc.onTrack = (e) {
      if (e.streams.isEmpty) return;
      _remote.srcObject = e.streams.first;
      if (e.track.kind == 'video') _remoteVideo = true;
      if (mounted) setState(() {});
    };
    pc.onConnectionState = (s) {
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _onConnected();
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          if (_pc != pc) break;
          if (_phase == _Phase.connected) {
            _reconnects.start('ice', DateTime.now(), viaRelay: _diag.selected.contains('relay'));
            _set(_Phase.reconnecting);
          }
          // Still down after 5 s: rebuild instead of waiting for "failed" (which can take half a minute).
          _discTimer?.cancel();
          _discTimer = Timer(const Duration(seconds: 5), () {
            if (_pc == pc && _phase != _Phase.connected) _onFailed();
          });
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          if (_pc == pc) _onFailed();
          break;
        default:
          break;
      }
    };
    _pc = pc;
  }

  void _join() {
    final ch = Backend.I.callChannel(widget.room);
    _ch = ch;
    ch
        .onBroadcast(event: 'hello', callback: (m) {
          _heard++;
          _onHello(_body(m));
        })
        .onBroadcast(event: 'offer', callback: (m) => _onOffer(_body(m)))
        .onBroadcast(event: 'answer', callback: (m) => _onAnswer(_body(m)))
        .onBroadcast(event: 'ice', callback: (m) => _onIce(_body(m)))
        .onBroadcast(event: 'busy', callback: (m) => _onBusy(_body(m)))
        .onBroadcast(event: 'bye', callback: (m) => _onBye(_body(m)))
        .onBroadcast(event: 'draw', callback: (m) => _onDraw(_body(m)))
        .onBroadcast(event: 'board', callback: (m) => _onBoard(_body(m)))
        .onBroadcast(event: 'clear', callback: (m) => _onClear(_body(m)))
        .onBroadcast(event: 'share', callback: (m) => _onShare(_body(m)))
        .onBroadcast(event: 'restart', callback: (m) => _onRestart(_body(m)))
        .onBroadcast(event: 'decline', callback: (m) => _onDecline(_body(m)))
        .onBroadcast(event: 'weak', callback: (m) => _onWeak(_body(m)))
        .subscribe((status, err) {
      _chStatus = '${status.name} ${ch.opened}'; // batch 8: which channels are in (private, public)
      if (err != null) _lastError = '$err';
      if (mounted) setState(() {});
      if (status == RealtimeSubscribeStatus.subscribed) {
        if (_phase == _Phase.starting) _set(_Phase.waiting);
        _sayHello();
        _hello?.cancel();
        _hello = Timer.periodic(const Duration(seconds: 3), (_) {
          if (_phase != _Phase.connected || DateTime.now().second % 12 < 3) _sayHello();
          _checkPeerGone();
        });
      } else if (status == RealtimeSubscribeStatus.channelError || status == RealtimeSubscribeStatus.timedOut) {
        if (_peer == null) _set(_Phase.offline);
        // Build 83: say so when it is this device's internet, and pick up again as soon as it is back.
        unawaited(_online().then((online) {
          if (online != false || !mounted || _closing) return;
          _netOff = true;
          setState(() {});
          _watchNetwork();
        }));
      }
    });
  }

  /// Broadcasts arrive either as the bare payload or wrapped in {type, event, payload}.
  static Map<String, dynamic> _body(Map<String, dynamic> m) {
    final inner = m['payload'];
    return inner is Map ? Map<String, dynamic>.from(inner) : m;
  }

  Future<void> _send(String event, Map<String, dynamic> payload) async {
    final ch = _ch;
    if (ch == null) return;
    try {
      // Same message shape as the web call page: {type, event, payload: {...}}.
      final r = await ch.sendBroadcastMessage(event: event, payload: {
        'payload': {'from': _me, ...payload},
      });
      _sent++;
      if ('$r' != 'ChannelResponse.ok') _lastError = 'send: $r';
    } catch (e) {
      _lastError = 'send: $e';
    }
  }

  void _sayHello() {
    // caps: board over the call's own connection (Stage 3 B1); "restart" with a counter, "decline" and
    // weak-internet mode (Round D). uid lets the other side recognise me if I come back with a new id.
    _send('hello', {
      'name': widget.myName,
      'video': _video,
      'at': _joinedAt,
      'caps': const ['board-dc', 'restart', 'decline', 'weak'],
      'gen': _gen,
      'uid': _myUid,
    });
  }

  // ------------------------------------------------------------------ signaling
  static int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

  Future<void> _onHello(Map<String, dynamic> p) async {
    final from = '${p['from'] ?? ''}';
    if (from.isEmpty || from == _me || _closing) return;
    final uid = '${p['uid'] ?? ''}';
    if (_peer != null && from != _peer) {
      final since = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch - _peerSeen);
      if (!isRejoin(helloUid: uid, partnerUid: _peerUid, sincePartnerSeen: since)) {
        _send('busy', {'to': from}); // two people per call
        return;
      }
      // D4: the same person came back (app restarted, page reloaded): take them instead of "call is full".
      await _peerLeft();
      if (_closing) return;
    }
    _peerSeen = DateTime.now().millisecondsSinceEpoch;
    final n = '${p['name'] ?? ''}'.trim();
    if (n.isNotEmpty && _peerName.isEmpty) _peerName = n;
    final caps = p['caps'];
    final dcCap = caps is List && caps.contains('board-dc');
    _peerRestart = caps is List && caps.contains('restart');
    final g = _int(p['gen']);
    if (g > _peerGen) _peerGen = g;
    if (dcCap != _peerDc) {
      _peerDc = dcCap;
      if (_boardOnDc) _sendBoardHistory();
    }
    if (_peer == from) return;
    _peer = from;
    _peerUid = uid;
    _peerWentAway = false;
    _ring?.cancel();
    _sayHello(); // let them know about me right away
    if (_phase != _Phase.reconnecting) _set(_Phase.connecting);
    _armConnectTimer();
    if (_me.compareTo(from) < 0) {
      // exactly one side starts, with a counter at least as high as either side has used
      if (_peerRestart && _peerGen > _gen) _gen = _peerGen;
      _makeOffer();
    }
  }

  Future<void> _makeOffer({bool restart = false}) async {
    final pc = _pc;
    if (pc == null || _peer == null) return;
    try {
      final offer = await pc.createOffer({if (restart) 'iceRestart': true});
      await pc.setLocalDescription(offer);
      _pcUsed = true;
      _send('offer', {
        'to': _peer,
        'gen': _gen,
        'sdp': {'type': offer.type, 'sdp': offer.sdp},
      });
    } catch (e) {
      _note('offer', e);
    }
  }

  Future<void> _onOffer(Map<String, dynamic> p) async {
    if (p['to'] != _me || _closing) return;
    final from = '${p['from']}';
    if (_peer != null && _peer != from) {
      // The other person rejoined with a new id: start fresh with them.
      await _newPeer();
    }
    final g = _int(p['gen']);
    switch (offerAction(peerHasRestart: _peerRestart, myGen: _gen, offerGen: g, connectionUsed: _pcUsed)) {
      case OfferAction.ignore:
        return; // for a connection both sides already dropped
      case OfferAction.rebuildThenAccept:
        _gen = g;
        await _newPeer();
      case OfferAction.accept:
        if (_peerRestart && g > _gen) _gen = g;
    }
    _takeFutureIce();
    _peer = from;
    _peerSeen = DateTime.now().millisecondsSinceEpoch;
    _ring?.cancel();
    if (_phase != _Phase.connected && _phase != _Phase.reconnecting) _set(_Phase.connecting);
    _armConnectTimer();
    final pc = _pc;
    final sdp = p['sdp'];
    if (pc == null || sdp is! Map) return;
    try {
      await pc.setRemoteDescription(RTCSessionDescription('${sdp['sdp']}', '${sdp['type']}'));
      _remoteSet = true;
      _pcUsed = true;
      await _flushIce();
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      _send('answer', {
        'to': from,
        'gen': _gen,
        'sdp': {'type': answer.type, 'sdp': answer.sdp},
      });
    } catch (e) {
      _note('answer', e);
      _onFailed(); // a connection in a state that can't take this offer: rebuild it
    }
  }

  Future<void> _onAnswer(Map<String, dynamic> p) async {
    if (p['to'] != _me || p['from'] != _peer) return;
    if (_peerRestart && _int(p['gen']) != _gen) return; // an answer for an older connection
    final pc = _pc;
    final sdp = p['sdp'];
    if (pc == null || sdp is! Map) return;
    try {
      await pc.setRemoteDescription(RTCSessionDescription('${sdp['sdp']}', '${sdp['type']}'));
      _remoteSet = true;
      await _flushIce();
    } catch (e) {
      _note('remote answer', e);
    }
  }

  Future<void> _onIce(Map<String, dynamic> p) async {
    if (p['to'] != _me) return;
    final c = p['candidate'];
    if (c is! Map || c['candidate'] == null) return;
    final cand = RTCIceCandidate('${c['candidate']}', c['sdpMid'] as String?, (c['sdpMLineIndex'] as num?)?.toInt());
    if (_peerRestart && p.containsKey('gen')) {
      final g = _int(p['gen']);
      if (g < _gen) return; // for a dropped connection
      if (g > _gen) {
        _futureIce.putIfAbsent(g, () => []).add(cand); // the restart message is still on its way
        return;
      }
    }
    _diag.addRemote(cand.candidate);
    if (!_remoteSet) {
      _pendingIce.add(cand);
      return;
    }
    try {
      await _pc?.addCandidate(cand);
    } catch (e) {
      _note('ice', e);
    }
  }

  /// Routes that arrived early for the connection we just moved to.
  void _takeFutureIce() {
    final early = _futureIce.remove(_gen);
    _futureIce.removeWhere((g, _) => g < _gen);
    if (early == null) return;
    for (final c in early) {
      _diag.addRemote(c.candidate);
    }
    _pendingIce.addAll(early);
  }

  Future<void> _flushIce() async {
    final list = List<RTCIceCandidate>.from(_pendingIce);
    _pendingIce.clear();
    for (final c in list) {
      try {
        await _pc?.addCandidate(c);
      } catch (e) {
        _note('ice', e);
      }
    }
  }

  /// D3: the other side rebuilt its connection: rebuild mine too, and the side that offers sends a new offer.
  Future<void> _onRestart(Map<String, dynamic> p) async {
    if (p['to'] != _me || p['from'] != _peer || _closing) return;
    final g = _int(p['gen']);
    if (g <= _gen) return; // already on this connection (both sides restarted at once)
    _gen = g;
    _peerGen = g;
    if (_sharing) await _stopShare();
    await _newPeer();
    _takeFutureIce();
    _diag.attempts++;
    if (_phase != _Phase.connected) {
      if (_everConnected) _reconnects.start('peer', DateTime.now());
      _set(_Phase.reconnecting);
    }
    _armConnectTimer(seconds: 15);
    if (_me.compareTo(_peer!) < 0) await _makeOffer();
  }

  /// D3: rebuild the connection on both sides (or, with an older app, an ICE restart as before).
  Future<void> _restartCall() async {
    final peer = _peer;
    if (peer == null || _closing || _phase == _Phase.connected) return;
    _diag.attempts++;
    if (!_peerRestart) {
      if (_me.compareTo(peer) < 0) await _makeOffer(restart: true);
      _armConnectTimer(seconds: 15);
      return;
    }
    if (_sharing) await _stopShare();
    _gen = nextGen(_gen, _peerGen);
    await _newPeer();
    if (_peer != peer) return;
    _send('restart', {'to': peer, 'gen': _gen});
    if (_me.compareTo(peer) < 0) await _makeOffer();
    _armConnectTimer(seconds: 15);
  }

  void _onBusy(Map<String, dynamic> p) {
    if (p['to'] == _me && _peer == null) _set(_Phase.full);
  }

  void _onBye(Map<String, dynamic> p) {
    if (p['from'] != _peer) return;
    if (afterBye(direct: widget.direct) == AfterBye.endCall) {
      _otherHungUp();
      return;
    }
    _peerLeft();
  }

  /// One-to-one call: the other person hung up → "Call ended", then the screen closes by itself.
  Future<void> _otherHungUp() async {
    if (_closing) return;
    _closing = true; // nothing more to tell the other side (no "bye", no "missed call")
    _set(_Phase.ended);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (mounted) Navigator.of(context).maybePop();
  }

  void _checkPeerGone() {
    if (_peer == null || _phase == _Phase.connected) return;
    if (_netOff) return; // Build 83: my own internet is off, so I can't hear them: not a reason to drop them
    // While reconnecting (e.g. one phone in airplane mode) give the other person longer to come back.
    final limit = _failStart != null ? 75000 : 20000;
    if (DateTime.now().millisecondsSinceEpoch - _peerSeen > limit) _peerLeft();
  }

  Future<void> _peerLeft() async {
    if (_peer != null) _peerWentAway = true;
    _peer = null;
    _peerUid = '';
    _peerRestart = false;
    _peerSharing = false;
    _remoteVideo = false;
    _connectedAt = null;
    _clock?.cancel();
    _clock = null;
    _connectTimer?.cancel();
    _retryTimer?.cancel();
    _discTimer?.cancel();
    _failStart = null;
    _retryN = 0;
    _relayWarn = false;
    _futureIce.clear();
    if (_peerWeak) {
      _peerWeak = false;
      _applyWeak();
    }
    _remote.srcObject = null;
    await _newPeer();
    _set(_Phase.waiting);
  }

  void _armConnectTimer({int seconds = _connectSeconds}) {
    _connectTimer?.cancel();
    _connectTimer = Timer(Duration(seconds: seconds), () {
      if (_phase == _Phase.connecting || _phase == _Phase.reconnecting) _onFailed();
    });
  }

  bool _failing = false;

  /// The connection failed (or did not come up in time): retry by itself for a minute (D3), fetching fresh
  /// relay passwords once if the relay never answered (D0), then show the reason and "Try again".
  Future<void> _onFailed() async {
    if (_closing || _failing || _phase == _Phase.ended || _phase == _Phase.failed) return;
    _failing = true;
    try {
      _connectTimer?.cancel();
      _discTimer?.cancel();
      await _collectStats();
      if (_peer == null) return; // the other person left; "waiting" again
      // Build 83: this device's own internet is off: say so (not "the relay is not answering") and retry the
      // moment it is back, instead of using up the minute of retries while offline.
      final online = await _online();
      if (_closing || _peer == null) return;
      if (reconnectReason(deviceOnline: online, relayWarn: false) == ReconnectReason.internetOff) {
        if (_everConnected) _reconnects.start('offline', DateTime.now());
        _netOff = true;
        _relayWarn = false;
        _failStart = null;
        _retryTimer?.cancel();
        _set(_Phase.reconnecting);
        _watchNetwork();
        return;
      }
      _netOff = false;
      final now = DateTime.now();
      _failStart ??= now;
      if (keepRetrying(_failStart!, now)) {
        if (_hasRelay && !_diag.relayGathered && !_iceRefreshed) {
          _iceRefreshed = true;
          _relayWarn = true; // "the call relay is not answering — trying again"
          if (_everConnected) _reconnects.start('relay', DateTime.now()); // T.5: the relay (TURN) did not answer
          try {
            final fresh = await Backend.I.iceServers();
            if (fresh.isNotEmpty) {
              _ice = fresh;
              _hasRelay = _ice.any((s) => '${s['urls']}'.contains('turn'));
              _diag.relayHost = relayHostOf(_ice);
            }
          } catch (e) {
            _note('relay', e);
          }
        }
        _set(_Phase.reconnecting);
        _retryTimer?.cancel();
        _retryTimer = Timer(quickRetryDelay(_retryN++), _restartCall); // Build 83: at most 8 s apart
      } else {
        _set(_Phase.failed);
        _saveFailure();
      }
    } finally {
      _failing = false;
    }
  }

  /// "Try again" on the failed screen.
  void _tryAgain() {
    _failStart = DateTime.now();
    _retryN = 0;
    _iceRefreshed = false;
    _relayWarn = false;
    if (_peer == null) {
      _set(_Phase.waiting);
      _sayHello();
      return;
    }
    _set(_Phase.reconnecting);
    _restartCall();
  }

  /// Which routes the connection used (the details line), read from the connection's statistics.
  Future<void> _collectStats() async {
    final pc = _pc;
    if (pc == null) return;
    try {
      final stats = await pc.getStats();
      final kinds = <String, String>{};
      for (final r in stats) {
        if (r.type == 'local-candidate' || r.type == 'remote-candidate') kinds[r.id] = '${r.values['candidateType'] ?? ''}';
        if (r.type == 'local-candidate' && r.values['candidateType'] == 'relay' && !_diag.relayGathered) _diag.local['relay'] = 1;
      }
      for (final r in stats) {
        if (r.type != 'candidate-pair') continue;
        final v = r.values;
        if (v['selected'] == true || v['nominated'] == true || '${v['nominated']}' == 'true' || v['state'] == 'succeeded') {
          _diag.selected = '${kinds[v['localCandidateId']] ?? '?'} → ${kinds[v['remoteCandidateId']] ?? '?'}';
        }
      }
    } catch (e) {
      _note('stats', e);
    }
  }

  /// Keeps the last failure on the phone (for a later look / the error reporter in Round H).
  Future<void> _saveFailure() async {
    try {
      final kind = failureKind(relayConfigured: _hasRelay, relayGathered: _diag.relayGathered);
      // 20 Dec (4): counted in Admin → Today as a failed call (no names or numbers, only the routes found).
      CrashReport.reportCall('call failed (${kind.name}, ${_video ? 'video' : 'voice'}): ${_diag.summary()}');
      final p = await SharedPreferences.getInstance();
      await p.setString('dars.last_call_failure', jsonEncode({
        'at': DateTime.now().toUtc().toIso8601String(),
        'kind': kind.name,
        'video': _video,
        ..._diag.toJson(),
      }));
    } catch (_) {}
  }

  void _onConnected() {
    _connectTimer?.cancel();
    _retryTimer?.cancel();
    _discTimer?.cancel();
    _failStart = null;
    _retryN = 0;
    _relayWarn = false;
    _everConnected = true;
    _connectedAt ??= DateTime.now();
    if (_reconnects.open) {
      // T.5: the route it came back on, once the statistics have it
      Future<void>.delayed(const Duration(seconds: 3), () => _reconnects.end(DateTime.now(), route: _diag.selected));
    }
    _usageStart ??= _connectedAt;
    Future<void>.delayed(const Duration(seconds: 2), _collectStats);
    if (_weak || _peerWeak) _applyWeak();
    if (_weak) _send('weak', {'on': true}); // 20 Dec (9): data saver "voice + board only" from the start
    _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _set(_Phase.connected);
    if (_video) _startCameraCap();
  }

  void _set(_Phase p) {
    if (!mounted || _phase == _Phase.ended) return;
    setState(() => _phase = p);
  }

  // ------------------------------------------------------------------ controls
  void _toggleMic() {
    final a = _stream?.getAudioTracks() ?? const <MediaStreamTrack>[];
    if (a.isEmpty) return;
    _micOn = !_micOn;
    for (final t in a) {
      t.enabled = _micOn;
    }
    setState(() {});
  }

  void _toggleCam() {
    final v = _stream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (v.isEmpty) return;
    _camOn = !_camOn;
    for (final t in v) {
      t.enabled = _camOn && !_weak && !_peerWeak;
    }
    setState(() {});
  }

  // ---- D4: weak-internet mode — one tap for voice + board only ----
  // My camera stops sending, and the other side is asked to stop sending theirs (both ways save data).
  void _toggleWeak() {
    _weak = !_weak;
    _applyWeak();
    _send('weak', {'on': _weak});
    toast(
        context,
        _weak
            ? (context.isAr ? 'وضع الإنترنت الضعيف: صوت ولوح فقط' : 'Weak internet: voice and board only')
            : (context.isAr ? 'عاد الفيديو' : 'Video is back'),
        icon: Icons.network_check_rounded);
  }

  void _onWeak(Map<String, dynamic> p) {
    if (p['from'] != _peer || !mounted) return;
    _peerWeak = p['on'] == true;
    _applyWeak();
  }

  void _applyWeak() {
    final off = _weak || _peerWeak;
    for (final t in _stream?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = _camOn && !off;
    }
    if (mounted) setState(() {});
  }

  // ---- D4: "declined" reaches the caller at once ----
  void _onDecline(Map<String, dynamic> p) {
    if (!widget.outgoing || _everConnected || _peer != null || _closing) return;
    _declined = true;
    _ring?.cancel();
    _startWatch?.cancel();
    _set(_Phase.declined);
  }

  /// The call ends before the other person ever joined: stop their ringing now ("cancel" for an open app,
  /// "missed call" through the server for a closed one). Only for a call I started, once.
  void _endedUnanswered() {
    if (!sendMissedCall(outgoing: widget.outgoing, everConnected: _everConnected, declined: _declined) || _missedSent) return;
    _missedSent = true;
    _send('cancel', {});
    Backend.I.callNotAnswered(widget.room).catchError((_) => false);
  }

  /// Voice call on the earpiece: the screen turns off at the ear (D2).
  void _applyProximity() => CallNative.proximity(!_video && !_speaker && !_sharing && !_board);

  /// Session 1 (8): the back camera is on. My own picture is shown mirrored only for the front camera.
  bool _backCam = false;

  Future<void> _flip() async {
    final v = _stream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    if (v.isEmpty) return;
    try {
      await Helper.switchCamera(v.first);
      if (mounted) setState(() => _backCam = !_backCam);
    } catch (_) {}
  }

  /// Session 2 (J.8): stops my camera for a while (see [LiveCallScreen.lendCamera]).
  Future<Future<void> Function()?> _lendCamera() async {
    final cams = List<MediaStreamTrack>.of(_stream?.getVideoTracks() ?? const <MediaStreamTrack>[]);
    if (cams.isEmpty) return null;
    final ids = cams.map((t) => t.id).toSet();
    final lent = <RTCRtpSender>[];
    try {
      for (final x in await _pc?.getSenders() ?? const <RTCRtpSender>[]) {
        if (ids.contains(x.track?.id)) {
          await x.replaceTrack(null);
          lent.add(x);
        }
      }
    } catch (e) {
      _note('lend-camera', e);
    }
    for (final t in cams) {
      try {
        await _stream?.removeTrack(t);
        await t.stop();
      } catch (_) {}
    }
    _backCam = false;
    if (mounted) setState(() {});
    return () async {
      if (_closing || !mounted) return;
      try {
        final got = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {
            'facingMode': 'user',
            'width': {'ideal': (_capHeight * 4 / 3).round()},
            'height': {'ideal': _capHeight},
            'frameRate': {'ideal': 24, 'max': 24},
          },
        }).timeout(cameraWait);
        final cam = got.getVideoTracks().firstOrNull;
        if (cam == null || _stream == null) return;
        cam.enabled = _camOn && !_weak && !_peerWeak;
        await _stream!.addTrack(cam);
        for (final x in lent) {
          await x.replaceTrack(cam);
        }
        _local.srcObject = _stream;
      } catch (e) {
        _note('lend-camera', e);
      }
      if (mounted) setState(() {});
    };
  }

  Future<void> _toggleSpeaker() async {
    _speaker = !_speaker;
    try {
      await Helper.setSpeakerphoneOn(_speaker);
    } catch (_) {}
    _applyProximity();
    setState(() {});
  }

  Future<void> _hangUp() async {
    if (_closing) return;
    _endedUnanswered();
    _closing = true;
    _send('bye', {});
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted) Navigator.of(context).maybePop();
  }

  // ------------------------------------------------------------------ screen sharing
  Future<void> _toggleShare() async {
    if (_sharing) return _stopShare();
    final pc = _pc;
    if (pc == null) return;
    try {
      if (Caps.android) {
        final allowed = await Helper.requestCapturePermission();
        if (!allowed) return;
        // D2: the call service adds "screen capture"; wait until Android confirms (slow phones need longer
        // than the fixed half second used before).
        if (!await CallNative.share(true)) throw Exception('screen capture service not ready');
      }
      // Launch fixes (test 1c, 7.5): the Windows app needs a chosen screen or window (it refused at once).
      Map<String, dynamic> constraints = {'video': true, 'audio': false};
      if (Caps.desktop) {
        final id = await pickScreenSource(context, _screenChoices, preview: _screenPreview);
        if (id == null) return; // cancelled: nothing shared, nothing said
        constraints = desktopShareConstraints(id);
      }
      final screen = await navigator.mediaDevices.getDisplayMedia(constraints);
      final tracks = screen.getVideoTracks();
      if (tracks.isEmpty) throw Exception('no screen');
      final track = tracks.first;
      final senders = await pc.getSenders();
      final video = senders.where((x) => x.track?.kind == 'video').toList();
      if (video.isNotEmpty) {
        await video.first.replaceTrack(track);
      } else {
        // D4: a voice call has no video yet — add the screen and offer it to the other side.
        _shareSender = await pc.addTrack(track, screen);
        await _makeOffer();
      }
      track.onEnded = () => _stopShare();
      _screen = screen;
      _sharing = true;
      _send('share', {'on': true});
      _startShareQuality();
      _applyProximity();
      if (mounted) setState(() {});
    } catch (e) {
      await CallNative.share(false);
      _note('share', e);
      if (mounted) {
        setState(() {});
        toast(context, context.isAr ? 'تعذّرت مشاركة الشاشة' : 'Could not share the screen', icon: Icons.error_outline);
      }
    }
  }

  /// Launch fixes: the screens and windows of this computer, with small pictures, for the picker.
  Future<List<ScreenChoice>> _screenChoices() async {
    final sources = await desktopCapturer.getSources(types: [SourceType.Screen, SourceType.Window], thumbnailSize: ThumbnailSize(320, 180));
    return [
      for (final s in sources)
        if (s.name.trim().isNotEmpty || s.type == SourceType.Screen)
          ScreenChoice(id: s.id, name: s.name.trim().isEmpty ? 'Screen' : s.name, window: s.type == SourceType.Window, thumbnail: s.thumbnail),
    ];
  }

  /// Test 1d (T2): a fresh small picture of one screen or window. The Windows engine lists sources with no
  /// picture at all (tiles stayed grey), so the picker asks for each one by itself. Null if none was taken.
  Future<Uint8List?> _screenPreview(String id) async {
    final r = await WebRTC.invokeMethod<Object?, Map<String, dynamic>>('getDesktopSourceThumbnail', {
      'sourceId': id,
      'thumbnailSize': {'width': 320, 'height': 180},
    });
    return screenPreviewBytes(r);
  }

  Future<void> _stopShare() async {
    if (!_sharing) return;
    _sharing = false;
    _qualityTimer?.cancel();
    _qualityTimer = null;
    await _applyQuality(null); // back to the camera limit
    final screen = _screen;
    _screen = null;
    try {
      final added = _shareSender;
      _shareSender = null;
      if (added != null) {
        // voice call: take the screen track out again
        await _pc?.removeTrack(added);
        await _makeOffer();
      } else {
        final cam = _stream?.getVideoTracks() ?? const <MediaStreamTrack>[];
        final senders = await _pc?.getSenders() ?? const <RTCRtpSender>[];
        for (final x in senders) {
          if (x.track?.kind == 'video' && cam.isNotEmpty) await x.replaceTrack(cam.first);
        }
      }
    } catch (e) {
      _note('share', e);
    }
    for (final t in screen?.getTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await screen?.dispose();
    } catch (_) {}
    await CallNative.share(false);
    _send('share', {'on': false});
    _applyProximity();
    if (mounted) setState(() {});
  }

  // ---- screen-share quality that follows the connection speed ----
  // Every few seconds we read how fast the connection can send and how many packets get lost,
  // then pick a level: slow internet → smaller picture, fewer frames, lower bitrate (text stays readable).
  static const _levels = [
    (bitrate: 250000, scale: 3.0, fps: 4, ar: 'منخفضة', en: 'Low'),
    (bitrate: 600000, scale: 2.0, fps: 8, ar: 'متوسطة', en: 'Medium'),
    (bitrate: 1200000, scale: 1.5, fps: 12, ar: 'جيدة', en: 'Good'),
    (bitrate: 2500000, scale: 1.0, fps: 15, ar: 'عالية', en: 'High'),
  ];
  int _level = 2;
  int _upVotes = 0;
  Timer? _qualityTimer;
  num? _lastBytes;
  DateTime? _lastBytesAt;

  void _startShareQuality() {
    _level = 2;
    _upVotes = 0;
    _lastBytes = null;
    _applyQuality(_level);
    _qualityTimer?.cancel();
    _qualityTimer = Timer.periodic(const Duration(seconds: 4), (_) => _checkQuality());
  }

  static num? _num(dynamic v) => v is num ? v : (v is String ? num.tryParse(v) : null);

  Future<void> _checkQuality() async {
    final pc = _pc;
    if (pc == null || !_sharing) return;
    try {
      final stats = await pc.getStats();
      num? avail;
      num? loss;
      num? rtt;
      String limit = '';
      num? sentBytes;
      for (final r in stats) {
        final v = r.values;
        switch (r.type) {
          case 'candidate-pair':
            final ok = v['nominated'] == true || '${v['nominated']}' == 'true' || v['state'] == 'succeeded';
            final a = _num(v['availableOutgoingBitrate']);
            if (ok && a != null && a > 0) avail = a;
            final t = _num(v['currentRoundTripTime']);
            if (ok && t != null) rtt = t;
            break;
          case 'remote-inbound-rtp':
            if ('${v['kind'] ?? v['mediaType']}' == 'video') {
              loss = _num(v['fractionLost']) ?? loss;
              rtt = _num(v['roundTripTime']) ?? rtt;
            }
            break;
          case 'outbound-rtp':
            if ('${v['kind'] ?? v['mediaType']}' == 'video') {
              limit = '${v['qualityLimitationReason'] ?? ''}';
              sentBytes = _num(v['bytesSent']) ?? sentBytes;
            }
            break;
        }
      }
      // What we actually manage to send, for phones that don't report the available bitrate.
      num? sendRate;
      final now = DateTime.now();
      if (sentBytes != null && _lastBytes != null && _lastBytesAt != null) {
        final secs = now.difference(_lastBytesAt!).inMilliseconds / 1000;
        if (secs > 0) sendRate = (sentBytes - _lastBytes!) * 8 / secs;
      }
      _lastBytes = sentBytes;
      _lastBytesAt = now;

      var next = _level;
      final bad = (loss != null && loss > 0.08) || (rtt != null && rtt > 0.7) || limit == 'bandwidth';
      if (avail != null) {
        // Highest level that fits comfortably in the bandwidth the connection reports.
        var fit = 0;
        for (var i = 0; i < _levels.length; i++) {
          if (_levels[i].bitrate <= avail * 0.85) fit = i;
        }
        if (fit < next) next = fit;
        if (bad && next == _level && next > 0) next--;
        if (!bad && fit > _level) {
          _upVotes++;
          if (_upVotes >= 2) next = _level + 1;
        } else {
          _upVotes = 0;
        }
      } else if (bad) {
        next = _level > 0 ? _level - 1 : 0;
        _upVotes = 0;
      } else if ((loss ?? 0) < 0.02 && (sendRate == null || sendRate > _levels[_level].bitrate * 0.6)) {
        _upVotes++;
        if (_upVotes >= 3 && _level < _levels.length - 1) {
          next = _level + 1;
        }
      } else {
        _upVotes = 0;
      }
      if (next != _level) {
        _upVotes = 0;
        _level = next;
        await _applyQuality(next);
        if (mounted) setState(() {});
      }
    } catch (e) {
      _lastError = 'quality: $e';
    }
  }

  /// Sets bitrate / picture size / frame rate on the video we send ([level] null = camera defaults).
  Future<void> _applyQuality(int? level) async {
    try {
      final senders = await _pc?.getSenders() ?? const <RTCRtpSender>[];
      for (final x in senders) {
        if (x.track?.kind != 'video') continue;
        final p = x.parameters;
        final encs = p.encodings;
        if (encs == null || encs.isEmpty) continue;
        for (final e in encs) {
          if (level == null) {
            // Camera: capped at call_video_kbps (600 kbit/s), stepped down on a bad link.
            e.maxBitrate = _camSteps[_camStep] * 1000;
            e.maxFramerate = 24;
            // X.16: a camera that ignored the asked size is shrunk here (1.0 when it already fits the limit)
            e.scaleResolutionDownBy = _camScale();
          } else {
            final l = _levels[level];
            e.maxBitrate = l.bitrate;
            e.maxFramerate = l.fps;
            e.scaleResolutionDownBy = l.scale;
          }
        }
        await x.setParameters(p);
      }
    } catch (e) {
      _lastError = 'quality: $e';
    }
  }

  // ---- camera video limit (Stage 3 A3) ----
  // Default 640×480, 24 fps, 600 kbit/s (settings call_video_height / call_video_kbps, no new build needed).
  // On a bad link (loss > 8 % or round trip > 0.7 s) it steps down to half, then a quarter (300 → 150 kbit/s),
  // and back up after three good checks in a row.
  static int? _cachedKbps;
  static int? _cachedHeight;
  int _capHeight = 480;
  List<int> _camSteps = const [600, 300, 150];
  int _camStep = 0;
  int _camGood = 0;
  Timer? _camTimer;
  num? _camBytes;
  DateTime? _camBytesAt;
  int _sendKbps = 0; // measured, shown in the debug line
  double _sentScale = 1.0; // the camera shrink last set on the sender (X.16)

  /// Test round 1 (X.16): the shrink that keeps the sent camera picture within [_capHeight] lines, from the size
  /// the camera really gives (the local preview's frame size; 0 until the first frame).
  double _camScale() {
    _sentScale = DataSaver.downScale(_local.videoWidth, _local.videoHeight, _capHeight);
    return _sentScale;
  }

  Future<void> _loadVideoCap() async {
    if (_cachedKbps == null || _cachedHeight == null) {
      try {
        final v = await Future.wait([Backend.I.setting('call_video_kbps'), Backend.I.setting('call_video_height')])
            .timeout(const Duration(seconds: 3));
        final k = _num(v[0]);
        final h = _num(v[1]);
        _cachedKbps = k != null && k >= 100 && k <= 4000 ? k.toInt() : 600;
        _cachedHeight = h != null && h >= 144 && h <= 1080 ? h.toInt() : 480;
      } catch (_) {/* defaults below */}
    }
    final k = _cachedKbps ?? 600;
    // 20 Dec (9): this device's data saver: lower video (smaller picture, lower limits) or voice + board only.
    final m = await DataSaver.load();
    _capHeight = DataSaver.capHeight(m, _cachedHeight ?? 480);
    _camSteps = DataSaver.cameraSteps(m, k);
    if (m == DataSaverMode.voice) _weak = true;
  }

  void _setDataSaver(DataSaverMode m) {
    final k = _cachedKbps ?? 600;
    _camSteps = DataSaver.cameraSteps(m, k);
    _capHeight = DataSaver.capHeight(m, _cachedHeight ?? 480); // X.16: a change during the call shrinks the picture too
    _camStep = 0;
    final weak = m == DataSaverMode.voice;
    if (weak != _weak) {
      _weak = weak;
      _applyWeak();
      _send('weak', {'on': _weak});
    }
    if (!_sharing) _applyQuality(null);
    if (mounted) setState(() {});
  }

  // ---- 20 Dec (9): the data this lesson used (sent + received), kept on the phone for Account ----
  num _usedBytes = 0;
  DateTime? _usageStart; // first time connected (kept when the other side leaves and comes back)

  Future<num> _bytesOf(RTCPeerConnection? pc) async {
    if (pc == null) return 0;
    try {
      num transport = 0;
      num pair = 0;
      for (final r in await pc.getStats().timeout(const Duration(seconds: 2))) {
        final v = r.values;
        if (r.type == 'transport') {
          transport += (_num(v['bytesSent']) ?? 0) + (_num(v['bytesReceived']) ?? 0);
        } else if (r.type == 'candidate-pair' && (v['nominated'] == true || '${v['nominated']}' == 'true' || v['selected'] == true)) {
          pair += (_num(v['bytesSent']) ?? 0) + (_num(v['bytesReceived']) ?? 0);
        }
      }
      return transport > 0 ? transport : pair;
    } catch (_) {
      return 0;
    }
  }

  /// T.5: once per call that had any «Reconnecting», one line (causes, seconds, routes; no names or numbers).
  void _reportReconnects() {
    _reconnects.close(DateTime.now());
    final line = _reconnects.summary();
    if (line.isEmpty) return;
    // Build 100 (24 Dec): the line said "0 min" when the other side left first ([_peerLeft] clears _connectedAt);
    // the call's first connection time ([_usageStart]) is kept for the whole call.
    final from = _usageStart ?? _connectedAt;
    final mins = from == null ? 0 : DateTime.now().difference(from).inMinutes;
    CrashReport.reportCallReconnects('call reconnects (${_video ? 'video' : 'voice'}, $mins min): $line · relay ${_diag.relayHost.isEmpty ? 'none' : _diag.relayHost}');
  }

  Future<void> _saveLessonData() async {
    final start = _usageStart;
    if (!widget.room.startsWith('lesson-') || start == null) return;
    await DataSaver.saveLastLesson(bytes: _usedBytes.round(), length: DateTime.now().difference(start));
  }

  /// Called every time the call becomes connected — also after a reconnect with a rebuilt connection,
  /// whose new camera sender starts without a limit. One watcher timer for the whole call.
  void _startCameraCap() {
    if (!_sharing) _applyQuality(null);
    // X.16: the shrink follows the camera's real size as soon as it is known (and after a camera switch)
    _local.onResize = () {
      if (!_sharing && _phase == _Phase.connected && (DataSaver.downScale(_local.videoWidth, _local.videoHeight, _capHeight) - _sentScale).abs() > 0.01) {
        unawaited(_applyQuality(null));
      }
    };
    _camTimer ??= Timer.periodic(const Duration(seconds: 4), (_) => _checkCamera());
  }

  Future<void> _checkCamera() async {
    final pc = _pc;
    if (pc == null) return;
    try {
      num? loss;
      num? rtt;
      num? sentBytes;
      for (final r in await pc.getStats()) {
        final v = r.values;
        if (r.type == 'candidate-pair') {
          final ok = v['nominated'] == true || '${v['nominated']}' == 'true' || v['state'] == 'succeeded';
          final t = _num(v['currentRoundTripTime']);
          if (ok && t != null) rtt = t;
        } else if (r.type == 'remote-inbound-rtp' && '${v['kind'] ?? v['mediaType']}' == 'video') {
          loss = _num(v['fractionLost']) ?? loss;
          rtt = _num(v['roundTripTime']) ?? rtt;
        } else if (r.type == 'outbound-rtp' && '${v['kind'] ?? v['mediaType']}' == 'video') {
          sentBytes = (sentBytes ?? 0) + (_num(v['bytesSent']) ?? 0);
        }
      }
      final now = DateTime.now();
      if (sentBytes != null && _camBytes != null && _camBytesAt != null) {
        final secs = now.difference(_camBytesAt!).inMilliseconds / 1000;
        if (secs > 0) _sendKbps = ((sentBytes - _camBytes!) * 8 / secs / 1000).round();
      }
      _camBytes = sentBytes;
      _camBytesAt = now;
      if (_sharing) return; // screen share has its own levels
      // X.16: the camera's real size is known once frames arrive (or changes after a camera switch)
      final wantScale = DataSaver.downScale(_local.videoWidth, _local.videoHeight, _capHeight);
      if ((wantScale - _sentScale).abs() > 0.01) await _applyQuality(null);
      final bad = (loss != null && loss > 0.08) || (rtt != null && rtt > 0.7);
      var next = _camStep;
      if (bad) {
        _camGood = 0;
        if (next < _camSteps.length - 1) next++;
      } else if ((loss ?? 0) < 0.02 && (rtt ?? 0) < 0.4) {
        _camGood++;
        if (_camGood >= 3 && next > 0) {
          next--;
          _camGood = 0;
        }
      } else {
        _camGood = 0;
      }
      if (next != _camStep) {
        _camStep = next;
        await _applyQuality(null);
      }
      if (mounted && (kDebugMode || widget.testMode)) setState(() {});
    } catch (e) {
      _lastError = 'camera: $e';
    }
  }

  void _onShare(Map<String, dynamic> p) {
    if (p['from'] == _me) return;
    _peerSharing = p['on'] == true;
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ shared notes board
  void _toggleBoard() {
    setState(() {
      _board = !_board;
      _boardUnseen = false;
    });
    _applyProximity();
    _sendBoard('board', {'open': _board});
  }

  void _onBoard(Map<String, dynamic> p) {
    if (p['from'] == _me || !mounted) return;
    if (p['open'] == true && !_board) setState(() => _board = true);
  }

  void _penDown(Offset o) {
    final st = _Stroke('$_me-${_strokeNo++}', true)..pts.add(o);
    _drawing = st;
    _sentPoints = 0;
    setState(() => _strokes.add(st));
    // Points are sent in batches: every 60 ms over the call's own connection, every 250 ms through
    // Supabase (fewer messages; same message shape as before).
    _flush ??= Timer.periodic(Duration(milliseconds: _boardOnDc ? 60 : 250), (_) => _sendPoints());
  }

  void _penMove(Offset o) {
    final st = _drawing;
    if (st == null) return;
    setState(() => st.pts.add(o));
  }

  void _penUp() {
    _sendPoints();
    _drawing = null;
    _flush?.cancel();
    _flush = null;
  }

  void _sendPoints() {
    final st = _drawing;
    if (st == null || st.pts.length <= _sentPoints) return;
    final from = _sentPoints == 0 ? 0 : _sentPoints - 1; // overlap one point so the line stays joined
    final pts = [
      for (final o in st.pts.sublist(from)) [double.parse(o.dx.toStringAsFixed(4)), double.parse(o.dy.toStringAsFixed(4))]
    ];
    _sentPoints = st.pts.length;
    _sendBoard('draw', {'id': st.id, 'pts': pts});
  }

  void _onDraw(Map<String, dynamic> p) {
    if (p['from'] == _me || !mounted) return;
    final id = '${p['id']}';
    final raw = p['pts'];
    if (raw is! List) return;
    var st = _strokes.where((x) => x.id == id).firstOrNull;
    if (st == null) {
      st = _Stroke(id, false);
      _strokes.add(st);
    }
    // A batch holds up to 250 ms of drawing: play it out over ~200 ms so the line grows smoothly.
    final queue = _incoming.putIfAbsent(st, () => []);
    for (final q in raw) {
      if (q is List && q.length == 2) queue.add(Offset((q[0] as num).toDouble(), (q[1] as num).toDouble()));
    }
    _drip ??= Timer.periodic(const Duration(milliseconds: 33), (_) => _dripPoints());
    setState(() {
      if (!_board) {
        _board = true;
        _boardUnseen = true;
      }
    });
  }

  final Map<_Stroke, List<Offset>> _incoming = {};
  Timer? _drip;

  void _dripPoints() {
    if (!mounted) return;
    if (_incoming.isEmpty) {
      _drip?.cancel();
      _drip = null;
      return;
    }
    setState(() {
      for (final e in _incoming.entries) {
        final n = max(1, (e.value.length / 6).ceil());
        e.key.pts.addAll(e.value.take(n));
        e.value.removeRange(0, min(n, e.value.length));
      }
      _incoming.removeWhere((_, q) => q.isEmpty);
    });
  }

  void _clearBoard() {
    _incoming.clear();
    _boardEpoch = nextClearCount(_boardEpoch);
    setState(_strokes.clear);
    _sendBoard('clear', {'n': _boardEpoch});
  }

  void _onClear(Map<String, dynamic> p) {
    if (p['from'] == _me || !mounted) return;
    _boardEpoch = clearCountAfter(_boardEpoch, (p['n'] as num?)?.toInt());
    _incoming.clear();
    setState(_strokes.clear);
  }

  // ---- drawing board over the call's own connection (Stage 3 B1) ----
  // A negotiated data channel (id 1, "board") needs no extra offer/answer. It is used only when the other
  // side said caps: ['board-dc'] in its hello AND the channel is open; otherwise (older app, browser call
  // page) strokes go through Supabase as before. Both ways are always listened to.
  RTCDataChannel? _dc;
  bool _dcOpen = false;
  bool _peerDc = false;
  int _dcDraws = 0; // debug counters: strokes sent over the data channel / through Supabase
  int _supaDraws = 0;
  int _boardEpoch = 0; // how many "clears" this board has seen (a counter, not a clock — phones' clocks differ)
  int _syncEpoch = 0;
  Map<String, List<Offset>>? _syncIn;

  bool get _boardOnDc => _dcOpen && _peerDc && _dc != null;

  Future<void> _openBoardChannel(RTCPeerConnection pc) async {
    _dc = null;
    _dcOpen = false;
    try {
      final dc = await pc.createDataChannel(
          'board',
          RTCDataChannelInit()
            ..negotiated = true
            ..id = 1
            ..ordered = true);
      dc.onDataChannelState = (state) {
        if (_dc != dc) return;
        _dcOpen = state == RTCDataChannelState.RTCDataChannelOpen;
        if (_boardOnDc) _sendBoardHistory(); // also brings a late joiner's board up to date
        if (mounted) setState(() {});
      };
      dc.onMessage = (m) {
        if (_dc == dc && !m.isBinary) _onBoardMessage(m.text);
      };
      _dc = dc;
    } catch (e) {
      _lastError = 'board channel: $e'; // the board keeps working through Supabase
    }
  }

  void _sendBoard(String event, Map<String, dynamic> payload) {
    final dc = _dc;
    if (_boardOnDc && dc != null) {
      try {
        dc.send(RTCDataChannelMessage(jsonEncode({'event': event, 'payload': {'from': _me, ...payload}})));
        if (event == 'draw') _dcDraws++;
        return;
      } catch (_) {/* channel just closed: use Supabase */}
    }
    if (event == 'draw') _supaDraws++;
    _send(event, payload);
  }

  void _onBoardMessage(String text) {
    try {
      final m = jsonDecode(text);
      if (m is! Map || m['payload'] is! Map) return;
      final p = Map<String, dynamic>.from(m['payload'] as Map);
      switch (m['event']) {
        case 'draw':
          _onDraw(p);
        case 'clear':
          _onClear(p);
        case 'board':
          _onBoard(p);
        case 'sync-begin':
          _onSyncBegin(p);
        case 'sync':
          _onSyncChunk(p);
        case 'sync-end':
          _onSyncEnd();
      }
    } catch (_) {}
  }

  /// Sends the whole board in chunks under 16 KB, so someone who (re)joined sees what was drawn.
  void _sendBoardHistory() {
    final dc = _dc;
    if (dc == null || !_dcOpen) return;
    final chunks = boardChunks([
      for (final st in _strokes)
        (id: st.id, pts: [for (final o in st.pts) [double.parse(o.dx.toStringAsFixed(4)), double.parse(o.dy.toStringAsFixed(4))]]),
    ]);
    try {
      void send(String event, Map<String, dynamic> payload) =>
          dc.send(RTCDataChannelMessage(jsonEncode({'event': event, 'payload': {'from': _me, ...payload}})));
      send('sync-begin', {'epoch': _boardEpoch, 'chunks': chunks.length});
      for (final c in chunks) {
        send('sync', {'strokes': c});
      }
      send('sync-end', {});
    } catch (_) {}
  }

  void _onSyncBegin(Map<String, dynamic> p) {
    _syncEpoch = (p['epoch'] as num?)?.toInt() ?? 0;
    _syncIn = {};
  }

  void _onSyncChunk(Map<String, dynamic> p) {
    final into = _syncIn;
    final list = p['strokes'];
    if (into == null || list is! List) return;
    joinBoardChunks([list]).forEach((id, pts) {
      into.putIfAbsent(id, () => []).addAll(pts.map((x) => Offset(x[0], x[1])));
    });
  }

  void _onSyncEnd() {
    final got = _syncIn;
    _syncIn = null;
    if (got == null || !mounted) return;
    if (!syncWins(_syncEpoch, _boardEpoch)) return; // drawn before a "clear" that this side already saw
    var added = false;
    setState(() {
      if (_syncEpoch > _boardEpoch) {
        // The other side cleared the board after this side last did: start from their board.
        _boardEpoch = _syncEpoch;
        _incoming.clear();
        _strokes.clear();
      }
      got.forEach((id, pts) {
        final have = _strokes.where((x) => x.id == id).firstOrNull;
        if (have == null) {
          _strokes.add(_Stroke(id, id.startsWith('$_me-'))..pts.addAll(pts));
          added = true;
        } else if (pts.length > have.pts.length) {
          have.pts
            ..clear()
            ..addAll(pts);
        }
      });
      if (added && !_board) {
        _board = true;
        _boardUnseen = true;
      }
    });
  }

  // Round G2: the board as a picture, sent to the chat with the other person.
  bool _savingBoard = false;
  Future<void> _saveBoard() async {
    final ar = context.isAr;
    if (_strokes.isEmpty) {
      toast(context, ar ? 'اللوح فارغ' : 'The board is empty', icon: Icons.info_outline);
      return;
    }
    final app = context.read<AppState>();
    setState(() => _savingBoard = true);
    var ok = false;
    try {
      const side = 1080.0;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec)..scale(side / 360); // lines as thick as on the phone's board
      _BoardPainter(List.of(_strokes), AppColors.primary, _peerInk).paint(canvas, const Size(360, 360));
      final img = await rec.endRecording().toImage(side.toInt(), side.toInt());
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (data != null) ok = await app.sendBoardImage(widget.room, data.buffer.asUint8List());
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _savingBoard = false);
    toast(
      context,
      ok
          ? (ar ? 'حُفظ اللوح كصورة في المحادثة' : 'The board was saved to the chat as a picture')
          : (ar ? 'تعذّر حفظ اللوح في المحادثة' : 'Could not save the board to the chat'),
      icon: ok ? Icons.check_circle_outline : Icons.error_outline,
    );
  }

  Widget _boardView(BuildContext context) {
    final peer = _peerName.isEmpty ? (context.isAr ? 'الطرف الآخر' : 'Other person') : _peerName;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(children: [
          _legend(AppColors.primary, context.isAr ? 'أنت' : 'You'),
          const SizedBox(width: 14),
          _legend(_peerInk, peer),
          const Spacer(),
          IconButton(
            tooltip: context.isAr ? 'حفظ اللوح في المحادثة' : 'Save the board to the chat',
            onPressed: _savingBoard ? null : _saveBoard,
            icon: _savingBoard
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white70))
                : const Icon(Icons.save_alt_rounded, color: Colors.white70),
          ),
          TextButton.icon(
            onPressed: _clearBoard,
            icon: const Icon(Icons.delete_sweep_outlined, color: Colors.white70),
            label: Text(context.isAr ? 'مسح' : 'Clear', style: const TextStyle(color: Colors.white70)),
          ),
          IconButton(onPressed: _toggleBoard, icon: const Icon(Icons.close_rounded, color: Colors.white70)),
        ]),
      ),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: LayoutBuilder(builder: (_, box) {
              final size = box.biggest;
              Offset norm(Offset o) => Offset((o.dx / size.width).clamp(0.0, 1.0), (o.dy / size.height).clamp(0.0, 1.0));
              return ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: GestureDetector(
                  onPanStart: (d) => _penDown(norm(d.localPosition)),
                  onPanUpdate: (d) => _penMove(norm(d.localPosition)),
                  onPanEnd: (_) => _penUp(),
                  onPanCancel: _penUp,
                  child: CustomPaint(painter: _BoardPainter(_strokes, AppColors.primary, _peerInk), size: size),
                ),
              );
            }),
          ),
        ),
      ),
    ]);
  }

  static const _peerInk = Color(0xFFF97316);

  Widget _legend(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ]);

  /// Session 1 (1): the room hands over to the normal call: end this one now and wait until it is free.
  Future<void> _endForHandOver() async {
    if (!_closing) {
      _endedUnanswered();
      _send('bye', {});
    }
    _closing = true;
    _phase = _Phase.ended;
    await _cleanup();
  }

  bool _cleaned = false;
  Future<void> _cleanup() {
    if (_cleaned) return LiveCallScreen._mediaFree;
    _cleaned = true;
    final done = Completer<void>();
    LiveCallScreen._mediaFree = done.future;
    return _cleanupNow().whenComplete(() {
      if (!done.isCompleted) done.complete();
    });
  }

  Future<void> _cleanupNow() async {
    _flush?.cancel();
    _drip?.cancel();
    _qualityTimer?.cancel();
    _camTimer?.cancel();
    _retryTimer?.cancel();
    _discTimer?.cancel();
    if (_sharing) {
      for (final t in _screen?.getTracks() ?? const <MediaStreamTrack>[]) {
        try {
          await t.stop();
        } catch (_) {}
      }
    }
    if (CallNative.onHangUp == _hangUp) CallNative.onHangUp = null;
    CallNative.active(false); // stops the call service (and screen capture), lets the screen sleep again
    _hello?.cancel();
    _ring?.cancel();
    _startWatch?.cancel();
    _connectTimer?.cancel();
    _clock?.cancel();
    final ch = _ch;
    _ch = null;
    if (ch != null) Backend.I.closeChannel(ch);
    _usedBytes += await _bytesOf(_pc);
    unawaited(_saveLessonData());
    _reportReconnects();
    try {
      await _pc?.close();
    } catch (_) {}
    for (final t in _stream?.getTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await _stream?.dispose();
    } catch (_) {}
    _local.srcObject = null;
    _remote.srcObject = null;
    await _local.dispose();
    await _remote.dispose();
    if (!kIsWeb) {
      try {
        await Helper.setSpeakerphoneOn(false);
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _netWatch?.cancel();
    _levelTimer?.cancel();
    _lessonEndTimer?.cancel();
    _lessonCloseTimer?.cancel();
    if (!kIsWeb) SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]); // back to upright
    if (!_closing) {
      _endedUnanswered();
      _send('bye', {});
    }
    _closing = true;
    _phase = _Phase.ended;
    _cleanup();
    super.dispose();
  }

  // ------------------------------------------------------------------ UI
  String _status(BuildContext context) {
    final ar = context.isAr;
    String t(String a, String e) => ar ? a : e;
    switch (_phase) {
      case _Phase.starting:
        return t('جارٍ التحضير…', 'Getting ready…');
      case _Phase.waiting:
        return waitingText(peerLeft: _peerWentAway, who: whoLeft(room: widget.room, iAmTutor: _iAmTutor), ar: ar);
      case _Phase.connecting:
        return t('جارٍ الاتصال…', 'Connecting…');
      case _Phase.reconnecting:
        return switch (reconnectReason(deviceOnline: _netOff ? false : null, relayWarn: _relayWarn)) {
          ReconnectReason.internetOff => t('يبدو أن الإنترنت عندك مقطوع — سنعيد الاتصال فور عودته…',
              'Your internet seems to be off — we reconnect as soon as it is back…'),
          ReconnectReason.relayNotAnswering =>
            t('خادم ترحيل المكالمات لا يستجيب — نحاول مجدداً…', 'The call relay is not answering — trying again…'),
          ReconnectReason.plain => t('جارٍ إعادة الاتصال…', 'Reconnecting…'),
        };
      case _Phase.connected:
        final s = DateTime.now().difference(_connectedAt ?? DateTime.now()).inSeconds;
        return '${t('متصل', 'Connected')} · ${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
      case _Phase.noAnswer:
        return t('لا يوجد رد — لم ينضم الطرف الآخر.', 'No answer — the other person did not join.');
      case _Phase.failed:
        return switch (failureKind(relayConfigured: _hasRelay, relayGathered: _diag.relayGathered)) {
          FailureKind.network =>
            t('تعذّر الاتصال على هذه الشبكة. جرّب واي فاي أو بيانات أخرى.', 'Could not connect on this network. Try Wi-Fi or other data.'),
          FailureKind.relayNotAnswering => t('خادم ترحيل المكالمات لا يستجيب. حاول مجدداً بعد قليل أو جرّب شبكة أخرى.',
              'The call relay is not answering. Try again in a moment or use another network.'),
          FailureKind.noRelay => t('الطرفان متصلان لكن الشبكة تمنع الاتصال المباشر. أضف خادم ترحيل (TURN) من لوحة التحكم ← الإعدادات.',
              'Both sides joined, but the network blocks a direct connection. Add a call relay (TURN) in the dashboard → Settings.'),
        };
      case _Phase.declined:
        return t('رُفضت المكالمة.', 'The call was declined.');
      case _Phase.denied:
        return t('اسمح للتطبيق باستخدام الكاميرا والميكروفون من الإعدادات ثم حاول مجدداً.',
            'Allow camera and microphone for the app in Settings, then try again.');
      case _Phase.offline:
        if (_netOff) return t('يبدو أن الإنترنت عندك مقطوع.', 'Your internet seems to be off.');
        return t('تعذّر الوصول لخادم المكالمات. تحقّق من الإنترنت.', 'Could not reach the call server. Check your internet.');
      case _Phase.full:
        return t('المكالمة ممتلئة (شخصان فقط).', 'This call is full (two people only).');
      case _Phase.ended:
        return t('انتهت المكالمة', 'Call ended');
    }
    // ignore: dead_code
    return '';
  }

  @override
  Widget build(BuildContext context) {
    // Remote video: a video call, or the other person sharing the screen in a voice call (D4).
    final showRemote = _phase == _Phase.connected && _remoteVideo && (_peerSharing || (_video && !_weak && !_peerWeak));
    final name = _peerName.isEmpty ? context.tr(widget.video ? 'video_call' : 'voice_call') : _peerName;
    final bad = const {_Phase.noAnswer, _Phase.failed, _Phase.declined, _Phase.denied, _Phase.offline, _Phase.full}.contains(_phase);
    final diag = kDebugMode || widget.testMode || _showDiag;
    final buttons = <Widget>[
      _CallButton(icon: _micOn ? Icons.mic_rounded : Icons.mic_off_rounded, off: !_micOn, onTap: _toggleMic),
      if (_video) _CallButton(icon: _camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded, off: !_camOn, onTap: _toggleCam),
      if (_video && !kIsWeb) _CallButton(icon: Icons.cameraswitch_rounded, onTap: _flip),
      if (_video) _CallButton(key: const Key('weak-button'), icon: Icons.network_check_rounded, off: _weak, onTap: _toggleWeak),
      if (Caps.android) _CallButton(icon: _speaker ? Icons.volume_up_rounded : Icons.hearing_rounded, off: !_speaker, onTap: _toggleSpeaker),
      _CallButton(icon: Icons.draw_rounded, off: _board, dot: _boardUnseen, onTap: _toggleBoard),
      _CallButton(icon: _sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded, off: _sharing, onTap: _toggleShare),
      _CallButton(icon: Icons.call_end_rounded, color: AppColors.danger, onTap: _hangUp),
    ];
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_closing) {
          _endedUnanswered();
          _closing = true;
          _send('bye', {});
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1220),
        body: Stack(
          children: [
            // remote video (or audio-only renderer, kept tiny so the web app still plays the sound)
            Positioned.fill(
              child: Opacity(
                opacity: showRemote ? 1 : 0,
                child: RTCVideoView(
                  _remote,
                  objectFit: _peerSharing ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            ),
            // Session 1 (13): the waiting texts stay above the call buttons, also in the lesson room's narrow side
            // panel, where they were drawn behind the buttons. A small space gets a smaller picture and text.
            if (!showRemote)
              Positioned(
                left: 0,
                right: 0,
                top: MediaQuery.of(context).padding.top,
                bottom: MediaQuery.of(context).padding.bottom + callButtonsHeight(MediaQuery.of(context).size.width, buttons.length) + 8,
                child: LayoutBuilder(builder: (context, box) {
                  final small = box.maxHeight < 380 || box.maxWidth < 340;
                  return Center(
                child: SingleChildScrollView(
                  child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: small ? 12 : 28),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: small ? 56 : 112,
                      height: small ? 56 : 112,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(small ? 20 : 40),
                        gradient: const LinearGradient(colors: [Color(0xFF13B39E), AppColors.primary]),
                      ),
                      child: Text(name.trim().isEmpty ? 'د' : name.trim().characters.first,
                          style: TextStyle(color: Colors.white, fontSize: small ? 24 : 46, fontWeight: FontWeight.w800)),
                    ),
                    SizedBox(height: small ? 10 : 22),
                    Text(name, textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: small ? 17 : 26, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    // Long-press: show / hide the connection details (also in normal builds, D0).
                    GestureDetector(
                      key: const Key('call-status'),
                      onLongPress: () => setState(() => _showDiag = !_showDiag),
                      child: Text(_status(context),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: bad
                                  ? const Color(0xFFFFB4B4)
                                  : (_phase == _Phase.waiting && _peerWentAway ? const Color(0xFFFFD48A) : const Color(0xFF9FB0C8)),
                              fontSize: small ? 13 : 16,
                              height: 1.5)),
                    ),
                    if (_phase == _Phase.failed) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        key: const Key('call-retry'),
                        onPressed: _tryAgain,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(context.isAr ? 'حاول مجدداً' : 'Try again'),
                      ),
                    ],
                  ]),
                  ),
                ),
                  );
                }),
              ),
            if (showRemote)
              PositionedDirectional(
                top: MediaQuery.of(context).padding.top + 16,
                start: 18,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 6)])),
                  GestureDetector(
                    onLongPress: () => setState(() => _showDiag = !_showDiag),
                    child: Text(_status(context), style: const TextStyle(color: Color(0xFFE6EDF7), fontSize: 13, shadows: [Shadow(blurRadius: 6)])),
                  ),
                ]),
              ),
            if (_video && _stream != null)
              PositionedDirectional(
                top: MediaQuery.of(context).padding.top + 16,
                end: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 108,
                    height: 156,
                    color: const Color(0xFF222222),
                    child: Opacity(
                      opacity: _camOn ? 1 : 0.25,
                      child: RTCVideoView(_local, mirror: !_backCam, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                    ),
                  ),
                ),
              ),
            if (_board)
              Positioned(
                left: 8,
                right: 8,
                top: MediaQuery.of(context).padding.top + 8,
                bottom: MediaQuery.of(context).padding.bottom + 132,
                child: Container(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  decoration: BoxDecoration(color: const Color(0xEE0B1220), borderRadius: BorderRadius.circular(18)),
                  child: _boardView(context),
                ),
              ),
            if (_sharing)
              PositionedDirectional(
                top: MediaQuery.of(context).padding.top + 180,
                end: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(20)),
                  child: Text(context.isAr ? 'تشارك شاشتك' : 'Sharing your screen', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ),
            if (_sharing)
              PositionedDirectional(
                top: MediaQuery.of(context).padding.top + 214,
                end: 16,
                child: Container(
                  key: const Key('share-quality'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xCC0B1220), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                      Icons.speed_rounded,
                      color: _level >= 2 ? const Color(0xFF4ADE80) : (_level == 1 ? const Color(0xFFFBBF24) : const Color(0xFFF87171)),
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      context.isAr ? 'الجودة: ${_levels[_level].ar}' : 'Quality: ${_levels[_level].en}',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ]),
                ),
              ),
            if (_weak || _peerWeak)
              PositionedDirectional(
                top: MediaQuery.of(context).padding.top + (_video ? 180 : 16),
                start: 16,
                child: Container(
                  key: const Key('weak-mode'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xCCB45309), borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    _weak
                        ? (context.isAr ? 'إنترنت ضعيف: صوت ولوح فقط' : 'Weak internet: voice + board')
                        : (context.isAr ? 'إنترنت الطرف الآخر ضعيف: الفيديو متوقف' : 'Other side has weak internet: video paused'),
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            if (diag)
              Positioned(
                left: 12,
                right: 12,
                bottom: MediaQuery.of(context).padding.bottom + 110,
                child: Text(
                  'ch $_chStatus · sent $_sent · heard $_heard · peer ${_peer == null ? '-' : 'ok'}${_hasRelay ? ' · relay' : ''} · gen $_gen${_peerRestart ? '' : ' (old peer)'} · video $_sendKbps/${_camSteps[_camStep]} kbps · board dc $_dcDraws / sb $_supaDraws${_boardOnDc ? ' (dc)' : ''}\n${_diag.summary()}',
                  key: const Key('call-diag'),
                  textAlign: TextAlign.center,
                  maxLines: 5,
                  style: const TextStyle(color: Color(0xAAFFFFFF), fontSize: 11),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.of(context).padding.bottom + 28,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: buttons,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({super.key, required this.icon, required this.onTap, this.off = false, this.color, this.dot = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool off;
  final Color? color;
  final bool dot;

  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        Material(
          color: color ?? (off ? Colors.white : Colors.white.withOpacity(0.14)),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 58, height: 58, child: Icon(icon, color: off ? const Color(0xFF0B1220) : Colors.white, size: 26)),
          ),
        ),
        if (dot)
          Positioned(
            top: 2,
            right: 2,
            child: Container(width: 12, height: 12, decoration: const BoxDecoration(color: Color(0xFFF97316), shape: BoxShape.circle)),
          ),
      ]);
}

class _Stroke {
  _Stroke(this.id, this.mine);
  final String id;
  final bool mine;
  final List<Offset> pts = []; // 0..1 of the board's width / height
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.strokes, this.mineColor, this.peerColor);
  final List<_Stroke> strokes;
  final Color mineColor;
  final Color peerColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final grid = Paint()
      ..color = const Color(0xFFE8EEF5)
      ..strokeWidth = 1;
    for (double y = size.height / 16; y < size.height; y += size.height / 16) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (final st in strokes) {
      final paint = Paint()
        ..color = st.mine ? mineColor : peerColor
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (st.pts.length == 1) {
        final o = st.pts.first;
        canvas.drawCircle(Offset(o.dx * size.width, o.dy * size.height), 1.8, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path();
      for (int i = 0; i < st.pts.length; i++) {
        final o = Offset(st.pts[i].dx * size.width, st.pts[i].dy * size.height);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => true;
}
