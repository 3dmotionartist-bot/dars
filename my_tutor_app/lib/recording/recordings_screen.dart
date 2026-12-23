import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../data/backend.dart';
import '../l10n.dart';
import '../room/board_doc.dart';
import '../room/board_view.dart' show PaperPainter, ItemsPainter;
import '../services/platform_caps.dart';
import 'recording_backend.dart';
import 'recording_logic.dart';

/// Feature 7 (21 Dec 2026): the lesson recordings I may play (mine, or my linked children's), newest first.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key, this.lessonId});
  final String? lessonId;

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final r = await Backend.I.myRecordings(lessonId: widget.lessonId);
      if (mounted) {
        setState(() {
          _rows = r;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = Backend.errorText(e));
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ar = context.isAr;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ar ? 'حذف التسجيل؟' : 'Delete this recording?'),
        content: Text(ar
            ? 'يُحذف التسجيل للجميع (الطالب ووليّ الأمر والمعلّم) ولا يمكن استعادته.'
            : 'The recording is deleted for everyone (student, parent and tutor) and can\'t be brought back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(
            key: const Key('rec-delete-yes'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ar ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await Backend.I.deleteRecording('${r['id']}');
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Backend.errorText(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'تسجيلات الدروس' : 'Lesson recordings')),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : rows == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: rows.isEmpty
                      ? ListView(children: [
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              ar
                                  ? 'لا تسجيلات بعد. يُسجَّل الدرس (لوح وصوت) فقط عندما يوافق المعلّم والطالب في الغرفة.'
                                  : 'No recordings yet. A lesson is recorded (board and voice) only when the tutor and the student agree in the room.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ])
                      : ListView.separated(
                          itemCount: rows.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final r = rows[i];
                            final started = DateTime.tryParse('${r['started_at'] ?? ''}')?.toLocal();
                            final expires = DateTime.tryParse('${r['expires_at'] ?? ''}')?.toLocal();
                            final on = r['status'] == 'recording';
                            final other = r['i_am'] == 'tutor' ? '${r['student_name'] ?? ''}' : '${r['tutor_name'] ?? ''}';
                            return ListTile(
                              key: Key('rec-row-$i'),
                              leading: Icon(on ? Icons.fiber_manual_record_rounded : Icons.play_circle_fill_rounded,
                                  color: on ? const Color(0xFFDC2626) : Theme.of(context).colorScheme.primary, size: 36),
                              title: Text('${ar ? 'درس' : 'Lesson'} #${r['lesson_number'] ?? ''} · $other'),
                              subtitle: Text([
                                if (started != null) _date(started, ar),
                                clockText(((r['duration_s'] as num?)?.toInt() ?? 0) * 1000),
                                if (on) (ar ? 'يُسجَّل الآن' : 'recording now'),
                                if (expires != null && !on) (ar ? 'يُحذف ${_day(expires)}' : 'deleted on ${_day(expires)}'),
                              ].join(' · ')),
                              onTap: on
                                  ? null
                                  : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordingPlayerScreen(recording: r))),
                              trailing: IconButton(
                                key: Key('rec-delete-$i'),
                                tooltip: ar ? 'حذف' : 'Delete',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => _delete(r),
                              ),
                            );
                          },
                        ),
                ),
    );
  }
}

String _day(DateTime d) => '${d.year}/${d.month}/${d.day}';
String _date(DateTime d, bool ar) => '${_day(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// The player: the board as it was, moving with the voices of the tutor and the student.
class RecordingPlayerScreen extends StatefulWidget {
  const RecordingPlayerScreen({super.key, required this.recording});
  final Map<String, dynamic> recording;

  @override
  State<RecordingPlayerScreen> createState() => _RecordingPlayerScreenState();
}

