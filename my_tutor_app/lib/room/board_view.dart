import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'board_doc.dart';

/// Batch 7 (13.2): the board tools.
enum BoardTool { pen, highlight, eraser, line, arrow, rect, ellipse, text, laser, hand }

ItemKind? itemKindFor(BoardTool t) => switch (t) {
      BoardTool.pen => ItemKind.pen,
      BoardTool.highlight => ItemKind.highlight,
      BoardTool.line => ItemKind.line,
      BoardTool.arrow => ItemKind.arrow,
      BoardTool.rect => ItemKind.rect,
      BoardTool.ellipse => ItemKind.ellipse,
      _ => null,
    };

/// The board colours (dark ink first; the highlighter uses them see-through).
const boardColors = <int>[0xFF111827, 0xFF0F766E, 0xFF2563EB, 0xFFDC2626, 0xFFF59E0B, 0xFF7C3AED, 0xFF16A34A];

/// Line widths: thin, medium, thick (page units).
const boardWidths = <double>[3, 6, 12];

/// A laser dot from either side, faded out after a second.
class LaserDot {
  LaserDot(this.at, this.atMs);
  final Offset at;
  final int atMs;
}

/// One page of the board: its paper, the pictures on it, everything drawn, and the laser. [background] is a
/// file page drawn under the writing (13.3). Zoom (pinch, or the hand tool) and the view's turn belong to
/// this device only: they are never sent.
class BoardPageView extends StatefulWidget {
  const BoardPageView({
    super.key,
    required this.doc,
    required this.page,
    required this.paper,
    required this.tool,
    required this.color,
    required this.width,
    required this.me,
    required this.onOps,
    required this.onTextAt,
    required this.imageUrl,
    this.background,
    this.laser = const [],
    this.onLaser,
    this.quarterTurns = 0,
    this.viewController,
  });

  final BoardDoc doc;
  final String page;
  final Paper paper;
  final BoardTool tool;
  final int color;
  final double width;
  final String me;

  /// Operations made here (already applied to [doc] by this widget; the room sends them).
  final void Function(List<Map<String, dynamic>> ops) onOps;

  /// The text tool was tapped at a page point.
  final void Function(Offset at) onTextAt;

  /// A signed URL for a picture's storage path (null while it is being fetched).
  final String? Function(String src) imageUrl;
  final Widget? background;
  final List<LaserDot> laser;
  final void Function(Offset at)? onLaser;
  final int quarterTurns;
  final TransformationController? viewController;

  @override
  State<BoardPageView> createState() => _BoardPageViewState();
}

class _BoardPageViewState extends State<BoardPageView> {
  String? _drawing; // id of the item I'm drawing
  final List<Offset> _pending = [];
  final Set<int> _pointers = {};
  int _n = 0;
  double _scale = 1;

  String _newId() => '${widget.me}-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_n++}';

  Offset _toPage(Offset local) => Offset(local.dx / _scale, local.dy / _scale);

  void _down(PointerDownEvent e) {
    _pointers.add(e.pointer);
    if (_pointers.length > 1) {
      _cancel(); // two fingers: zooming, not drawing
      return;
    }
    final at = _toPage(e.localPosition);
    switch (widget.tool) {
      case BoardTool.hand:
        return;
      case BoardTool.text:
        widget.onTextAt(at);
        return;
      case BoardTool.laser:
        widget.onLaser?.call(at);
        return;
      case BoardTool.eraser:
        _erase(at);
        return;
      default:
        final kind = itemKindFor(widget.tool);
        if (kind == null) return;
        final it = BoardItem(
          id: _newId(),
          by: widget.me,
          page: widget.page,
          kind: kind,
          color: kind == ItemKind.highlight ? (widget.color & 0x00FFFFFF) | 0x66000000 : widget.color,
          width: kind == ItemKind.highlight ? widget.width * 3 : widget.width,
          pts: [at],
        );
        final op = widget.doc.addOp(it);
        widget.doc.apply(op);
        _drawing = it.id;
        widget.onOps([op]);
        setState(() {});
    }
  }

