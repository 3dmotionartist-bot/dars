import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../room/board_doc.dart';
import '../room/board_view.dart' show PaperPainter, ItemsPainter;

/// Batch 9 (14.3): a lesson's notes and board as one PDF file.
///
/// Every page is drawn by the app itself (the same painters as the room) and put into the PDF as a picture,
/// so Arabic, maths symbols and handwriting come out exactly as they looked in the lesson.

/// Where to cut the notes into pages: the first line of each page after the first (lines are never split).
List<int> pageBreaks(List<double> lineHeights, double pageHeight) {
  final breaks = <int>[];
  var used = 0.0;
  for (var i = 0; i < lineHeights.length; i++) {
    final h = lineHeights[i];
    if (used > 0 && used + h > pageHeight) {
      breaks.add(i);
      used = 0;
    }
    used += h;
  }
  return breaks;
}

/// "Dars lesson 12 notes and board.pdf" → a file name with safe characters.
String pdfFileName(int lessonNumber) => lessonNumber > 0 ? 'dars-lesson-$lessonNumber.pdf' : 'dars-lesson.pdf';

const _pw = 1600.0; // the width the pages are drawn at (pixels)

TextDirection _dirOf(String s) => RegExp(r'[؀-ۿ]').hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

Future<Uint8List> _png(void Function(Canvas c) paint, double w, double h) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w, h));
  paint(canvas);
  final img = await rec.endRecording().toImage(w.round(), h.round());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return data!.buffer.asUint8List();
}

void _caption(Canvas c, String text, double w) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: const TextStyle(color: Color(0xFF8D93A1), fontSize: 22)),
    textDirection: _dirOf(text),
  )..layout(maxWidth: w - 60);
  tp.paint(c, Offset(30, 18));
}

/// The board pages as pictures (only the board's own pages; drawings on a PDF file's pages stay in the room).
Future<List<Uint8List>> boardPictures(BoardDoc doc, {required String caption, Future<Uint8List?> Function(String stored)? bytesOf}) async {
  final out = <Uint8List>[];
  const scale = _pw / pageW;
  const h = pageH * scale;
  final cache = <String, ui.Image?>{};
  for (var i = 0; i < doc.pages.length; i++) {
    final page = doc.pages[i];
    final items = doc.itemsOn(page.id).toList();
    if (items.isEmpty && doc.pages.length > 1) continue; // an empty extra page is left out
    for (final it in items.where((x) => x.kind == ItemKind.image && x.src.isNotEmpty)) {
      if (cache.containsKey(it.src)) continue;
      ui.Image? img;
      try {
        final b = await bytesOf?.call(it.src);
        if (b != null) img = (await (await ui.instantiateImageCodec(b)).getNextFrame()).image;
      } catch (_) {}
      cache[it.src] = img;
    }
    out.add(await _png((c) {
      PaperPainter(page.paper, true).paint(c, Size(_pw, h));
      for (final it in items.where((x) => x.kind == ItemKind.image && x.pts.length > 1)) {
        final img = cache[it.src];
        final r = Rect.fromPoints(it.pts.first * scale, it.pts.last * scale);
        if (img == null) {
          c.drawRect(r, Paint()..color = const Color(0xFFE6E8EE));
        } else {
          c.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), r, Paint());
        }
      }
      ItemsPainter(items, scale).paint(c, Size(_pw, h));
      _caption(c, '$caption · ${i + 1}/${doc.pages.length}', _pw);
    }, _pw, h));
  }
  for (final img in cache.values) {
    img?.dispose();
  }
  return out;
}

/// The notes as A4 pages of pictures (Arabic and English, each line in its own direction).
Future<List<Uint8List>> notesPictures(String notes, {required String title}) async {
  if (notes.trim().isEmpty) return const [];
  const pad = 90.0;
  const pageH = _pw * 297 / 210;
  const style = TextStyle(color: Color(0xFF12203A), fontSize: 34, height: 1.55);
  final paragraphs = notes.split('\n');
  // each paragraph is laid out on its own (its own direction), then cut into lines for the page breaks
  final painters = <TextPainter>[];
  final heights = <double>[];
  final owner = <(int, double)>[]; // (painter, the line's top inside it)
  for (final p in paragraphs) {
    final tp = TextPainter(text: TextSpan(text: p.isEmpty ? ' ' : p, style: style), textDirection: _dirOf(p))..layout(maxWidth: _pw - 2 * pad);
    painters.add(tp);
    var top = 0.0;
    for (final m in tp.computeLineMetrics()) {
      heights.add(m.height);
      owner.add((painters.length - 1, top));
      top += m.height;
    }
  }
  const usable = pageH - 2 * pad - 60;
  final breaks = [0, ...pageBreaks(heights, usable), heights.length];
  final out = <Uint8List>[];
  for (var b = 0; b + 1 < breaks.length; b++) {
    final from = breaks[b], to = breaks[b + 1];
    out.add(await _png((c) {
      c.drawRect(Rect.fromLTWH(0, 0, _pw, pageH), Paint()..color = Colors.white);
      _caption(c, '$title · ${b + 1}/${breaks.length - 1}', _pw);
      var y = pad + 40;
      for (var i = from; i < to; i++) {
        final (pi, top) = owner[i];
        final tp = painters[pi];
        c.save();
        c.clipRect(Rect.fromLTWH(0, y, _pw, heights[i]));
        tp.paint(c, Offset(pad, y - top));
        c.restore();
        y += heights[i];
      }
    }, _pw, pageH));
  }
  for (final tp in painters) {
    tp.dispose();
  }
  return out;
}

/// One PDF: the notes pages (portrait), then the board pages (landscape).
Future<Uint8List> lessonPdf({required List<Uint8List> notesPages, required List<Uint8List> boardPages}) async {
  final doc = pw.Document(title: 'Dars lesson', author: 'Dars');
  for (final p in notesPages) {
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pw.MemoryImage(p), fit: pw.BoxFit.contain)));
  }
  for (final p in boardPages) {
    doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(18),
        build: (_) => pw.Center(child: pw.Image(pw.MemoryImage(p), fit: pw.BoxFit.contain))));
  }
  return doc.save();
}
