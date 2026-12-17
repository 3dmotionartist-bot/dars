import 'dart:typed_data';

import 'package:flutter/services.dart';

/// 7.0 (crash 30 Nov: "Image picker is already active"): a second tap while the system picker is open
/// is ignored instead of crashing. Every picker in the app goes through [SafePicker.run].
class SafePicker {
  static bool _busy = false;

  static bool get busy => _busy;

  static Future<T?> run<T>(Future<T?> Function() pick) async {
    if (_busy) return null;
    _busy = true;
    try {
      return await pick();
    } on PlatformException catch (e) {
      if (e.code == 'already_active') return null;
      rethrow;
    } finally {
      _busy = false;
    }
  }
}

/// 1.6: what a picked file really is, from its first bytes (the picker's name and type are often missing
/// or wrong on phones). Returns a MIME type, or '' when unknown.
String sniffMime(Uint8List b) {
  bool at(int i, List<int> sig) {
    if (b.length < i + sig.length) return false;
    for (var k = 0; k < sig.length; k++) {
      if (b[i + k] != sig[k]) return false;
    }
    return true;
  }

  if (at(0, [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (at(0, [0x25, 0x50, 0x44, 0x46])) return 'application/pdf'; // %PDF
  if (at(0, [0x52, 0x49, 0x46, 0x46]) && at(8, [0x57, 0x45, 0x42, 0x50])) return 'image/webp'; // RIFF....WEBP
  if (at(4, [0x66, 0x74, 0x79, 0x70])) {
    // ISO box "ftyp": HEIC / HEIF photos from iPhones and some Android cameras
    final brand = String.fromCharCodes(b.sublist(8, b.length < 12 ? b.length : 12));
    if (const ['heic', 'heix', 'hevc', 'heim', 'heis', 'mif1', 'msf1'].contains(brand)) return 'image/heic';
  }
  return '';
}

/// The file extension that goes with a MIME type from [sniffMime].
String extForMime(String mime) => switch (mime) {
      'image/png' => 'png',
      'application/pdf' => 'pdf',
      'image/webp' => 'webp',
      'image/heic' => 'heic',
      _ => 'jpg',
    };

/// Why a document can't be sent, or null when it can (10 MB, JPEG / PNG / WEBP / PDF).
/// HEIC photos are refused with a way out: the admin's browser can't show them.
String? docProblem(Uint8List b, {required bool ar}) {
  if (b.isEmpty) return ar ? 'الملف فارغ. جرّب مرة أخرى.' : 'The file is empty. Try again.';
  if (b.length > 10 * 1024 * 1024) {
    return ar ? 'الملف كبير جداً (الحد 10 ميغابايت). صوّر الوثيقة بالكاميرا بدل ذلك.' : 'The file is too big (10 MB max). Take a photo of the document with the camera instead.';
  }
  final m = sniffMime(b);
  if (m == 'image/heic') {
    return ar
        ? 'صيغة الصورة HEIC غير مدعومة. اضغط «التقاط صورة» أو اختر صورة JPG أو ملف PDF.'
        : 'HEIC photos are not supported. Use "Take a photo", or choose a JPG photo or a PDF.';
  }
  if (m.isEmpty) return ar ? 'نوع الملف غير مدعوم. اختر صورة أو ملف PDF.' : 'This file type is not supported. Choose a photo or a PDF.';
  return null;
}

/// Session 2 (J.8): what to tell the person when the camera or the photos could not open, from the
/// picker's error code ('' when unknown).
String photoPickProblem(String code, {required bool camera, required bool ar}) {
  if (code == 'camera_access_denied' || code == 'photo_access_denied') {
    return ar
        ? 'Dars لا يملك إذن ${camera ? 'الكاميرا' : 'الصور'}. افتح إعدادات التطبيق واسمح به ثم حاول مجدداً.'
        : 'Dars is not allowed to use the ${camera ? 'camera' : 'photos'}. Allow it in the app settings, then try again.';
  }
  if (camera) {
    return ar
        ? 'تعذّر فتح الكاميرا. أغلق أي تطبيق يستخدمها ثم حاول مجدداً، أو اختر صورة من المعرض.'
        : 'Could not open the camera. Close any app that uses it and try again, or choose a picture from the gallery.';
  }
  return ar ? 'تعذّر فتح الصور' : 'Could not open the photos';
}
