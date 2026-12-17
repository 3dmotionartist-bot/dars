/// Session 2 (7): questions with numbers and symbols were drawn in the wrong order in the Arabic app:
/// "3 x 4 = ?" showed as "? = x 4 3" and "10 is greater than 9" as "is greater than 9 10". The text keeps its
/// own direction (from its first letter), and inside Arabic text every bit of maths reads left to right.
library;

const _lri = '\u2066'; // left-to-right isolate
const _rli = '\u2067'; // right-to-left isolate
const _pdi = '\u2069'; // end of the isolate

final _rtlChar = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');
final _ltrChar = RegExp(r'[A-Za-z\u00C0-\u024F]');

/// A run of maths: digits, Latin letters, operators and the spaces between them.
final _maths = RegExp(r'[0-9\u0660-\u0669A-Za-z(\[][0-9\u0660-\u0669A-Za-z+\-\u2212\u00D7\u00F7*/=<>\u2264\u2265\u2260^%().,:\[\]\u221A? ]*');
final _mathsMark = RegExp(r'[0-9\u0660-\u0669+\-\u2212\u00D7\u00F7*/=<>\u2264\u2265\u2260^%\u221A]');

/// Whether [s] reads right to left: its first letter is Arabic (or Hebrew). Text with no letters reads left to
/// right ("3 × 4 = ?").
bool readsRtl(String s) {
  for (final ch in s.runes) {
    final c = String.fromCharCode(ch);
    if (_rtlChar.hasMatch(c)) return true;
    if (_ltrChar.hasMatch(c)) return false;
  }
  return false;
}

/// [s] made safe to draw in either direction: the whole text is isolated in its own direction, and inside right-to-left
/// text each run of maths (with a digit or an operator) is isolated left to right. Empty or already-safe text comes back
/// as it is. For display only: never store or edit the result.
String bidiSafe(String s) {
  if (s.trim().isEmpty || s.contains(_lri) || s.contains(_rli)) return s;
  if (!readsRtl(s)) return '$_lri$s$_pdi';
  final out = s.replaceAllMapped(_maths, (m) {
    final run = m[0]!;
    final body = run.trimRight();
    if (!_mathsMark.hasMatch(body)) return run;
    return '$_lri$body$_pdi${run.substring(body.length)}';
  });
  return '$_rli$out$_pdi';
}

/// [s] without the marks [bidiSafe] adds (for tests and copying).
String bidiPlain(String s) => s.replaceAll(RegExp('[$_lri$_rli$_pdi]'), '');