class _RecordingPlayerScreenState extends State<RecordingPlayerScreen> {
  List<RecPiece> _voices = const [];
  BoardReplay? _board;
  int _length = 0;
  int _pos = 0;
  bool _playing = false;
  double _speed = 1;
  String? _error;
  bool _loading = true;
  Timer? _tick;
  int _lastTick = 0;
  final Map<String, VideoPlayerController> _players = {};
  final Set<String> _opening = {};
  // Test round 1 (Z.14, 23 Dec): photos on the board, by their stored path (signed links, fetched once)
  final Map<String, String> _imageUrls = {};
  final Set<String> _imageFetching = {};

  String? _imageUrl(String stored) {
    final have = _imageUrls[stored];
    if (have != null || stored.isEmpty || _imageFetching.contains(stored)) return have;
    _imageFetching.add(stored);
    Backend.I.fileUrl(stored).then((u) {
      if (u.isEmpty) return;
      _imageUrls[stored] = u;
      if (mounted) setState(() {});
    }).catchError((_) {});
    return null;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final (pieces, serverMs) = await Backend.I.recordingPieces('${widget.recording['id']}');
      _voices = voicesToPlay(pieces);
      final logs = <(RecPiece, BoardLog)>[];
      for (final b in boardsToPlay(pieces)) {
        try {
          final log = BoardLog.decode(utf8.decode(await Backend.I.recordingPieceBytes(b.path)));
          if (log != null) logs.add((b, log));
        } catch (_) {/* a board piece that can't be read: the voices still play */}
      }
      _board = BoardReplay(logs)..seek(0);
      _length = recordingLengthMs(pieces, serverMs: serverMs);
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = Backend.errorText(e);
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    for (final c in _players.values) {
      unawaited(c.dispose());
    }
    super.dispose();
  }