  void _move(PointerMoveEvent e) {
    if (_pointers.length > 1) return;
    final at = _toPage(e.localPosition);
    if (widget.tool == BoardTool.laser) {
      widget.onLaser?.call(at);
      return;
    }
    if (widget.tool == BoardTool.eraser) {
      _erase(at);
      return;
    }
    final id = _drawing;
    if (id == null) return;
    final it = widget.doc.item(id);
    if (it == null) return;
    if (isShape(it.kind)) {
      _pending
        ..clear()
        ..add(at);
    } else {
      if (it.pts.isNotEmpty && (it.pts.last - at).distance < 1.5) return; // skip tiny moves
      _pending.add(at);
    }
    final op = widget.doc.ptsOp(id, List.of(_pending));
    widget.doc.apply(op);
    _pending.clear();
    widget.onOps([op]);
    setState(() {});
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    _drawing = null;
    _pending.clear();
  }

  void _cancel() {
    final id = _drawing;
    _drawing = null;
    _pending.clear();
    if (id != null) {
      final op = widget.doc.delOp([id]);
      widget.doc.apply(op);
      widget.onOps([op]);
      setState(() {});
    }
  }

  void _erase(Offset at) {
    final ids = widget.doc.hitTest(widget.page, at, radius: 10 / math.max(_scale, 0.2) + 6);
    if (ids.isEmpty) return;
    final op = widget.doc.delOp(ids);
    widget.doc.apply(op);
    widget.onOps([op]);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final drawing = widget.tool != BoardTool.hand;
    return RotatedBox(
      quarterTurns: widget.quarterTurns,
      child: LayoutBuilder(builder: (context, box) {
        final s = math.min(box.maxWidth / pageW, box.maxHeight / pageH);
        _scale = s.isFinite && s > 0 ? s : 1;
        final w = pageW * _scale, h = pageH * _scale;
        return InteractiveViewer(
          transformationController: widget.viewController,
          minScale: 1,
          maxScale: 6,
          panEnabled: !drawing,
          boundaryMargin: const EdgeInsets.all(40),
          child: Center(
            child: SizedBox(
              width: w,
              height: h,
              child: Listener(
                key: const Key('room-board-canvas'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _up,
                child: ClipRect(
                  child: Stack(fit: StackFit.expand, children: [
                    CustomPaint(painter: PaperPainter(widget.paper, widget.background == null)),
                    if (widget.background != null) widget.background!,
                    for (final it in widget.doc.itemsOn(widget.page).where((i) => i.kind == ItemKind.image && i.pts.length > 1))
                      _picture(it),
                    CustomPaint(painter: ItemsPainter(widget.doc.itemsOn(widget.page).toList(), _scale)),
                    CustomPaint(painter: LaserPainter(widget.laser, _scale)),
                  ]),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _picture(BoardItem it) {
    final r = it.bounds;
    final url = widget.imageUrl(it.src);
    return Positioned(
      left: r.left * _scale,
      top: r.top * _scale,
      width: r.width * _scale,
      height: r.height * _scale,
      child: url == null
          ? const ColoredBox(color: Color(0x11000000), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          : Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0x11000000), child: Icon(Icons.broken_image_outlined))),
    );
  }
}

/// The page's paper: plain, squared, lined, or squared with x / y axes.
class PaperPainter extends CustomPainter {
  PaperPainter(this.paper, this.white);
  final Paper paper;
  final bool white;

  @override
  void paint(Canvas canvas, Size size) {
    if (white) canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final unit = size.width / 40; // 40 squares across, the same on every screen
    final thin = Paint()
      ..color = const Color(0xFFDDE6F0)
      ..strokeWidth = 1;
    switch (paper) {
      case Paper.blank:
        return;
      case Paper.lined:
        for (double y = unit * 1.5; y < size.height; y += unit * 1.5) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), thin);
        }
        canvas.drawLine(Offset(unit * 3, 0), Offset(unit * 3, size.height), Paint()..color = const Color(0x55DC2626));
      case Paper.squared:
      case Paper.axes:
        for (double x = unit; x < size.width; x += unit) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), thin);
        }
        for (double y = unit; y < size.height; y += unit) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), thin);
        }
        if (paper == Paper.axes) {
          final axis = Paint()
            ..color = const Color(0xFF334155)
            ..strokeWidth = 1.6;
          final cx = (size.width / 2 / unit).round() * unit, cy = (size.height / 2 / unit).round() * unit;
          canvas.drawLine(Offset(0, cy), Offset(size.width, cy), axis);
          canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), axis);
          _arrow(canvas, Offset(size.width - 2, cy), 0, axis);
          _arrow(canvas, Offset(cx, 2), -math.pi / 2, axis);
          final tp = TextPainter(textDirection: TextDirection.ltr);
          for (var i = -19; i <= 19; i++) {
            if (i == 0 || i % 5 != 0) continue;
            tp.text = TextSpan(text: '$i', style: TextStyle(color: const Color(0xFF64748B), fontSize: unit * 0.55));
            tp.layout();
            tp.paint(canvas, Offset(cx + i * unit - tp.width / 2, cy + 3));
            if (cy - i * unit > 0 && cy - i * unit < size.height) tp.paint(canvas, Offset(cx + 4, cy - i * unit - tp.height / 2));
          }
          tp.text = TextSpan(text: 'x', style: TextStyle(color: const Color(0xFF334155), fontSize: unit * 0.8));
          tp.layout();
          tp.paint(canvas, Offset(size.width - tp.width - 4, cy - tp.height - 4));
          tp.text = TextSpan(text: 'y', style: TextStyle(color: const Color(0xFF334155), fontSize: unit * 0.8));
          tp.layout();
          tp.paint(canvas, Offset(cx + 6, 2));
        }
    }
  }

  @override
  bool shouldRepaint(covariant PaperPainter oldDelegate) => oldDelegate.paper != paper || oldDelegate.white != white;
}

