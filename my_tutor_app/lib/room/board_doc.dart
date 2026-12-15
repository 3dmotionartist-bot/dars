import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../services/board_sync.dart' show boardChunkBytes, clearCountAfter, nextClearCount;

/// Batch 7 (13.2, 13.3): the lesson room's board, "version 2".
///
/// Every thing on the board is an item with an id, the page it sits on, its kind and its author. Both sides
/// keep the same list by sending small operations ("ops") to each other: add an item, add points to a stroke
/// that is being drawn, delete an item (eraser and undo), clear a page, change the pages. Pages have a fixed
/// shape of [pageW] × [pageH] units, so a drawing looks the same on a phone and on a laptop (the old call
/// board used 0..1 of each screen's own width and height, which stretched drawings between devices).
///
/// Pages of a file (13.3) are board pages too: their id is `f:<file id>:<page number>`, and what is written
/// on them is kept like any other item.
///
/// This file has no Flutter widgets, so all of it is tested in test/batch7_test.dart.
const double pageW = 1000;
const double pageH = 750;

/// Batch 7 (owner question 5, chosen for now): at most 20 board pages a lesson (file pages not counted).
const int maxBoardPages = 20;

/// The paper of a board page.
enum Paper { blank, squared, lined, axes }

Paper paperOf(Object? v) => Paper.values.firstWhere((p) => p.name == '$v', orElse: () => Paper.blank);

/// What an item is.
enum ItemKind { pen, highlight, line, arrow, rect, ellipse, text, image }

ItemKind? kindOf(Object? v) {
  for (final k in ItemKind.values) {
    if (k.name == '$v') return k;
  }
  return null; // an item kind from a newer app: skipped, never a crash
}

/// Kinds drawn from two corner points (the first and the last point).
bool isShape(ItemKind k) => k == ItemKind.line || k == ItemKind.arrow || k == ItemKind.rect || k == ItemKind.ellipse || k == ItemKind.image;

class BoardItem {
  BoardItem({
    required this.id,
    required this.by,
    required this.page,
    required this.kind,
    this.color = 0xFF0F766E,
    this.width = 4,
    List<Offset>? pts,
    this.text = '',
    this.src = '',
  }) : pts = pts ?? [];

  final String id;

  /// Who drew it: the room id of that person's app (not the account id).
  final String by;
  final String page;
  final ItemKind kind;
  final int color;
  final double width;

  /// Page units (0..[pageW], 0..[pageH]). A text has one point (its top-left corner); a shape or a picture
  /// has two (opposite corners).
  final List<Offset> pts;
  final String text;

  /// A picture's storage path (lesson files bucket).
  final String src;

  Rect get bounds {
    if (pts.isEmpty) return Rect.zero;
    var l = pts.first.dx, t = pts.first.dy, r = l, b = t;
    for (final p in pts) {
      l = math.min(l, p.dx);
      t = math.min(t, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    if (kind == ItemKind.text) {
      final lines = text.split('\n');
      final longest = lines.fold<int>(0, (m, s) => math.max(m, s.runeCount));
      r = l + math.max(20, longest * width * 0.62);
      b = t + lines.length * width * 1.35;
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'by': by,
        'pg': page,
        'k': kind.name,
        'c': color,
        'w': _r(width),
        if (pts.isNotEmpty) 'p': [for (final o in pts) [_r(o.dx), _r(o.dy)]],
        if (text.isNotEmpty) 't': text,
        if (src.isNotEmpty) 's': src,
      };

  /// Null for anything this app cannot draw (an unknown kind from a newer app, or a broken message).
  static BoardItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = kindOf(j['k']);
    final id = '${j['id'] ?? ''}';
    if (kind == null || id.isEmpty) return null;
    return BoardItem(
      id: id,
      by: '${j['by'] ?? ''}',
      page: '${j['pg'] ?? ''}',
      kind: kind,
      color: _int(j['c'], 0xFF0F766E),
      width: _num(j['w'], 4).clamp(0.5, 120).toDouble(),
      pts: readPoints(j['p']),
      text: '${j['t'] ?? ''}',
      src: '${j['s'] ?? ''}',
    );
  }
}

extension on String {
  int get runeCount => runes.length;
}

double _r(double v) => (v * 10).roundToDouble() / 10;
int _int(Object? v, int d) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? d;
double _num(Object? v, double d) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? d;

/// Points from a message, kept inside the page; anything that is not a pair of numbers is skipped.
List<Offset> readPoints(Object? raw) {
  final out = <Offset>[];
  if (raw is! List) return out;
  for (final p in raw) {
    if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
      out.add(Offset((p[0] as num).toDouble().clamp(-pageW, 2 * pageW).toDouble(), (p[1] as num).toDouble().clamp(-pageH, 2 * pageH).toDouble()));
    }
  }
  return out;
}

class BoardPage {
  BoardPage(this.id, this.paper);
  final String id;
  Paper paper;
  Map<String, dynamic> toJson() => {'id': id, 'paper': paper.name};
}

/// The whole board of one lesson room.
class BoardDoc {
  BoardDoc() {
    pages.add(BoardPage('p1', Paper.blank));
  }

