import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../l10n.dart';
import '../../room/participation.dart' show AudioLevelReader;
import '../../services/media_choice.dart';
import '../../theme.dart';

/// Build 83: the front camera was listed twice in the camera check. Keeps the first of devices that are the same:
/// the same id, the same name (ids that differ only by group, "Default - " / "Communications - " copies on a
/// computer), or a phone camera with the same plain name ("Camera 1, Facing front" and "Camera 3, Facing front"
/// are both "Front camera").
List<MediaDeviceInfo> uniqueDevices(List<MediaDeviceInfo> list, {required bool camera}) {
  final ids = <String>{}, names = <String>{};
  final out = <MediaDeviceInfo>[];
  for (final (i, d) in list.indexed) {
    final label = d.label.trim().replaceFirst(RegExp(r'^(default|communications)\s*-\s*', caseSensitive: false), '').toLowerCase();
    final plain = label.isEmpty ? '' : friendlyDeviceName(d.label, i, ar: false, camera: camera).toLowerCase();
    if (d.deviceId.isNotEmpty && ids.contains(d.deviceId)) continue;
    if (label.isNotEmpty && (names.contains(label) || names.contains(plain))) continue;
    if (d.deviceId.isNotEmpty) ids.add(d.deviceId);
    if (label.isNotEmpty) names..add(label)..add(plain);
    out.add(d);
  }
  return out;
}

/// Batch 4 (12.5): check the camera and the microphone before a lesson: a preview, a level bar that moves when
/// you speak, which camera and microphone to use, and "join with the camera off". Saved on this device and used
/// by the next call or lesson.
class DeviceCheckScreen extends StatefulWidget {
  const DeviceCheckScreen({super.key, this.openMedia = true});

  /// Tests: show the screen without opening the camera.
  final bool openMedia;

  @override
  State<DeviceCheckScreen> createState() => _DeviceCheckScreenState();
}