void _arrow(Canvas canvas, Offset tip, double angle, Paint p, {double len = 12}) {
  final a1 = tip - Offset(math.cos(angle - 0.45), math.sin(angle - 0.45)) * len;
  final a2 = tip - Offset(math.cos(angle + 0.45), math.sin(angle + 0.45)) * len;
  canvas.drawPath(
      Path()
        ..moveTo(a1.dx, a1.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(a2.dx, a2.dy),
      p);
}

/// Strokes, shapes and texts (pictures are widgets under this layer).
class ItemsPainter extends CustomPainter {
  ItemsPainter(this.items, this.scale);
  final List<BoardItem> items;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    for (final it in items) {
      if (it.pts.isEmpty || it.kind == ItemKind.image) continue;
      final p = Paint()
        ..color = Color(it.color)
        ..strokeWidth = it.width * scale
        ..strokeCap = it.kind == ItemKind.highlight ? StrokeCap.square : StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final pts = [for (final o in it.pts) o * scale];
      switch (it.kind) {
        case ItemKind.pen:
        case ItemKind.highlight:
          if (pts.length == 1) {
            canvas.drawCircle(pts.first, it.width * scale / 2, Paint()..color = Color(it.color));
            continue;
          }
          final path = Path()..moveTo(pts.first.dx, pts.first.dy);
          for (var i = 1; i < pts.length; i++) {
            path.lineTo(pts[i].dx, pts[i].dy);
          }
          canvas.drawPath(path, p);
        case ItemKind.line:
        case ItemKind.arrow:
          if (pts.length < 2) continue;
          canvas.drawLine(pts.first, pts.last, p);
          if (it.kind == ItemKind.arrow) {
            final d = pts.last - pts.first;
            _arrow(canvas, pts.last, math.atan2(d.dy, d.dx), p, len: math.max(10, it.width * scale * 3));
          }
        case ItemKind.rect:
          if (pts.length < 2) continue;
          canvas.drawRect(Rect.fromPoints(pts.first, pts.last), p);
        case ItemKind.ellipse:
          if (pts.length < 2) continue;
          canvas.drawOval(Rect.fromPoints(pts.first, pts.last), p);
        case ItemKind.text:
          final tp = TextPainter(
            text: TextSpan(text: it.text, style: TextStyle(color: Color(it.color), fontSize: it.width * scale, height: 1.3)),
            textDirection: _dirOf(it.text),
          )..layout(maxWidth: math.max(40, size.width - pts.first.dx));
          tp.paint(canvas, pts.first);
        case ItemKind.image:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(covariant ItemsPainter oldDelegate) => true;
}

/// Arabic text reads right to left, the rest left to right.
TextDirection _dirOf(String s) => RegExp(r'[؀-ۿ]').hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

class LaserPainter extends CustomPainter {
  LaserPainter(this.dots, this.scale);
  final List<LaserDot> dots;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final d in dots) {
      final age = (now - d.atMs) / 1000;
      if (age > 1) continue;
      final a = (1 - age).clamp(0.0, 1.0);
      canvas.drawCircle(d.at * scale, 9, Paint()..color = Color.fromRGBO(239, 68, 68, 0.35 * a));
      canvas.drawCircle(d.at * scale, 4.5, Paint()..color = Color.fromRGBO(220, 38, 38, a));
    }
  }

  @override
  bool shouldRepaint(covariant LaserPainter oldDelegate) => true;
}
