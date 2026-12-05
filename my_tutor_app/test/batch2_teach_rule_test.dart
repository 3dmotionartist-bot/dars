import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/platform_caps.dart';
import 'package:my_tutor_app/services/teach_rule.dart';

Map<String, Object?> browser({String ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131', bool? uaMobile = false, String platform = 'Win32',
        int touch = 0, bool fine = true, bool hover = true, num w = 1920, num h = 1080}) =>
    {'ua': ua, 'uaMobile': uaMobile, 'platform': platform, 'touch': touch, 'pointerFine': fine, 'hover': hover, 'screenW': w, 'screenH': h};

void main() {
  group('Batch 2 (11.0): which device is this', () {
    test('the Windows app and the Android app', () {
      expect(teachDeviceOf(AppKind.desktop, const {}), TeachDevice.windows);
      expect(teachDeviceOf(AppKind.android, const {}), TeachDevice.android);
    });
    test('the web app on a laptop (also a touch-screen laptop with a touchpad)', () {
      expect(teachDeviceOf(AppKind.web, browser()), TeachDevice.webDesktop);
      expect(teachDeviceOf(AppKind.web, browser(touch: 10)), TeachDevice.webDesktop);
      expect(teachDeviceOf(AppKind.web, browser(ua: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) Safari', uaMobile: null, platform: 'MacIntel')), TeachDevice.webDesktop);
    });
    test('a phone browser, also in "Desktop site" mode, is refused', () {
      expect(teachDeviceOf(AppKind.web, browser(ua: 'Mozilla/5.0 (Linux; Android 14; Redmi Note 12) Mobile Chrome', uaMobile: true, touch: 5, fine: false, hover: false, w: 393, h: 873)), TeachDevice.webPhone);
      // Desktop site: a desktop user agent, but still a touch phone
      expect(teachDeviceOf(AppKind.web, browser(ua: 'Mozilla/5.0 (X11; Linux x86_64) Chrome/131', uaMobile: false, platform: 'Linux armv8l', touch: 5, fine: false, hover: false, w: 393, h: 873)), TeachDevice.webPhone);
    });
    test('an iPad that says "Mac", and a small window, are refused', () {
      expect(teachDeviceOf(AppKind.web, browser(ua: 'Mozilla/5.0 (Macintosh; Intel Mac OS X) Safari', uaMobile: null, platform: 'MacIntel', touch: 5)), TeachDevice.webPhone);
      expect(teachDeviceOf(AppKind.web, browser(w: 500, h: 400)), TeachDevice.webPhone);
    });
  });

  group('Batch 2 (11.0): the rule', () {
    test('computer only: Windows app and computer browser yes, phone no', () {
      expect(mayTeachFrom(TeachDevice.windows, computerOnly: true), isTrue);
      expect(mayTeachFrom(TeachDevice.webDesktop, computerOnly: true), isTrue);
      expect(mayTeachFrom(TeachDevice.android, computerOnly: true), isFalse);
      expect(mayTeachFrom(TeachDevice.webPhone, computerOnly: true), isFalse);
    });
    test('switched off (or an excepted tutor): anywhere', () {
      expect(mayTeachFrom(TeachDevice.android, computerOnly: false), isTrue);
    });
    test('joinLesson asks the rule for tutors and records the device', () {
      final s = File('lib/state/app_state.dart').readAsStringSync();
      expect(s.contains('if (role == UserRole.tutor && !await mayTeachHere())'), isTrue);
      expect(s.contains("_b.logAttendance(l.id, 'join', device: device)"), isTrue);
      expect(s.contains("Key('teachFromComputer')"), isTrue);
    });
  });
}
