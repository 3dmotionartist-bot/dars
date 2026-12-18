/// The server's contact filter (mask_contacts in 20261119000017_round_e.sql), run in the app BEFORE a text
/// goes live to the other person in the lesson room (board text, shared notes). Only sure contact details
/// (a phone number, an e-mail, an @handle, a link to a messaging or social app) are replaced by •••; times,
/// dates, prices and maths pass. The server still masks the saved copy, so an older app cannot skip it.
library;

const _digitsFrom = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹０１２３４５６７８９';

/// Digits written in other scripts become 0–9; emoji keycaps (0️⃣) become plain digits.
String contactLight(String p) {
  final out = StringBuffer();
  for (final r in p.runes) {
    if (r == 0xFE0F || r == 0x20E3) continue;
    final i = _digitsFrom.runes.toList().indexOf(r);
    if (i >= 0) {
      out.write(i % 10);
    } else if (r >= 0x1D7CE && r <= 0x1D7FF) {
      out.write((r - 0x1D7CE) % 10); // mathematical digits (bold, double-struck, sans, mono)
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

const _words = {
  'zero': '0', 'oh': '0', 'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5', 'six': '6', 'seven': '7',
  'eight': '8', 'nine': '9',
  'صفر': '0', 'زيرو': '0', 'واحد': '1', 'وحده': '1', 'وحدة': '1', 'اثنين': '2', 'اثنان': '2', 'إثنين': '2', 'ثنين': '2',
  'تنين': '2', 'اتنين': '2', 'ثلاثة': '3', 'ثلاثه': '3', 'ثلاث': '3', 'تلاتة': '3', 'تلاته': '3', 'تلات': '3',
  'اربعة': '4', 'أربعة': '4', 'اربعه': '4', 'أربعه': '4', 'اربع': '4', 'أربع': '4',
  'خمسة': '5', 'خمسه': '5', 'خمس': '5', 'ستة': '6', 'سته': '6', 'سبعة': '7', 'سبعه': '7', 'سبع': '7',
  'ثمانية': '8', 'ثمانيه': '8', 'ثمنية': '8', 'تمانية': '8', 'تمانيه': '8', 'ثمان': '8', 'تسعة': '9', 'تسعه': '9', 'تسع': '9',
};

String _tr(String s, String from, String to) {
  final b = StringBuffer();
  for (final c in s.split('')) {
    final i = from.indexOf(c);
    b.write(i >= 0 ? to[i] : c);
  }
  return b.toString();
}

/// Text prepared for the phone check (contact_digits on the server).
String contactDigits(String p) {
  final b = contactLight(p).toLowerCase();
  final out = StringBuffer();
  for (var tok in b.split(RegExp(r'\s+'))) {
    final core = tok.replaceAll(RegExp(r'^[^a-z0-9ء-ي]+|[^a-z0-9ء-ي]+$'), '');
    var d = _words[core];
    if (d == null && core.startsWith('و')) d = _words[core.substring(1)];
    if (d != null) {
      tok = d;
    } else if (RegExp(r'\d').hasMatch(tok) && RegExp(r'^[0-9oli+().,*/_-]+$').hasMatch(tok)) {
      tok = _tr(tok, 'oli', '011');
    }
    out.write(' ');
    out.write(tok);
  }
  var o = out.toString();
  o = o.replaceAll(RegExp(r'(https?://|www\.)\S+'), ' ¦ ');
  o = o.replaceAll(RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'), ' ¦ ');
  o = o.replaceAllMapped(RegExp(r'(\d) ?[a-zء-ي] ?(?=\d)'), (m) => '${m[1]}-');
  o = o.replaceAll(RegExp(r'(?<![\d.,:/-])(19|20)\d\d[-/.]\d{1,2}[-/.]\d{1,2}(?!\d|[-/.,]\d)'), ' ¦ ');
  o = o.replaceAll(RegExp(r'(?<![\d.,:/-])\d{1,2}[-/.]\d{1,2}[-/.]((19|20)\d\d|\d\d)(?!\d|[-/.,]\d)'), ' ¦ ');
  o = o.replaceAll(RegExp(r'(?<![\d.,:/-])\d{1,2}[:.]\d\d(:\d\d)?(?!\d|[:.,/-]\d)'), ' ¦ ');
  o = o.replaceAll(RegExp(r'(?<![\d.,:/-])\d{1,2}/\d{1,2}(?!\d|[/.,-]\d)'), ' ¦ ');
  o = o.replaceAll(RegExp(r'(?<![\d.,])(0|[1-9]\d*)[.,]\d+(?!\d|[.,]\d)'), ' ¦ ');
  return o;
}

/// The phone check on one run of digits and separators: 'sure' = hide, 'possible' = flag only, null = no phone.
String? contactPhoneRun(String r) {
  if (RegExp(r'^\d{1,3}([.,]\d{3})+$').hasMatch(r)) return null;
  final g = [for (final m in RegExp(r'\+?\d+').allMatches(r)) m[0]!];
  final n = g.length;
  String strip(String s) => s.replaceFirst(RegExp(r'^\++'), '');
  BigInt v(int k) => BigInt.parse(strip(g[k]));
  String? best;
  for (var i = 0; i < n; i++) {
    if (!(g[i].startsWith('+') || RegExp(r'^(0|9)').hasMatch(g[i]))) continue;
    if (RegExp(r'^0{3,}$').hasMatch(g[i])) continue;
    var d = '';
    for (var j = i; j < n; j++) {
      d += strip(g[j]);
      if (d.length > 15) break;
      if (j - i >= 2) {
        var ap = true;
        final step = v(i + 1) - v(i);
        for (var k = i + 2; k <= j; k++) {
          if (v(k) - v(k - 1) != step || step == BigInt.zero) {
            ap = false;
            break;
          }
        }
        if (ap) continue;
      }
      if (d.length >= 9 && d.length <= 13 && (g[i].startsWith('+') || g[i].startsWith('0'))) return 'sure';
      if (g[i].startsWith('00') && d.length >= 11 && d.length <= 15) return 'sure';
      if (RegExp(r'^(00)?9639\d{8}$').hasMatch(d)) return 'sure';
      if (best == null && j == n - 1 && (RegExp(r'^9\d{8}$').hasMatch(d) || (g[i].startsWith('0') && d.length >= 7 && d.length <= 8))) {
        best = 'possible';
      }
    }
  }
  return best;
}

final _run = RegExp(r'\+?\d(?:[\s().,*/_+-]*\d)*');
const _apps = r'(?:wa\.me|chat\.whatsapp\.com|api\.whatsapp\.com|whatsapp\.com/|t\.me/|telegram\.me|telegram\.org/|instagram\.com|instagr\.am|snapchat\.com|facebook\.com|fb\.com|fb\.me|m\.me/|tiktok\.com|zoom\.us|zoom\.com/j|linkedin\.com|lnkd\.in|discord\.gg|discord\.com|discordapp\.com|skype\.com|skype:|signal\.me|signal\.group|viber\.com|vb\.me|line\.me|twitter\.com|threads\.net|meet\.google\.com|teams\.microsoft\.com)';

/// True if the text holds a sure contact detail (contact_hidden on the server).
bool contactHidden(String text) {
  if (text.trim().isEmpty) return false;
  final lb = contactLight(text).toLowerCase();
  for (final m in _run.allMatches(contactDigits(text))) {
    if (contactPhoneRun(m[0]!) == 'sure') return true;
  }
  if (RegExp(r'[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}').hasMatch(lb)) return true;
  if (RegExp(r'[a-z0-9._%+-]{2,}\s*(?:\(at\)|\[at\]|\{at\}|\bat\b|@)\s*[a-z0-9-]{2,}\s*(?:\(dot\)|\[dot\]|\{dot\}|\bdot\b|\.)\s*(?:com|net|org|me|io|co|sy|edu|info)\b')
      .hasMatch(lb)) {
    return true;
  }
  final h = RegExp(r'(?:^|[^a-z0-9._%+@-])(@[a-z0-9_][a-z0-9_.]{2,29})').firstMatch(lb);
  if (h != null && RegExp(r'[a-z]').hasMatch(h[1]!)) return true;
  if (RegExp('$_apps\\S*').hasMatch(lb)) return true;
  return false;
}

/// The text with its contact details replaced by ••• (mask_contacts on the server). If a number is hidden in
/// words or look-alike letters, the whole text becomes •••.
String maskContacts(String text) {
  if (!contactHidden(text)) return text;
  var b = contactLight(text);
  for (final m in _run.allMatches(b).toList()) {
    final r = m[0]!;
    if (contactPhoneRun(contactDigits(r)) == 'sure') b = b.replaceAll(r.trim(), '•••');
  }
  b = b.replaceAll(RegExp(r'[a-z0-9._%+-]+\s*@\s*[a-z0-9.-]+\s*\.\s*[a-z]{2,}', caseSensitive: false), '•••');
  b = b.replaceAll(
      RegExp(r'[a-z0-9._%+-]{2,}\s*(\(at\)|\[at\]|\{at\}|\bat\b)\s*[a-z0-9-]{2,}\s*(\(dot\)|\[dot\]|\{dot\}|\bdot\b|\.)\s*[a-z]{2,4}\b', caseSensitive: false),
      '•••');
  b = b.replaceAllMapped(RegExp(r'(^|[^a-z0-9._%+@-])@[a-z0-9_][a-z0-9_.]{2,29}', caseSensitive: false), (m) => '${m[1]}•••');
  b = b.replaceAll(RegExp('$_apps\\S*', caseSensitive: false), '•••');
  b = b.replaceAll(RegExp(r'https?://•••', caseSensitive: false), '•••');
  if (contactHidden(b)) return '•••';
  return b;
}

/// What the writer is told when their text was masked before it went live.
String contactMaskedNote(bool ar) => ar
    ? 'أخفينا معلومات التواصل (•••): لا يمكن مشاركة أرقام الهاتف أو حسابات التواصل في درس.'
    : "Contact details were hidden (•••): phone numbers and contact accounts can't be shared on Dars.";
