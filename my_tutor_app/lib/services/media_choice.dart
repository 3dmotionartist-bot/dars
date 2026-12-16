import 'package:shared_preferences/shared_preferences.dart';

/// Batch 4 (12.5): the camera and microphone picked on the "Check camera and microphone" screen, and whether
/// calls start with the camera off. Kept on this device only.
class MediaChoice {
  final String cameraId; // '' = the usual front camera
  final String micId; // '' = the usual microphone
  final bool startCameraOff;

  /// Session 1 (8): which way the chosen camera faces ('user', 'environment' or '' when unknown), from its name.
  /// Android's WebRTC finds a camera by facing, not by the id the device list gives ("0"), so "Facing back"
  /// opened the front camera.
  final String cameraFacing;
  const MediaChoice({this.cameraId = '', this.micId = '', this.startCameraOff = false, this.cameraFacing = ''});

  static const _cam = 'dars.media.camera', _mic = 'dars.media.mic', _off = 'dars.media.cam_off', _facing = 'dars.media.facing';

  static Future<MediaChoice> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      return MediaChoice(
        cameraId: p.getString(_cam) ?? '',
        micId: p.getString(_mic) ?? '',
        startCameraOff: p.getBool(_off) ?? false,
        cameraFacing: p.getString(_facing) ?? '',
      );
    } catch (_) {
      return const MediaChoice();
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_cam, cameraId);
    await p.setString(_mic, micId);
    await p.setBool(_off, startCameraOff);
    await p.setString(_facing, cameraFacing);
  }

  MediaChoice copyWith({String? cameraId, String? micId, bool? startCameraOff, String? cameraFacing}) => MediaChoice(
      cameraId: cameraId ?? this.cameraId,
      micId: micId ?? this.micId,
      startCameraOff: startCameraOff ?? this.startCameraOff,
      cameraFacing: cameraFacing ?? this.cameraFacing);

  /// The audio constraints with the chosen microphone (if any).
  Map<String, dynamic> audio(Map<String, dynamic> base) => {...base, if (micId.isNotEmpty) 'deviceId': micId};

  /// The video constraints with the chosen camera instead of "the front camera" (if one was chosen). When the
  /// chosen camera's facing is known it is asked for too, so phones open that camera.
  Map<String, dynamic> video(Map<String, dynamic> base) {
    if (cameraId.isEmpty) return base;
    final out = {...base}..remove('facingMode');
    if (cameraFacing.isNotEmpty) out['facingMode'] = cameraFacing;
    out['deviceId'] = cameraId;
    return out;
  }
}

/// Session 1 (8): which way a camera faces, from the name the device gives it
/// ("Camera 0, Facing back, Orientation 90", "camera2 1, facing front", "Back Camera", "FaceTime HD Camera").
String cameraFacingOf(String label) {
  final l = label.toLowerCase();
  if (RegExp(r'facing back|\bback\b|rear|environment').hasMatch(l)) return 'environment';
  if (RegExp(r'facing front|\bfront\b|\buser\b|facetime').hasMatch(l)) return 'user';
  return '';
}

/// Session 1 (8): a name people understand instead of the device's own ("Camera 0, Facing back, Orientation 90"
/// becomes "Back camera"). A computer's own names ("Logitech C920") are kept; nameless devices get a number.
String friendlyDeviceName(String label, int index, {required bool ar, required bool camera}) {
  final l = label.trim();
  if (camera) {
    final raw = RegExp(r'^camera2? ?\d+\s*,|orientation \d+', caseSensitive: false).hasMatch(l);
    final facing = cameraFacingOf(l);
    if (l.isEmpty || raw) {
      if (facing == 'environment') return ar ? 'الكاميرا الخلفية' : 'Back camera';
      if (facing == 'user') return ar ? 'الكاميرا الأمامية' : 'Front camera';
      return ar ? 'كاميرا ${index + 1}' : 'Camera ${index + 1}';
    }
    return l;
  }
  if (l.isEmpty || RegExp(r'^\d+$').hasMatch(l)) return ar ? 'ميكروفون ${index + 1}' : 'Microphone ${index + 1}';
  return l;
}