class _DeviceCheckScreenState extends State<DeviceCheckScreen> {
  final _view = RTCVideoRenderer();
  MediaStream? _stream;
  RTCPeerConnection? _pc;
  Timer? _tick;
  final _levels = AudioLevelReader();
  final _heard = AudioLevelReader(); // Session 1 (8): the receiving side of the test connection
  RTCPeerConnection? _echo;
  MediaChoice _choice = const MediaChoice();
  List<MediaDeviceInfo> _cams = const [], _mics = const [];
  double? _level; // null: this device does not report it
  String _error = '';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _choice = await MediaChoice.load();
    if (!widget.openMedia) {
      if (mounted) setState(() => _ready = true);
      return;
    }
    await _view.initialize();
    await _open();
  }

  Future<void> _open() async {
    await _close();
    try {
      _stream = await navigator.mediaDevices.getUserMedia({
        'audio': _choice.audio({'echoCancellation': true, 'noiseSuppression': true}),
        'video': _choice.video({'facingMode': 'user', 'width': {'ideal': 640}, 'height': {'ideal': 480}}),
      });
      _error = '';
    } catch (e) {
      try {
        _stream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
        _error = 'camera';
      } catch (_) {
        _error = 'all';
      }
    }
    if (!mounted) return _close();
    _view.srcObject = _stream;
    try {
      final all = await navigator.mediaDevices.enumerateDevices();
      _cams = uniqueDevices(all.where((d) => d.kind == 'videoinput').toList(), camera: true);
      _mics = uniqueDevices(all.where((d) => d.kind == 'audioinput').toList(), camera: false);
    } catch (_) {}
    await _startLevels();
    if (mounted) setState(() => _ready = true);
  }

  // The microphone level, read from WebRTC's own statistics.
  // Session 1 (8): the connection used to go nowhere, and such a connection never measures anything (the bar
  // stayed at 0% on the web and the tablet). Now two connections on this device talk to each other, so the
  // sound is really sent and measured: what this side sends, or else what the other side hears.
  Future<void> _startLevels() async {
    final s = _stream;
    if (s == null || s.getAudioTracks().isEmpty) return;
    try {
      final pc = await createPeerConnection({});
      final echo = await createPeerConnection({});
      _pc = pc;
      _echo = echo;
      pc.onIceCandidate = (c) => echo.addCandidate(c).catchError((_) {});
      echo.onIceCandidate = (c) => pc.addCandidate(c).catchError((_) {});
      for (final t in s.getAudioTracks()) {
        await pc.addTrack(t, s);
      }
      final offer = await pc.createOffer({'offerToReceiveAudio': false, 'offerToReceiveVideo': false});
      await pc.setLocalDescription(offer);
      await echo.setRemoteDescription(offer);
      final answer = await echo.createAnswer();
      await echo.setLocalDescription(answer);
      await pc.setRemoteDescription(answer);
      _tick = Timer.periodic(const Duration(milliseconds: 300), (_) async {
        try {
          final sent = _levels.read([for (final r in await pc.getStats()) (r.type, r.values)]).mine;
          final heard = _heard.read([for (final r in await echo.getStats()) (r.type, r.values)]).peer;
          if (mounted) setState(() => _level = micLevel(sent: sent, heard: heard));
        } catch (_) {}
      });
    } catch (_) {}
  }

  Future<void> _close() async {
    _tick?.cancel();
    _tick = null;
    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;
    try {
      await _echo?.close();
    } catch (_) {}
    _echo = null;
    for (final t in _stream?.getTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await _stream?.dispose();
    } catch (_) {}
    _stream = null;
  }

  Future<void> _set(MediaChoice c, {bool reopen = true}) async {
    setState(() => _choice = c);
    await c.save();
    if (reopen && widget.openMedia) await _open();
  }

  @override
  void dispose() {
    _close();
    if (widget.openMedia) _view.dispose(); // never initialized otherwise
    super.dispose();
  }

  // Session 1 (8): "Back camera" instead of "Camera 0, Facing back, Orientation 90".
  String _name(MediaDeviceInfo d, int i, bool ar, bool cam) => friendlyDeviceName(d.label, i, ar: ar, camera: cam);

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final camOk = _stream?.getVideoTracks().isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'فحص الكاميرا والميكروفون' : 'Check camera and microphone')),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              AspectRatio(
                aspectRatio: 4 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    color: AppColors.ink,
                    child: camOk
                        ? RTCVideoView(_view, mirror: !(_choice.cameraId.isNotEmpty && _choice.cameraFacing == 'environment'), objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                        : Center(
                            child: Text(
                              _error == 'all'
                                  ? (ar ? 'لا يمكن فتح الكاميرا ولا الميكروفون. اسمح لدرس باستخدامهما.' : 'Camera and microphone could not open. Allow Dars to use them.')
                                  : (ar ? 'لا تعمل الكاميرا. يمكنك الدخول بالصوت فقط.' : 'The camera is not working. You can join with voice only.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Icon(Icons.mic, color: AppColors.text2),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      key: const Key('mic-level'),
                      value: (_level ?? 0).clamp(0, 1) * 3 > 1 ? 1 : (_level ?? 0) * 3,
                      minHeight: 12,
                      backgroundColor: AppColors.line,
                      color: AppColors.success,
                    ),
                  ),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _level == null
                      ? (ar ? 'تكلّم: إن لم يتحرك الشريط فهذا الجهاز لا يعرض المستوى.' : 'Speak: if the bar does not move, this device does not show the level.')
                      : (ar ? 'تكلّم وراقب الشريط الأخضر.' : 'Speak and watch the green bar.'),
                  style: const TextStyle(color: AppColors.text3, fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
              if (_cams.length > 1)
                DropdownButtonFormField<String>(
                  key: const Key('pick-camera'),
                  value: _cams.any((d) => d.deviceId == _choice.cameraId) ? _choice.cameraId : '',
                  decoration: InputDecoration(labelText: ar ? 'الكاميرا' : 'Camera'),
                  items: [
                    DropdownMenuItem(value: '', child: Text(ar ? 'الكاميرا الأمامية' : 'Front camera')),
                    for (final (i, d) in _cams.indexed) DropdownMenuItem(value: d.deviceId, child: Text(_name(d, i, ar, true))),
                  ],
                  onChanged: (v) => _set(_choice.copyWith(
                      cameraId: v ?? '',
                      cameraFacing: cameraFacingOf(_cams.where((d) => d.deviceId == v).firstOrNull?.label ?? ''))),
                ),
              if (_mics.length > 1) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('pick-mic'),
                  value: _mics.any((d) => d.deviceId == _choice.micId) ? _choice.micId : '',
                  decoration: InputDecoration(labelText: ar ? 'الميكروفون' : 'Microphone'),
                  items: [
                    DropdownMenuItem(value: '', child: Text(ar ? 'الميكروفون المعتاد' : 'Usual microphone')),
                    for (final (i, d) in _mics.indexed) DropdownMenuItem(value: d.deviceId, child: Text(_name(d, i, ar, false))),
                  ],
                  onChanged: (v) => _set(_choice.copyWith(micId: v ?? '')),
                ),
              ],
              SwitchListTile(
                key: const Key('start-camera-off'),
                contentPadding: EdgeInsets.zero,
                value: _choice.startCameraOff,
                onChanged: (v) => _set(_choice.copyWith(startCameraOff: v), reopen: false),
                title: Text(ar ? 'الدخول والكاميرا مطفأة' : 'Join with the camera off'),
                subtitle: Text(ar ? 'تشغّلها من زر الكاميرا أثناء الدرس' : 'Turn it on with the camera button during the lesson'),
              ),
            ]),
    );
  }
}

/// Session 1 (8): the level the bar shows: the louder of what is sent and what the other side hears (null when
/// this device reports neither).
double? micLevel({double? sent, double? heard}) {
  if (sent == null && heard == null) return null;
  final a = sent ?? 0, b = heard ?? 0;
  return a > b ? a : b;
}
