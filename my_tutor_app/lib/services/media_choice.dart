import 'package:shared_preferences/shared_preferences.dart';

/// Batch 4 (12.5): the camera and microphone picked on the "Check camera and microphone" screen, and whether
/// calls start with the camera off. Kept on this device only.
class MediaChoice {
  final String cameraId; // '' = the usual front camera
  final String micId; // '' = the usual microphone
  final bool startCameraOff;
  const MediaChoice({this.cameraId = '', this.micId = '', this.startCameraOff = false});

  static const _cam = 'dars.media.camera', _mic = 'dars.media.mic', _off = 'dars.media.cam_off';

  static Future<MediaChoice> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      return MediaChoice(cameraId: p.getString(_cam) ?? '', micId: p.getString(_mic) ?? '', startCameraOff: p.getBool(_off) ?? false);
    } catch (_) {
      return const MediaChoice();
    }
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_cam, cameraId);
    await p.setString(_mic, micId);
    await p.setBool(_off, startCameraOff);
  }

  MediaChoice copyWith({String? cameraId, String? micId, bool? startCameraOff}) => MediaChoice(
      cameraId: cameraId ?? this.cameraId, micId: micId ?? this.micId, startCameraOff: startCameraOff ?? this.startCameraOff);

  /// The audio constraints with the chosen microphone (if any).
  Map<String, dynamic> audio(Map<String, dynamic> base) => {...base, if (micId.isNotEmpty) 'deviceId': micId};

  /// The video constraints with the chosen camera instead of "the front camera" (if one was chosen).
  Map<String, dynamic> video(Map<String, dynamic> base) {
    if (cameraId.isEmpty) return base;
    return {...base..remove('facingMode'), 'deviceId': cameraId};
  }
}
