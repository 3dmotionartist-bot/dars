/// Batch 9 (13.4): the lesson's shared notes.
///
/// Both people may type. Each change is sent whole (the notes are short), with a version number and who
/// made it; the higher version wins, and the same version is settled by the id, so both sides always end
/// with the same text. While I am typing, a change from the other side does not overwrite my typing: my
/// text gets the next version and is sent again, so both sides settle on what I typed.
///
/// An older app (batch 7) ignores the "notes" message and maps the unknown "notes" tab to the board.
///
/// No Flutter widgets here: tested in test/batch9_test.dart.
library;

const maxNotesChars = 20000;

class RoomNotes {
  String text = '';
  int version = 0;
  String by = '';

  /// When I last typed (this device's clock), to keep my typing from being overwritten.
  int typedAtMs = 0;

  static const typingGuardMs = 1500;

  /// I changed the text: returns the message to send (null when nothing changed).
  Map<String, dynamic>? edit(String newText, String me, int nowMs) {
    final t = newText.length > maxNotesChars ? newText.substring(0, maxNotesChars) : newText;
    typedAtMs = nowMs;
    if (t == text) return null;
    text = t;
    version += 1;
    by = me;
    return op();
  }

  Map<String, dynamic> op() => {'o': 'notes', 'v': version, 'by': by, 't': text};

  /// A message from the other side. Returns:
  /// - `true` when the text changed here,
  /// - `false` when it was older (or the same),
  /// - `null` when I am typing: mine is kept and must be sent again ([op] has the new version).
  bool? apply(Map<String, dynamic> op, String me, int nowMs) {
    final v = op['v'] is num ? (op['v'] as num).toInt() : int.tryParse('${op['v']}') ?? 0;
    final from = '${op['by'] ?? ''}';
    var t = '${op['t'] ?? ''}';
    if (t.length > maxNotesChars) t = t.substring(0, maxNotesChars);
    final newer = v > version || (v == version && from.compareTo(by) > 0);
    if (!newer) return false;
    if (t == text) {
      version = v;
      by = from;
      return false;
    }
    if (by == me && nowMs - typedAtMs < typingGuardMs && text.isNotEmpty) {
      version = v + 1;
      by = me;
      return null;
    }
    text = t;
    version = v;
    by = from;
    return true;
  }

  /// Saved notes from the server, used only while nothing was typed in the room yet.
  bool restore(String saved) {
    if (version > 0 || text.isNotEmpty || saved.isEmpty) return false;
    text = saved.length > maxNotesChars ? saved.substring(0, maxNotesChars) : saved;
    version = 1; // anything typed in the room (version 1 by a person) wins over the saved copy
    by = '';
    return true;
  }
}

/// Puts [symbol] where the cursor is (or over the selection) in [text]; returns the new text and cursor.
(String, int) insertAt(String text, int start, int end, String symbol) {
  final s = (start < 0 || start > text.length) ? text.length : start;
  final e = (end < s || end > text.length) ? s : end;
  return (text.substring(0, s) + symbol + text.substring(e), s + symbol.length);
}
