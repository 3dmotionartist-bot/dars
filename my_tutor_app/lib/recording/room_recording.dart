import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/backend.dart';
import '../l10n.dart';
import 'recording_backend.dart';
import 'recording_logic.dart';
import 'upload_queue.dart';
import 'voice_device.dart';

/// Feature 7 (21 Dec 2026): lesson recording in the room (board and voice only).
///
/// Both people agree in the room (and the parent of a 13-17 student beforehand, in Family). Either side starts or
/// stops it; the other side's app follows through a room message ({'o': 'rec', ...}). Each device records its own
/// voice and keeps a log of the board's changes, in pieces of 5 minutes that go up as they finish. If the other
/// side's device can't record (the Windows app says so with {'o': 'rec-cap', 'own': false}), this device also
/// records the voice it hears.
class RoomRecorder extends ChangeNotifier {
  RoomRecorder({
    required this.lessonId,
    required this.iAmTutor,
    required this.send,
    required this.board,
    required this.streams,
    required this.micOn,
    this.live = true,
    RecordingUploads? uploads,
    RecordingApi? api,
    VoiceApi? voice,
    int Function()? now,
  })  : _uploads = uploads ?? RecordingUploads.I,
        _api = api ?? RecordingApi(),
        _voice = voice ?? VoiceApi(),
        _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String lessonId;
  final bool iAmTutor;
  final bool live;

  /// Sends room operations to the other side.
  final void Function(List<Map<String, dynamic>> ops) send;

  /// The board now: its operations and the page shown.
  final (List<Map<String, dynamic>>, String) Function() board;

  /// The call's streams (my sound, the other person's); used by the web.
  final (Object?, Object?) Function() streams;

  /// Whether my microphone is on in the call.
  final bool? Function() micOn;

  final RecordingUploads _uploads;
  final RecordingApi _api;
  final VoiceApi _voice;
  final int Function() _now;

  RecState state = RecState.off();
  bool busy = false;
  bool peerCantRecord = false;

  /// The other side asked me to agree (the student sees a question).
  final ValueNotifier<int> asked = ValueNotifier(0);

  // the recording this device takes part in
  String? _recId;
  DateTime? _recStart;
  int _seq = 0;
  int _pieceStart = 0;
  BoardLog? _log;
  bool _ownOn = false, _peerOn = false;
  Timer? _rotate;
  Timer? _mute;
  bool? _muted;
  bool _closed = false;

  bool get enabled => state.enabled && state.reason != 'group';
  bool get recording => _recId != null;
  int get recordingMs => _recStart == null ? 0 : _now() + state.skewMs - _recStart!.millisecondsSinceEpoch;
  bool get ownVoiceOn => _ownOn;

