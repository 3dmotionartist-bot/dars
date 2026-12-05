import 'platform_caps.dart';

/// Batch 2 (11.0, owner 5 Dec): tutors teach booked and trial lessons from the Dars Windows app, or the
/// web app on a real computer, so the lesson is the best it can be for the student. Everything else works
/// from the phone.
///
/// The web app checks that the browser is on a computer: not a phone or tablet user agent (including an
/// iPad that says "Mac"), a fine pointer with hover (mouse or touchpad), and a screen at least 600 px on the
/// short side. A phone's "Desktop site" mode still has a coarse touch pointer, so it is refused.
/// It can't be made tamper-proof in a browser; every join also records the device for the Dars team.
enum TeachDevice { windows, webDesktop, webPhone, android, other }

TeachDevice teachDeviceOf(AppKind kind, Map<String, Object?> s) {
  switch (kind) {
    case AppKind.android:
      return TeachDevice.android;
    case AppKind.desktop:
      return TeachDevice.windows;
    case AppKind.other:
      return TeachDevice.other;
    case AppKind.web:
      break;
  }
  final ua = '${s['ua'] ?? ''}';
  final phoneUa = RegExp(r'Android|iPhone|iPad|iPod|Mobile|Silk|Kindle|Opera Mini|IEMobile', caseSensitive: false).hasMatch(ua);
  final touch = (s['touch'] as num?)?.toInt() ?? 0;
  final ipadAsMac = '${s['platform'] ?? ''}' == 'MacIntel' && touch > 1;
  final uaMobile = s['uaMobile'] == true;
  final fine = s['pointerFine'] == true;
  final hover = s['hover'] == true;
  final w = (s['screenW'] as num?)?.toDouble() ?? 0;
  final h = (s['screenH'] as num?)?.toDouble() ?? 0;
  final short = w < h ? w : h;
  final desktop = !phoneUa && !ipadAsMac && !uaMobile && fine && hover && short >= 600;
  return desktop ? TeachDevice.webDesktop : TeachDevice.webPhone;
}

/// The name stored with the lesson's join (attendance log).
String teachDeviceName(TeachDevice d) => switch (d) {
      TeachDevice.windows => 'windows',
      TeachDevice.webDesktop => 'web-desktop',
      TeachDevice.webPhone => 'web-phone',
      TeachDevice.android => 'android',
      TeachDevice.other => 'other',
    };

/// May the tutor teach the lesson from this device?
bool mayTeachFrom(TeachDevice d, {required bool computerOnly}) =>
    !computerOnly || d == TeachDevice.windows || d == TeachDevice.webDesktop;
