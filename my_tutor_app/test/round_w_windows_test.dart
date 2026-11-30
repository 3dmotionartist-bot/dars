import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/config.dart';
import 'package:my_tutor_app/services/platform_caps.dart';
import 'package:my_tutor_app/services/video_shrink.dart';

void main() {
  group('Round W: which kind of app', () {
    test('web wins over the platform', () {
      for (final p in TargetPlatform.values) {
        expect(appKindOf(p, web: true), AppKind.web);
      }
    });
    test('Android phone app', () {
      expect(appKindOf(TargetPlatform.android, web: false), AppKind.android);
    });
    test('Windows (and other computers) are the desktop app', () {
      expect(appKindOf(TargetPlatform.windows, web: false), AppKind.desktop);
      expect(appKindOf(TargetPlatform.linux, web: false), AppKind.desktop);
      expect(appKindOf(TargetPlatform.macOS, web: false), AppKind.desktop);
    });
    test('iPhone is not treated as Android', () {
      expect(appKindOf(TargetPlatform.iOS, web: false), AppKind.other);
    });
  });

  group('Round W: what each app can do', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('Windows: no camera photo, no voice recording, media opens outside, no video shrinking', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(Caps.desktop, isTrue);
      expect(Caps.android, isFalse);
      expect(Caps.cameraPhoto, isFalse);
      expect(Caps.voiceRecording, isFalse);
      expect(Caps.inAppMedia, isFalse);
      expect(VideoShrink.available, isFalse);
    });

    test('Android keeps everything it had', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(Caps.android, isTrue);
      expect(Caps.desktop, isFalse);
      expect(Caps.cameraPhoto, isTrue);
      expect(Caps.voiceRecording, isTrue);
      expect(Caps.inAppMedia, isTrue);
      expect(VideoShrink.available, isTrue);
    });
  });

  test('Round W: the Windows installer sits next to the APKs in the latest release', () {
    expect(DarsConfig.windowsSetupUrl, 'https://github.com/3dmotionartist-bot/dars/releases/latest/download/Dars-Setup.exe');
    expect(DarsConfig.windowsSetupUrl.startsWith(DarsConfig.apkBase), isTrue);
  });
}