  Future<void> init() async {
    if (!live || lessonId.isEmpty) return;
    unawaited(_uploads.resume());
    try {
      state = await _api.state(lessonId);
    } catch (_) {
      return;
    }
    if (!enabled) {
      notifyListeners();
      return;
    }
    if (!_voice.canRecord) send([{'o': 'rec-cap', 'own': false}]);
    // a recording already on (I came back to the room): take part again
    if (state.activeId != null && state.myOk) await _join(state.activeId!, state.activeStartedAt ?? DateTime.now());
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!live || _closed) return;
    try {
      state = await _api.state(lessonId);
    } catch (_) {
      return;
    }
    if (state.activeId == null && recording) await _leave();
    if (state.activeId != null && !recording && state.myOk) await _join(state.activeId!, state.activeStartedAt ?? DateTime.now());
    notifyListeners();
  }

  /// My yes (or taking it back) for this lesson. Returns the error text, or null.
  Future<String?> agree(bool yes) async {
    busy = true;
    notifyListeners();
    try {
      state = await _api.consent(lessonId, yes);
      send([{'o': 'rec-state'}]);
      if (!yes && recording) await _leave(tellOther: true);
      return null;
    } catch (e) {
      return Backend.errorText(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// The tutor asks the student to agree.
  void ask() => send([{'o': 'rec-ask'}]);

  Future<String?> start() async {
    if (recording) return null;
    busy = true;
    notifyListeners();
    try {
      final (id, at) = await _api.start(lessonId);
      state = await _api.state(lessonId);
      send([{'o': 'rec', 'on': true, 'id': id}]);
      await _join(id, at);
      return null;
    } catch (e) {
      return Backend.errorText(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String?> stop() async {
    final id = _recId;
    if (id == null) return null;
    busy = true;
    notifyListeners();
    try {
      await _api.stop(id);
    } catch (_) {/* the server stops it by itself after the lesson; the pieces still go up */}
    send([{'o': 'rec', 'on': false, 'id': id}]);
    await _leave();
    try {
      state = await _api.state(lessonId);
    } catch (_) {}
    busy = false;
    notifyListeners();
    return null;
  }

  /// A room operation from the other side.
  void onOp(Map<String, dynamic> op) {
    if (!live || _closed) return;
    switch ('${op['o']}') {
      case 'rec':
        unawaited(refresh());
      case 'rec-state':
        unawaited(refresh());
      case 'rec-ask':
        if (!iAmTutor) asked.value++;
      case 'rec-cap':
        final cant = op['own'] == false;
        if (cant != peerCantRecord) {
          peerCantRecord = cant;
          if (recording && cant && !_peerOn) unawaited(_startPeer());
        }
    }
  }

  /// The other person opened the room (or came back): tell them what they need to know.
  void peerJoined() {
    if (!live || _closed || !enabled) return;
    if (!_voice.canRecord) send([{'o': 'rec-cap', 'own': false}]);
    final id = _recId;
    if (id != null) send([{'o': 'rec', 'on': true, 'id': id}]);
  }

  /// A board change seen in the room (mine or the other side's).
  void onBoardOp(Map<String, dynamic> op) {
    final log = _log;
    if (log == null) return;
    log.add(_now() - _pieceStart, op);
  }

  Future<void> _join(String id, DateTime at) async {
    if (_recId == id) return;
    if (_recId != null) await _leave();
    _recId = id;
    _recStart = at;
    _seq = 0;
    await _beginPiece();
    _rotate = Timer.periodic(recordingPieceLength, (_) => unawaited(_nextPiece()));
    _mute = Timer.periodic(const Duration(milliseconds: 700), (_) => _checkMute());
    notifyListeners();
  }

  Future<void> _leave({bool tellOther = false}) async {
    final id = _recId;
    _rotate?.cancel();
    _mute?.cancel();
    _rotate = null;
    _mute = null;
    if (id == null) return;
    await _endPiece();
    _recId = null;
    _recStart = null;
    if (tellOther) send([{'o': 'rec', 'on': false, 'id': id}]);
    notifyListeners();
  }

  Future<void> _nextPiece() async {
    if (_recId == null) return;
    await _endPiece();
    _seq++;
    if (_recId != null) await _beginPiece();
  }

  String _name(String kind) => '${_recId!}-${_seq.toString().padLeft(3, '0')}-$kind';

  Future<void> _beginPiece() async {
    _pieceStart = _now();
    final (ops, page) = board();
    _log = BoardLog(ops, page: page);
    final (mine, _) = streams();
    _ownOn = await _voice.start('mic', name: _name('voice'), localStream: mine) == 'ok';
    _muted = null;
    _checkMute();
    if (peerCantRecord) await _startPeer();
  }

  Future<void> _startPeer() async {
    if (_recId == null) return;
    final (_, theirs) = streams();
    _peerOn = await _voice.start('peer', name: _name('peer_voice'), remoteStream: theirs) == 'ok';
  }

  void _checkMute() {
    final on = micOn();
    final muted = on == false;
    if (muted == _muted) return;
    _muted = muted;
    unawaited(_voice.setMuted(muted));
  }

  Future<void> _endPiece() async {
    final id = _recId, start = _recStart, me = _api.uid;
    if (id == null || start == null || me == null) return;
    final began = _pieceStart, seq = _seq, ended = _now();
    final offset = pieceOffsetMs(localStartMs: began, skewMs: state.skewMs, recordingStart: start);
    final log = _log;
    _log = null;
    if (_ownOn) {
      _ownOn = false;
      final v = await _voice.stop('mic');
      if (v != null) await _queue(id, me, 'voice', seq, v, offset);
    }
    if (_peerOn) {
      _peerOn = false;
      final v = await _voice.stop('peer');
      if (v != null) await _queue(id, me, 'peer_voice', seq, v, offset);
    }
    if (log != null && (log.ops.isNotEmpty || log.snapshot.any((o) => o['o'] == 'add'))) {
      final text = log.encode();
      final file = await _voice.saveText('$id-${seq.toString().padLeft(3, '0')}-board', text);
      await _uploads.add(
        PendingPiece(
          recordingId: id, userId: me, kind: 'board', seq: seq, ext: 'json', offsetMs: offset,
          durationMs: ended - began, file: file, createdAtMs: ended,
        ),
        bytes: file.isEmpty ? Uint8List.fromList(utf8.encode(text)) : null,
      );
    }
  }

  Future<void> _queue(String id, String me, String kind, int seq, VoicePiece v, int offset) => _uploads.add(
        PendingPiece(
          recordingId: id, userId: me, kind: kind, seq: seq, ext: v.ext, offsetMs: offset, durationMs: v.ms,
          file: v.file, createdAtMs: _now(),
        ),
        bytes: v.file.isEmpty ? v.bytes : null,
      );

  /// The room is closing: the open pieces are finished and go up (the recording itself goes on if the other
  /// person is still there; the server stops it after the lesson).
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _leave();
    asked.dispose();
  }
}

/// The server, as the recorder uses it (tests give a fake).
class RecordingApi {
  String? get uid => Backend.I.uid;
  Future<RecState> state(String lesson) => Backend.I.recordingState(lesson);
  Future<RecState> consent(String lesson, bool yes) => Backend.I.setRecordingConsent(lesson, yes);
  Future<(String, DateTime)> start(String lesson) => Backend.I.startRecording(lesson);
  Future<void> stop(String id) => Backend.I.stopRecording(id);
}

/// The device's voice recorder, as the recorder uses it (tests give a fake).
class VoiceApi {
  bool get canRecord => VoiceDevice.canRecord;
  Future<String> start(String kind, {required String name, Object? localStream, Object? remoteStream}) =>
      VoiceDevice.start(kind, name: name, localStream: localStream, remoteStream: remoteStream);
  Future<VoicePiece?> stop(String kind) => VoiceDevice.stop(kind);
  Future<void> setMuted(bool muted) => VoiceDevice.setMuted(muted);
  Future<String> saveText(String name, String text) => VoiceDevice.saveText(name, text);
}

// ───────────────────────────────────────────────────────────── in the room

/// The room's recording chip: "Record" (when the lesson can be recorded) or a red "● Recording 12:03" both sides
/// see. A tap opens the recording sheet.
class RecordChip extends StatelessWidget {
  const RecordChip({super.key, required this.rec, required this.onTap});
  final RoomRecorder rec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return ListenableBuilder(
      listenable: rec,
      builder: (context, _) {
        if (!rec.enabled && !rec.recording) return const SizedBox.shrink();
        final on = rec.recording;
        return Padding(
          padding: const EdgeInsetsDirectional.only(start: 4),
          child: ActionChip(
            key: const Key('room-record'),
            backgroundColor: on ? const Color(0xFFFEE2E2) : null,
            avatar: Icon(on ? Icons.fiber_manual_record_rounded : Icons.radio_button_checked_rounded, size: 18, color: on ? const Color(0xFFDC2626) : null),
            label: Text(on ? (ar ? 'يُسجَّل ${clockText(rec.recordingMs)}' : 'Recording ${clockText(rec.recordingMs)}') : (ar ? 'تسجيل' : 'Record'),
                style: on ? const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w600) : null),
            tooltip: ar ? 'تسجيل الدرس (لوح وصوت)' : 'Record the lesson (board and voice)',
            onPressed: rec.busy ? null : onTap,
          ),
        );
      },
    );
  }
}

/// The recording sheet: who agreed, what is recorded, and the one next step (agree, start, stop).
Future<void> showRecordingSheet(BuildContext context, RoomRecorder rec) async {
  await rec.refresh();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: rec,
      builder: (ctx, _) {
        final ar = ctx.isAr;
        final s = rec.state;
        Widget who(String label, bool ok) => ListTile(
              dense: true,
              leading: Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: ok ? const Color(0xFF16A34A) : Colors.grey),
              title: Text(label),
              subtitle: Text(ok ? (ar ? 'وافق' : 'Agreed') : (ar ? 'لم يوافق بعد' : 'Not yet')),
            );
        Future<void> run(Future<String?> Function() f, {String? done}) async {
          final err = await f();
          if (!ctx.mounted) return;
          if (err != null) {
            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(err)));
          } else if (done != null) {
            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(done)));
          }
        }

        final why = recReasonText(s.reason, ar: ar, iAmTutor: rec.iAmTutor);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(ar ? 'تسجيل الدرس' : 'Lesson recording', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(recConsentText(ar: ar, keepDays: s.keepDays), key: const Key('rec-consent-text')),
              const SizedBox(height: 8),
              who(ar ? 'المعلّم' : 'Tutor', s.tutorOk),
              who(ar ? 'الطالب' : 'Student', s.studentOk),
              if (s.parentNeeded) who(ar ? 'وليّ أمر الطالب' : 'Student\'s parent', s.parentOk),
              if (rec.recording) ...[
                const SizedBox(height: 4),
                Text(ar ? 'يُسجَّل الآن: ${clockText(rec.recordingMs)}' : 'Recording now: ${clockText(rec.recordingMs)}',
                    style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w600)),
                if (!rec.ownVoiceOn)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(ar ? 'هذا الجهاز لا يسجّل صوتك؛ يسجّله جهاز الطرف الآخر.' : 'This device can\'t record your voice; the other device records it.',
                        style: const TextStyle(fontSize: 12.5)),
                  ),
              ] else if (why != null && s.myOk)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(why, key: const Key('rec-why'))),
              const SizedBox(height: 12),
              if (rec.recording)
                FilledButton.icon(
                  key: const Key('rec-stop'),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                  onPressed: rec.busy ? null : () => run(rec.stop, done: ar ? 'توقّف التسجيل. تُرفع الأجزاء الباقية الآن.' : 'Recording stopped. The last pieces are uploading.'),
                  icon: const Icon(Icons.stop_rounded),
                  label: Text(ar ? 'إيقاف التسجيل' : 'Stop recording'),
                )
              else if (!s.myOk)
                FilledButton.icon(
                  key: const Key('rec-agree'),
                  onPressed: rec.busy || s.reason == 'off' || s.reason == 'time'
                      ? null
                      : () => run(() async {
                            final err = await rec.agree(true);
                            if (err == null && rec.iAmTutor && !rec.state.studentOk) rec.ask();
                            return err;
                          }, done: rec.iAmTutor && !s.studentOk ? (ar ? 'وافقت. أرسلنا طلب الموافقة إلى الطالب.' : 'You agreed. The student was asked to agree.') : null),
                  icon: const Icon(Icons.check_rounded),
                  label: Text(ar ? 'أوافق على تسجيل هذا الدرس' : 'I agree to record this lesson'),
                )
              else if (s.canRecord)
                FilledButton.icon(
                  key: const Key('rec-start'),
                  onPressed: rec.busy ? null : () => run(rec.start),
                  icon: const Icon(Icons.fiber_manual_record_rounded),
                  label: Text(ar ? 'ابدأ التسجيل' : 'Start recording'),
                )
              else if (rec.iAmTutor && !s.studentOk && s.reason == 'student')
                OutlinedButton.icon(
                  key: const Key('rec-ask'),
                  onPressed: () {
                    rec.ask();
                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(ar ? 'أرسلنا طلب الموافقة إلى الطالب.' : 'The student was asked to agree.')));
                  },
                  icon: const Icon(Icons.send_rounded),
                  label: Text(ar ? 'اطلب موافقة الطالب مرة أخرى' : 'Ask the student again'),
                ),
              if (s.myOk && !rec.busy)
                TextButton(
                  key: const Key('rec-withdraw'),
                  onPressed: () => run(() => rec.agree(false), done: ar ? 'سحبت موافقتك على تسجيل هذا الدرس.' : 'You took back your yes for this lesson.'),
                  child: Text(ar ? 'سحب موافقتي' : 'Take back my yes'),
                ),
            ]),
          ),
        );
      },
    ),
  );
}

/// The student's question when the tutor asks to record.
Future<void> askStudentToAgree(BuildContext context, RoomRecorder rec) async {
  final ar = context.isAr;
  if (rec.state.myOk) return;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('rec-ask-dialog'),
      title: Text(ar ? 'يطلب المعلّم تسجيل الدرس' : 'The tutor asks to record the lesson'),
      content: Text(recConsentText(ar: ar, keepDays: rec.state.keepDays)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ar ? 'لا، شكراً' : 'No, thanks')),
        FilledButton(key: const Key('rec-ask-yes'), onPressed: () => Navigator.pop(ctx, true), child: Text(ar ? 'أوافق' : 'I agree')),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  final err = await rec.agree(true);
  if (!context.mounted) return;
  final why = err ?? recReasonText(rec.state.reason == 'parent' ? 'parent' : null, ar: ar, iAmTutor: false);
  if (why != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(why)));
}