  void _play() {
    if (_pos >= _length) _pos = 0;
    setState(() => _playing = true);
    _lastTick = DateTime.now().millisecondsSinceEpoch;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 150), (_) => _onTick());
    _sync(force: true);
  }

  void _pause() {
    _tick?.cancel();
    setState(() => _playing = false);
    for (final c in _players.values) {
      unawaited(c.pause());
    }
  }

  void _seek(int ms) {
    _pos = ms.clamp(0, _length);
    _board?.seek(_pos);
    _sync(force: true);
    setState(() {});
  }

  void _onTick() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _pos += ((now - _lastTick) * _speed).round();
    _lastTick = now;
    if (_pos >= _length) {
      _pos = _length;
      _pause();
    }
    _board?.seek(_pos);
    _sync();
    if (mounted) setState(() {});
  }

  /// Plays the voice pieces of this moment at the right place; opens the next ones a little early.
  void _sync({bool force = false}) {
    final now = {for (final (p, at) in playingAt(_voices, _pos)) p.path: (p, at)};
    for (final p in _voices) {
      final soon = p.offsetMs - _pos < 8000 && p.endMs > _pos;
      if ((now.containsKey(p.path) || soon) && !_players.containsKey(p.path)) unawaited(_open(p));
    }
    for (final e in _players.entries.toList()) {
      final c = e.value;
      final hit = now[e.key];
      if (hit == null) {
        if (c.value.isPlaying) unawaited(c.pause());
        final p = _voices.firstWhere((v) => v.path == e.key);
        if (p.endMs < _pos - 5000 || p.offsetMs > _pos + 30000) {
          _players.remove(e.key);
          unawaited(c.dispose());
        }
        continue;
      }
      if (!c.value.isInitialized) continue;
      final at = hit.$2;
      if (force || needsResync(at, c.value.position.inMilliseconds)) unawaited(c.seekTo(Duration(milliseconds: at)));
      if (c.value.playbackSpeed != _speed) unawaited(c.setPlaybackSpeed(_speed));
      if (_playing && !c.value.isPlaying) unawaited(c.play());
      if (!_playing && c.value.isPlaying) unawaited(c.pause());
    }
  }

  Future<void> _open(RecPiece p) async {
    if (_opening.contains(p.path)) return;
    _opening.add(p.path);
    try {
      final url = await Backend.I.recordingPieceUrl(p.path);
      final c = VideoPlayerController.networkUrl(Uri.parse(url));
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      _players[p.path] = c;
      _sync(force: true);
    } catch (_) {
      // this piece can't play here; the rest go on
    } finally {
      _opening.remove(p.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final b = _board;
    return Scaffold(
      appBar: AppBar(title: Text('${ar ? 'تسجيل الدرس' : 'Lesson recording'} #${widget.recording['lesson_number'] ?? ''}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : Column(children: [
                  if (Caps.desktop)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFFFF7E6),
                      padding: const EdgeInsets.all(10),
                      child: Text(ar ? 'الصوت لا يعمل في تطبيق ويندوز بعد؛ شغّل التسجيل من الهاتف أو تطبيق الويب.' : 'Sound doesn\'t play in the Windows app yet; play the recording on the phone or the web app.'),
                    ),
                  Expanded(
                    child: Center(
                      child: b == null || b.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(ar ? 'لا لوح في هذا التسجيل، الصوت فقط.' : 'No board in this recording, voice only.', textAlign: TextAlign.center),
                            )
                          : Padding(padding: const EdgeInsets.all(8), child: _boardView(b, ar)),
                    ),
                  ),
                  _controls(ar),
                ]),
    );
  }

  Widget _boardView(BoardReplay b, bool ar) {
    final pageId = b.page;
    final isFile = pageId.startsWith('f:');
    final paper = isFile ? Paper.blank : b.doc.pages.firstWhere((p) => p.id == pageId, orElse: () => b.doc.pages.first).paper;
    final items = b.doc.itemsOn(pageId).toList();
    return AspectRatio(
      aspectRatio: pageW / pageH,
      child: LayoutBuilder(builder: (context, box) {
        final scale = box.maxWidth / pageW;
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(key: const Key('rec-board'), painter: PaperPainter(paper, true))),
            // Z.14: the photos (the painter below draws the writing only, as in the room)
            for (final it in replayImages(items)) _picture(it, scale),
            Positioned.fill(child: CustomPaint(painter: ItemsPainter(items, scale))),
            if (isFile)
              PositionedDirectional(
                top: 6,
                start: 8,
                child: Text(ar ? 'صفحة من ملف (الكتابة فقط، بلا الملف)' : 'A file\'s page (the writing only, without the file)',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              ),
          ]),
        );
      }),
    );
  }

  Widget _picture(BoardItem it, double scale) {
    final r = it.bounds;
    final url = _imageUrl(it.src);
    return Positioned(
      key: ValueKey('rec-image-${it.id}'),
      left: r.left * scale,
      top: r.top * scale,
      width: r.width * scale,
      height: r.height * scale,
      child: url == null
          ? const ColoredBox(color: Color(0x11000000), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          : Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0x11000000), child: Icon(Icons.broken_image_outlined))),
    );
  }

  Widget _controls(bool ar) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Row(children: [
            IconButton.filled(
              key: const Key('rec-play'),
              iconSize: 30,
              onPressed: _length <= 0 ? null : (_playing ? _pause : _play),
              icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            Expanded(
              child: Slider(
                key: const Key('rec-seek'),
                value: _length <= 0 ? 0 : _pos.clamp(0, _length).toDouble(),
                max: _length <= 0 ? 1 : _length.toDouble(),
                onChanged: _length <= 0 ? null : (v) => _seek(v.round()),
              ),
            ),
            Text('${clockText(_pos)} / ${clockText(_length)}', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            TextButton(
              key: const Key('rec-speed'),
              onPressed: () {
                setState(() => _speed = _speed == 1 ? 1.5 : (_speed == 1.5 ? 2 : 1));
                _sync(force: true);
              },
              child: Text('${_speed == 1 ? '1' : _speed}×'),
            ),
          ]),
        ),
      );
}
