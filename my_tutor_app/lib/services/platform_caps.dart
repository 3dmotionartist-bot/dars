import 'package:flutter/foundation.dart';

/// Which kind of Dars this is (Round W, Windows app): the phone app (Android, with its own native code for
/// ringing, push, voice notes and video shrinking), the web app, or the desktop app (Windows), which has
/// none of the Android parts.
enum AppKind { android, web, desktop, other }

AppKind appKindOf(TargetPlatform platform, {required bool web}) {
  if (web) return AppKind.web;
  return switch (platform) {
    TargetPlatform.android => AppKind.android,
    TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => AppKind.desktop,
    _ => AppKind.other,
  };
}

class Caps {
  static AppKind get kind => appKindOf(defaultTargetPlatform, web: kIsWeb);

  /// The Android phone app (its MainActivity / services answer the 'dars/ring' channel).
  static bool get android => kind == AppKind.android;

  /// The Windows (desktop) app.
  static bool get desktop => kind == AppKind.desktop;

  /// Taking a photo with the camera from the chat (phones only; the desktop picks files).
  static bool get cameraPhoto => android;

  /// Recording voice notes (Android native code / the browser; not yet on the desktop).
  static bool get voiceRecording => !desktop;

  /// Voice notes and videos play inside the app; the desktop opens them in the computer's own player.
  static bool get inAppMedia => !desktop;
}
