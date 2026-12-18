import 'dart:typed_data';

/// 18 Dec (security review 1): a chat file or voice note is opened (or sent) only when it is a known kind of
/// file, so a program renamed or sent as a "voice note" never runs on the computer. The same lists as the server
/// (filter_message, storage policy "safe file names").

const voiceExts = {'m4a', 'aac', 'mp3', 'ogg', 'oga', 'opus', 'wav', 'webm', 'mp4'};
const imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'bmp', 'avif'};
const videoExts = {'mp4', 'mov', 'm4v', 'webm', '3gp', 'mkv'};
const docExts = {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt'};

/// Never opened or sent, whatever the chat says it is.
const blockedExts = {
  'exe', 'com', 'bat', 'cmd', 'ps1', 'psm1', 'psd1', 'msi', 'msp', 'msix', 'appx', 'lnk', 'url', 'js', 'jse',
  'vbs', 'vbe', 'wsf', 'wsh', 'hta', 'scr', 'pif', 'cpl', 'jar', 'reg', 'dll', 'sys', 'inf', 'scf', 'apk', 'xapk',
  'aab', 'dmg', 'pkg', 'app', 'sh', 'bash', 'command', 'deb', 'rpm', 'run', 'bin', 'svg', 'svgz', 'html', 'htm',
  'xhtml', 'shtml', 'xml', 'iso', 'img', 'vhd', 'vhdx', 'chm', 'application', 'gadget', 'docm', 'xlsm', 'pptm',
  'dotm', 'xltm', 'xlam', 'ppam', 'ppsm',
};

/// The kind of chat file: what may be opened or sent for it.
enum ChatFileKind { voice, image, video, doc }

/// The extension of a name or stored path ('' when none), lower case, without a "?query".
String fileExt(String nameOrPath) {
  final path = nameOrPath.split('?').first.trim();
  return RegExp(r'\.([a-zA-Z0-9]{1,10})$').firstMatch(path)?.group(1)?.toLowerCase() ?? '';
}

/// May a file with this extension be opened or sent as [kind]?
bool fileTypeAllowed(String ext, ChatFileKind kind) {
  final e = ext.toLowerCase();
  if (e.isEmpty || blockedExts.contains(e)) return false;
  return switch (kind) {
    ChatFileKind.voice => voiceExts.contains(e),
    ChatFileKind.image => imageExts.contains(e),
    ChatFileKind.video => videoExts.contains(e),
    ChatFileKind.doc => docExts.contains(e) || videoExts.contains(e),
  };
}

bool _at(Uint8List b, int i, List<int> sig) {
  if (b.length < i + sig.length) return false;
  for (var k = 0; k < sig.length; k++) {
    if (b[i + k] != sig[k]) return false;
  }
  return true;
}

/// Starts like a program or a script (Windows .exe/.dll "MZ", Linux "ELF", "#!" scripts, Java/class files).
bool looksLikeProgram(Uint8List b) =>
    _at(b, 0, [0x4D, 0x5A]) || // MZ
    _at(b, 0, [0x7F, 0x45, 0x4C, 0x46]) || // ELF
    _at(b, 0, [0x23, 0x21]) || // #!
    _at(b, 0, [0xCA, 0xFE, 0xBA, 0xBE]) || // Java class / Mach-O fat
    _at(b, 0, [0xCF, 0xFA, 0xED, 0xFE]) || _at(b, 0, [0xCE, 0xFA, 0xED, 0xFE]); // Mach-O

bool _isMedia(Uint8List b) =>
    _at(b, 4, [0x66, 0x74, 0x79, 0x70]) || // ISO "ftyp": m4a, mp4, mov, 3gp, m4v
    _at(b, 0, [0x4F, 0x67, 0x67, 0x53]) || // OggS: ogg, oga, opus
    _at(b, 0, [0x1A, 0x45, 0xDF, 0xA3]) || // EBML: webm, mkv
    (_at(b, 0, [0x52, 0x49, 0x46, 0x46]) && _at(b, 8, [0x57, 0x41, 0x56, 0x45])) || // RIFF....WAVE
    _at(b, 0, [0x49, 0x44, 0x33]) || // ID3: mp3
    (b.length > 1 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) || // MPEG audio frame / ADTS (aac, mp3)
    (_at(b, 0, [0x00, 0x00, 0x00]) && b.length > 7 && _at(b, 4, [0x6D, 0x6F, 0x6F, 0x76])); // old QuickTime "moov"

/// Do the first bytes of a file fit its extension? Used before a downloaded chat file is opened.
bool bytesFitExt(Uint8List b, String ext) {
  if (b.isEmpty || looksLikeProgram(b)) return false;
  final e = ext.toLowerCase();
  if (voiceExts.contains(e) || videoExts.contains(e)) return _isMedia(b);
  return switch (e) {
    'pdf' => _at(b, 0, [0x25, 0x50, 0x44, 0x46]), // %PDF
    'docx' || 'xlsx' || 'pptx' => _at(b, 0, [0x50, 0x4B, 0x03, 0x04]), // zip
    'doc' || 'xls' || 'ppt' =>
      _at(b, 0, [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) || _at(b, 0, [0x7B, 0x5C, 0x72, 0x74, 0x66]), // OLE, {\rtf
    'txt' => !b.take(4096).contains(0),
    'jpg' || 'jpeg' => _at(b, 0, [0xFF, 0xD8, 0xFF]),
    'png' => _at(b, 0, [0x89, 0x50, 0x4E, 0x47]),
    'gif' => _at(b, 0, [0x47, 0x49, 0x46, 0x38]),
    'webp' => _at(b, 0, [0x52, 0x49, 0x46, 0x46]) && _at(b, 8, [0x57, 0x45, 0x42, 0x50]),
    'bmp' => _at(b, 0, [0x42, 0x4D]),
    'heic' || 'heif' || 'avif' => _at(b, 4, [0x66, 0x74, 0x79, 0x70]),
    _ => false,
  };
}

/// Before a chat file is sent: is its extension allowed for [kind], and is it not a program?
bool canSendFile(String name, Uint8List bytes, ChatFileKind kind) =>
    fileTypeAllowed(fileExt(name), kind) && !looksLikeProgram(bytes);

/// Unicode direction marks and isolates (U+200E/F, U+202A–E, U+2066–9, U+061C): removed from shown file names
/// so a name always reads with its real extension (review 7).
String stripBidi(String s) => s.replaceAll(RegExp('[\u200E\u200F\u202A-\u202E\u2066-\u2069\u061C]'), '');

/// The message the person sees when a file type is refused.
String fileTypeRefused(bool ar) => ar ? 'هذا النوع من الملفات غير مسموح' : 'This file type is not allowed';

/// What happened when a chat file was to be opened in another app.
enum DocOpen { opened, failed, blocked }