  final List<BoardPage> pages = [];
  final Map<String, BoardItem> _items = {};

  /// The order items were added in (drawing order).
  final List<String> _order = [];

  /// How many times each page was cleared (a counter, not a clock: see board_sync.dart).
  final Map<String, int> clears = {};

  /// The page list's version: the higher one wins, so both sides end with the same pages.
  int pagesVersion = 0;
  String pagesBy = '';

  Iterable<BoardItem> itemsOn(String page) => _order.map((id) => _items[id]).whereType<BoardItem>().where((i) => i.page == page);
  BoardItem? item(String id) => _items[id];
  int get itemCount => _items.length;
  bool hasPage(String id) => pages.any((p) => p.id == id) || id.startsWith('f:');
  int get boardPageCount => pages.length;

  /// Applies one operation from either side. Returns whether anything changed. Unknown operations and
  /// broken messages are ignored, so a newer app can add operations without crashing this one.
  bool apply(Map<String, dynamic> op) {
    switch (op['o']) {
      case 'add':
        final it = BoardItem.fromJson(op['it']);
        if (it == null) return false;
        if (!_items.containsKey(it.id)) _order.add(it.id);
        _items[it.id] = it;
        return true;
      case 'pts':
        final it = _items['${op['id']}'];
        if (it == null) return false;
        final pts = readPoints(op['pts']);
        if (pts.isEmpty) return false;
        if (isShape(it.kind)) {
          // a shape being dragged: its second corner moves
          if (it.pts.length > 1) it.pts.removeRange(1, it.pts.length);
          it.pts.add(pts.last);
        } else {
          it.pts.addAll(pts);
        }
        return true;
      case 'del':
        final ids = op['ids'] is List ? [for (final x in op['ids'] as List) '$x'] : ['${op['id']}'];
        var changed = false;
        for (final id in ids) {
          if (_items.remove(id) != null) {
            _order.remove(id);
            changed = true;
          }
        }
        return changed;
      case 'clear':
        final page = '${op['pg'] ?? ''}';
        final n = (op['n'] as num?)?.toInt();
        // the same clear heard twice (or an older one heard late) does not wipe what was drawn after it
        if (n != null && n <= (clears[page] ?? 0)) return false;
        clears[page] = clearCountAfter(clears[page] ?? 0, n);
        final gone = _items.values.where((i) => i.page == page).map((i) => i.id).toList();
        for (final id in gone) {
          _items.remove(id);
          _order.remove(id);
        }
        return gone.isNotEmpty;
      case 'pages':
        final v = _int(op['v'], 0);
        final by = '${op['by'] ?? ''}';
        if (v < pagesVersion || (v == pagesVersion && by.compareTo(pagesBy) <= 0)) return false;
        final list = <BoardPage>[];
        for (final p in (op['list'] is List ? op['list'] as List : const [])) {
          if (p is Map && '${p['id'] ?? ''}'.isNotEmpty) list.add(BoardPage('${p['id']}', paperOf(p['paper'])));
        }
        if (list.isEmpty) return false;
        pages
          ..clear()
          ..addAll(list.take(maxBoardPages));
        pagesVersion = v;
        pagesBy = by;
        return true;
    }
    return false;
  }

  // ---- making operations (the caller applies them locally and sends them) ----

  Map<String, dynamic> addOp(BoardItem it) => {'o': 'add', 'it': it.toJson()};
  Map<String, dynamic> ptsOp(String id, List<Offset> pts) => {'o': 'pts', 'id': id, 'pts': [for (final o in pts) [_r(o.dx), _r(o.dy)]]};
  Map<String, dynamic> delOp(List<String> ids) => {'o': 'del', 'ids': ids};
  Map<String, dynamic> clearOp(String page) => {'o': 'clear', 'pg': page, 'n': nextClearCount(clears[page] ?? 0)};

  /// A new page list (add a page, change a page's paper), from [me].
  Map<String, dynamic>? pagesOp(List<BoardPage> list, String me) {
    if (list.isEmpty || list.length > maxBoardPages) return null;
    return {'o': 'pages', 'v': pagesVersion + 1, 'by': me, 'list': [for (final p in list) p.toJson()]};
  }

  /// The id for a new page (not used by any page yet).
  String newPageId(String me) {
    var n = pages.length + 1;
    while (pages.any((p) => p.id == 'p$n-$me' || p.id == 'p$n')) {
      n++;
    }
    return 'p$n-$me';
  }

  /// My last item that is still on the board (undo removes it on both sides).
  String? lastOf(String me) {
    for (final id in _order.reversed) {
      if (_items[id]?.by == me) return id;
    }
    return null;
  }

  /// Items under the eraser at [at] (page units) on [page].
  List<String> hitTest(String page, Offset at, {double radius = 14}) {
    final out = <String>[];
    for (final it in itemsOn(page)) {
      if (_hits(it, at, radius)) out.add(it.id);
    }
    return out;
  }

  static bool _hits(BoardItem it, Offset at, double radius) {
    if (it.pts.isEmpty) return false;
    final reach = radius + it.width / 2;
    switch (it.kind) {
      case ItemKind.pen:
      case ItemKind.highlight:
        if (it.pts.length == 1) return (it.pts.first - at).distance <= reach;
        for (var i = 1; i < it.pts.length; i++) {
          if (distanceToSegment(at, it.pts[i - 1], it.pts[i]) <= reach) return true;
        }
        return false;
      case ItemKind.line:
      case ItemKind.arrow:
        return it.pts.length > 1 ? distanceToSegment(at, it.pts.first, it.pts.last) <= reach : (it.pts.first - at).distance <= reach;
      case ItemKind.rect:
      case ItemKind.ellipse:
      case ItemKind.text:
      case ItemKind.image:
        return it.bounds.inflate(radius).contains(at);
    }
  }

  /// Everything on the board as operations, for a person who joins late (sent in chunks: [snapshotChunks]).
  List<Map<String, dynamic>> snapshot() => [
        {'o': 'pages', 'v': pagesVersion, 'by': pagesBy, 'list': [for (final p in pages) p.toJson()]},
        for (final id in _order)
          if (_items[id] != null) addOp(_items[id]!),
      ];
}

double distanceToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - Offset(a.dx + ab.dx * t, a.dy + ab.dy * t)).distance;
}

/// Splits operations into groups whose JSON stays under [maxBytes] (the same limit as the call board's
/// chunks, so a message never grows too big for the realtime server). One operation bigger than the limit
/// (a very long stroke) is split into an "add" with the first points and "pts" operations with the rest.
List<List<Map<String, dynamic>>> opChunks(List<Map<String, dynamic>> ops, {int maxBytes = boardChunkBytes}) {
  final pieces = <Map<String, dynamic>>[];
  for (final op in ops) {
    final n = utf8.encode(jsonEncode(op)).length;
    if (n <= maxBytes - 40 || op['o'] != 'add') {
      pieces.add(op);
      continue;
    }
    final it = Map<String, dynamic>.from(op['it'] as Map);
    final pts = List<dynamic>.from((it['p'] as List?) ?? const []);
    const step = 200;
    it['p'] = pts.take(step).toList();
    pieces.add({'o': 'add', 'it': it});
    for (var i = step; i < pts.length; i += step) {
      pieces.add({'o': 'pts', 'id': it['id'], 'pts': pts.sublist(i, math.min(i + step, pts.length))});
    }
  }
  final chunks = <List<Map<String, dynamic>>>[];
  var current = <Map<String, dynamic>>[];
  var size = 40;
  for (final p in pieces) {
    final n = utf8.encode(jsonEncode(p)).length + 1;
    if (current.isNotEmpty && size + n > maxBytes) {
      chunks.add(current);
      current = [];
      size = 40;
    }
    current.add(p);
    size += n;
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}

/// A file page's board page id.
String filePage(String fileId, int page) => 'f:$fileId:$page';
