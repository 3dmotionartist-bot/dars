import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException, SystemSound, SystemSoundType;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';

import '../data/backend.dart';
import '../data/models.dart' show Conversation;
import '../l10n.dart';
import '../screens/shared/chat_screen.dart';
import '../screens/shared/live_call_screen.dart';
import '../services/batch10_backend.dart';
import '../services/call_window.dart';
import '../services/contact_mask.dart';
import '../services/platform_caps.dart';
import '../services/safe_picker.dart';
import '../services/data_saver.dart';
import '../screens/shared/report_problem_sheet.dart';
import '../widgets/data_saver_ui.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart' show toast;
import '../widgets/screen_picker.dart';
import 'board_doc.dart';
import 'board_view.dart';
import 'participation.dart';
import 'room_files.dart';
import 'room_link.dart';
import 'room_notes.dart';
import 'room_screen_share.dart';
import 'room_state.dart';
import 'room_video.dart';
import '../workspace/workspace_backend.dart';
import '../recording/recording_logic.dart' show recOps;
import '../recording/room_recording.dart';
import '../teach/room_teach.dart';
import '../teach/teach_logic.dart' show PlanStep, QuizResult, TeachItem;
import '../teach/teach_screens.dart' show pickTeachItem;

/// How the lesson room was left: [normalCall] = the person pressed «فتح المكالمة العادية».
enum RoomExit { normalCall }

/// Batch 7 (file 13 part A, 14.1, 14.2): the lesson room.
///
/// The video and sound are today's call — [LiveCallScreen], unchanged, shown inside the room (at the side on
/// a computer, as a small bubble on a phone). It keeps its connection, relay, attendance, reconnecting, its
/// own buttons and its old board, so an older app on the other side joins and talks as before. The room adds
/// a work area with tabs (Board / File / Video / Screen), the lesson chat at the side, a timer and reactions.
/// Those travel over the room's own channel (room_link.dart). «فتح المكالمة العادية» leaves the room for the
/// normal call at any moment.
class LessonRoomScreen extends StatefulWidget {
  const LessonRoomScreen({
    super.key,
    required this.room,
    required this.video,
    required this.iAmTutor,
    this.peerName = '',
    this.myName = '',
    this.callWindow,
    this.transport,
    this.callBuilder,
    this.practice = false,
  });

  final String room;
  final bool video;
  final bool iAmTutor;
  final String peerName;
  final String myName;
  final Future<CallWindow?>? callWindow;

  /// Tests: a fake link instead of the realtime server.
  final RoomTransport? transport;

  /// Tests: something in place of the real call.
  final Widget Function(Key key)? callBuilder;

  /// Batch 9 (13.7, «جرّب الغرفة»): the tutor tries the room alone — no call, no chat, nothing saved or
  /// sent to anyone.
  final bool practice;

  /// The practice room: the same room with a link that goes nowhere and a note in place of the call.
  static Widget practiceRoom({required bool ar}) => LessonRoomScreen(
        room: 'practice',
        video: false,
        iAmTutor: true,
        practice: true,
        transport: NoRoomTransport(),
        callBuilder: (k) => Container(
          key: k,
          color: const Color(0xFF0F172A),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(24),
          child: Text(
            ar ? 'غرفة تجريبية: لا مكالمة هنا. في الدرس الحقيقي يظهر الفيديو في هذا المكان.' : 'Practice room: no call here. In a real lesson the video shows here.',
            key: const Key('practice-call-note'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF9FB0C8), fontSize: 15),
          ),
        ),
      );

  @override
  State<LessonRoomScreen> createState() => _LessonRoomScreenState();
}

class _LessonRoomScreenState extends State<LessonRoomScreen> {
  final _callKey = GlobalKey();
  bool _handingOver = false; // Session 1 (1): the normal call is opening
  bool _boardChecked = false; // Session 1 (5): the saved board was looked at
  // Session 1 (9): where the video bubble was dragged (null: its usual place). Session 2 (J.16): a notifier,
  // so a drag redraws only the bubble and not the whole room.
  final _bubbleAt = ValueNotifier<Offset?>(null);
  late final Widget _call;
  late final RoomLink _link;
  late final ScreenShareLink _share;
  final BoardDoc _doc = BoardDoc();
  final RoomView _view = RoomView();
  final _boardView = TransformationController();

  // tools
  BoardTool _tool = BoardTool.pen;
  int _color = boardColors.first;
  double _width = boardWidths.first;
  int _turns = 0;

  // my own view (the student may look at another page or tab until the tutor moves)
  RoomTab _tab = RoomTab.board;
  String _boardPage = 'p1';
  String _fileId = '';
  int _filePage = 1;

  // files
  List<RoomFile> _files = [];
  final Map<String, (String url, int at)> _urls = {};
  final Set<String> _fetching = {};
  bool _uploading = false;
  final Map<String, int> _pdfPages = {};

  // laser, reactions, timer
  final List<LaserDot> _laser = [];
  final List<(String emoji, int at, bool mine)> _reactions = [];
  Timer? _tick;
  int _timerDoneFor = -1;

  // screen share (computers)
  final _remoteScreen = RTCVideoRenderer();
  final _localScreen = RTCVideoRenderer();
  bool _renderersReady = false;
  bool _gone = false;

  // layout
  bool _videoBig = false;
  bool _weak = false;
  bool _oldPeerHint = false;

  // shared notes (batch 9, 13.4) and saving the lesson's notes and board (13.7)
  final RoomNotes _notes = RoomNotes();
  final TextEditingController _notesCtrl = TextEditingController();
  Timer? _notesSend;
  Timer? _notesSave;
  Timer? _boardSave;
  String _boardSaved = '';
  String _notesSaved = '';
  Timer? _peerWatch;
  Future<Conversation?>? _chat;

  // a game played together (batch 11, 14.8): the student's score, on the tutor's side
  Map<String, dynamic>? _gameResult;

  // participation meter (batch 10, 14.6): the tutor's app only, never in the practice room
  ParticipationMeter? _meter;
  final ValueNotifier<int> _meterTick = ValueNotifier(0);
  final String _meterSession = 'r${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 30).toRadixString(36)}';
  int _levelAt = 0;
  Timer? _meterSave;
  String _meterSaved = '';

  // lesson recording (feature 7, 21 Dec): board and voice, only in a real lesson
  RoomRecorder? _rec;

  int get _now => DateTime.now().millisecondsSinceEpoch;
  String get _lessonId => lessonIdOfRoom(widget.room);
  bool get _leader => widget.iAmTutor;
  bool get _live => widget.transport == null && _app?.live == true;

  AppState? get _app {
    try {
      return Provider.of<AppState>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  bool get _canShareScreen => camAndScreenTogether(
        desktopApp: Caps.desktop,
        web: kIsWeb,
        mobileBrowser: kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS),
      );

  /// 20 Dec (9): the data-saver choice, applied to the call at once and kept for the next lessons on this device.
  Future<void> _dataSaver() async {
    final m = await showDataSaverSheet(context);
    if (m == null || !mounted) return;
    LiveCallScreen.setDataSaver(_callKey, m);
    setState(() => _weak = m == DataSaverMode.voice); // the shared video waits too in voice + board only
  }

  @override
  void initState() {
    super.initState();
    DataSaver.load().then((m) {
      if (mounted && m == DataSaverMode.voice) setState(() => _weak = true);
    });
    if (widget.iAmTutor && !widget.practice) _meter = ParticipationMeter();
    _call = widget.callBuilder?.call(_callKey) ??
        LiveCallScreen(
          key: _callKey,
          room: widget.room,
          video: widget.video,
          peerName: widget.peerName,
          myName: widget.myName,
          callWindow: widget.callWindow,
          onAudioLevels: _meter == null ? null : onAudioLevels,
        );
    _link = RoomLink(
      transport: widget.transport ?? SupabaseRoomTransport(widget.room),
      iAmTutor: widget.iAmTutor,
      snapshot: () => [..._doc.snapshot(), if (_leader) ..._leaderView().snapshot(_now), if (_notes.version > 0) _notes.op()],
      onOps: _onOps,
      onPeer: _onPeer,
    )..open();
    _share = ScreenShareLink(
      send: (op) => _link.send([op]),
      onRemote: (s) {
        if (_gone) return;
        if (_renderersReady) _remoteScreen.srcObject = s;
        if (s != null) _tab = RoomTab.screen; // the shared screen comes to the front here
        if (mounted) setState(() {});
      },
      onState: () {
        if (!_gone && mounted) setState(() {});
      },
    );
    if (widget.transport == null) {
      unawaited(Future.wait([_remoteScreen.initialize(), _localScreen.initialize()]).then((_) => _renderersReady = true).catchError((_) => false));
    }
    // Owner question 2 (chosen for now): if the other side never opens the room (an older app), both keep the
    // normal call inside the room; a note says so after 20 seconds.
    if (!widget.practice) {
      _peerWatch = Timer(const Duration(seconds: 20), () {
        if (mounted && _link.peer == null) setState(() => _oldPeerHint = true);
      });
    }
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _onTick());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_live && _lessonId.isNotEmpty) {
        unawaited(Backend.I.markLessonRoom(_lessonId).catchError((_) {}));
        unawaited(_loadFiles());
        unawaited(_restoreSaved());
        _boardSave = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(_saveBoard()));
        if (_meter != null) _meterSave = Timer.periodic(const Duration(seconds: 60), (_) => unawaited(_saveMeter()));
        if (!widget.practice) {
          final rec = RoomRecorder(
            lessonId: _lessonId,
            iAmTutor: widget.iAmTutor,
            send: (ops) => _link.send(ops),
            board: () => ([..._doc.snapshot(), ...(_leader ? _leaderView() : _view).snapshot(_now)], _currentPage),
            streams: () => LiveCallScreen.streams(_callKey),
            micOn: () => LiveCallScreen.micOn(_callKey),
          );
          rec.asked.addListener(() {
            if (mounted && !_gone) unawaited(askStudentToAgree(context, rec));
          });
          _rec = rec;
          unawaited(rec.init());
        }
      }
      _chat = _app?.conversationForRoom(widget.room);
      if (mounted) setState(() {});
    });
  }

  /// The leader's view is mine (the tutor's app is where the tabs, pages, timer and video are decided).
  RoomView _leaderView() => _view
    ..tab = _tab
    ..boardPage = _boardPage
    ..fileId = _fileId
    ..filePageNo = _filePage;

  // ───────────────────────────────────────────── messages

  void _send(List<Map<String, dynamic>> ops) {
    _meter?.boardOps(ops, student: false); // my own new board items (only 'add' counts)
    _link.send(ops);
    final rec = _rec;
    if (rec != null && rec.recording) {
      for (final op in ops) {
        rec.onBoardOp(op);
      }
    }
  }

  // ───────────────────────────────────────────── participation meter (14.6)

  /// The call's sound levels, once a second (tutor only). Public for tests.
  void onAudioLevels(double? mine, double? peer) {
    final m = _meter;
    if (m == null || _gone) return;
    final now = _now;
    m.tick(tutor: mine, student: peer, ms: _levelAt == 0 ? 1000 : now - _levelAt);
    _levelAt = now;
    _meterTick.value++;
  }

  /// Saves this session's totals for the lesson report (tutor only; the server keeps them from the student).
  Future<void> _saveMeter() async {
    final m = _meter;
    if (m == null || !_live || _lessonId.isEmpty || m.isEmpty) return;
    final data = m.toJson();
    final s = jsonEncode(data);
    if (s == _meterSaved) return;
    try {
      await Backend.I.saveLessonParticipation(_lessonId, _meterSession, data);
      _meterSaved = s;
    } catch (_) {/* saved again in a minute or when the room closes */}
  }

  void _onPeer(String peer, {required bool tutor}) {
    _oldPeerHint = false;
    _rec?.peerJoined();
    // a viewer who arrives late (or reconnects) gets my screen again
    final s = _share.local;
    if (s != null) unawaited(_share.start(s));
    if (mounted) setState(() {});
  }

  void _onOps(List<Map<String, dynamic>> ops, {required bool fromTutor, required String from}) {
    final now = _now;
    for (var op in ops) {
      final o = '${op['o']}';
      if (recOps.contains(o)) {
        _rec?.onOp(op); // lesson recording: started, stopped, asked to agree (feature 7)
        continue;
      }
      if (!acceptOp(o, fromTutor: fromTutor)) continue;
      switch (o) {
        case 'react':
          final e = '${op['e']}';
          if (roomReactions.contains(e)) _reactions.add((e, now, false));
        case 'laser':
          if (op['pg'] == _currentPage) {
            final pts = readPoints([
              [op['x'], op['y']]
            ]);
            if (pts.isNotEmpty) _laser.add(LaserDot(pts.first, now));
          }
        case 'scr':
          unawaited(_share.onOp(op));
        case 'notes':
          final before = _notes.text;
          final changed = _notes.apply(op, _link.me, now);
          if (changed == true) {
            if (!fromTutor) _meter?.notesChange(before, _notes.text, student: true);
            // an older app sends its notes unmasked: shown here with contact details hidden
            _setNotesText(maskContacts(_notes.text));
          } else if (changed == null) {
            _sendNotes(); // I am typing: mine stays and goes out again
          }
        case 'gans':
          // the student's score in the game (batch 11); only the tutor's app shows it
          if (_leader && '${op['id']}' == _view.gameId) {
            _gameResult = {'score': op['score'], 'total': op['total'], 'pct': op['pct']};
            if (mounted) toast(context, context.isAr ? 'أنهى الطالب اللعبة: ${op['pct']}%' : 'The student finished the game: ${op['pct']}%', icon: Icons.extension_rounded);
          }
        case 'files':
          // Session 1 (4): the other side added a file: list it here too (it used to show only after a reload,
          // so a PDF added on the tablet never reached the laptop).
          unawaited(_loadFiles());
          if (_leader && !fromTutor && mounted) {
            toast(context, context.isAr ? 'أضاف الطالب ملفاً إلى الدرس' : 'The student added a file to the lesson', icon: Icons.attach_file_rounded);
          }
        case 'tab' || 'bpage' || 'file' || 'timer' || 'yt' || 'share' || 'game':
          if (_leader) continue; // the tutor's own app decides these
          _view.apply(op, now);
          _rec?.onBoardOp(op);
          _tab = _view.tab;
          _boardPage = _doc.hasPage(_view.boardPage) ? _view.boardPage : _boardPage;
          if (o == 'file') {
            _fileId = _view.fileId;
            _filePage = _view.filePageNo;
            if (_fileId.isNotEmpty && !_files.any((f) => f.id == _fileId)) unawaited(_loadFiles());
          }
        default:
          // the student's new item (not one of mine coming back in their copy of the board)
          if (!fromTutor && o == 'add' && op['it'] is Map && (op['it'] as Map)['by'] == from && _doc.item('${(op['it'] as Map)['id']}') == null) {
            _meter?.boardOps([op], student: true);
          }
          // board text from an older app goes live unmasked: hidden here before it is shown
          if (o == 'add' && op['it'] is Map && (op['it'] as Map)['t'] is String) {
            final t = (op['it'] as Map)['t'] as String;
            final safe = maskContacts(t);
            if (safe != t) op = {...op, 'it': {...(op['it'] as Map), 't': safe}};
          }
          _doc.apply(op);
          _rec?.onBoardOp(op);
          if (!_doc.hasPage(_boardPage)) _boardPage = _doc.pages.first.id;
      }
    }
    if (mounted) setState(() {});
  }

  void _onTick() {
    final now = _now;
    final before = _laser.length + _reactions.length;
    _laser.removeWhere((d) => now - d.atMs > 1000);
    _reactions.removeWhere((r) => now - r.$2 > reactionShowFor.inMilliseconds);
    final t = _view.timer;
    if (t.isSet && t.doneAt(now) && _timerDoneFor != t.totalMs) {
      _timerDoneFor = t.totalMs;
      SystemSound.play(SystemSoundType.alert);
      if (mounted) toast(context, context.isAr ? 'انتهى الوقت' : 'Time is up', icon: Icons.timer_off_rounded);
    }
    if (mounted && (before > 0 || _laser.isNotEmpty || _reactions.isNotEmpty || (t.isSet && t.running))) setState(() {});
  }

  // ───────────────────────────────────────────── view changes (the tutor's are sent)

  void _setTab(RoomTab t) {
    setState(() => _tab = t);
    if (_leader) {
      _send([
        {'o': 'tab', 't': t.name}
      ]);
    }
  }

  void _setBoardPage(String id) {
    _boardView.value = Matrix4.identity();
    setState(() => _boardPage = id);
    if (_leader) {
      _send([
        {'o': 'bpage', 'p': id}
      ]);
    }
  }

  void _setFile(String id, int page) {
    _boardView.value = Matrix4.identity();
    setState(() {
      _fileId = id;
      _filePage = page;
    });
    if (_leader) {
      _send([
        {'o': 'file', 'id': id, 'page': page}
      ]);
    }
  }

  void _setTimer(RoomTimer t) {
    setState(() {
      _view.timer = t;
      _timerDoneFor = -1;
    });
    _send([t.toOp(_now)]);
  }

  void _react(String e) {
    setState(() => _reactions.add((e, _now, true)));
    _send([
      {'o': 'react', 'e': e}
    ]);
  }

  String get _currentPage => _tab == RoomTab.file && _fileId.isNotEmpty ? filePage(_fileId, _filePage) : _boardPage;

  // ───────────────────────────────────────────── shared notes (batch 9, 13.4)

  /// Puts text from the other side into the box, keeping my cursor where it can stay.
  void _setNotesText(String t) {
    final at = _notesCtrl.selection.isValid ? _notesCtrl.selection.baseOffset : t.length;
    _notesCtrl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: at.clamp(0, t.length)));
  }

  void _onNotesTyped(String t) {
    final before = _notes.text;
    final op = _notes.edit(t, _link.me, _now);
    if (op == null) return;
    _meter?.notesChange(before, _notes.text, student: false);
    _notesSend?.cancel();
    _notesSend = Timer(const Duration(milliseconds: 350), _sendNotes);
    // the side that typed last saves the notes for the workspace
    _notesSave?.cancel();
    if (_live && _lessonId.isNotEmpty) _notesSave = Timer(const Duration(seconds: 3), () => unawaited(_saveNotes()));
  }

  /// Sends my notes to the other side, with any contact details hidden first (and the writer told).
  void _sendNotes() {
    final safe = maskContacts(_notes.text);
    if (safe != _notes.text) {
      _notes.edit(safe, _link.me, _now);
      _setNotesText(_notes.text);
      if (mounted) toast(context, contactMaskedNote(context.isAr), icon: Icons.privacy_tip_outlined);
    }
    _send([_notes.op()]);
  }

  void _addNotesSymbol(String sym) {
    final sel = _notesCtrl.selection;
    final (text, at) = insertAt(_notesCtrl.text, sel.isValid ? sel.start : -1, sel.isValid ? sel.end : -1, sym);
    _notesCtrl.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: at));
    _onNotesTyped(text);
  }

  Future<void> _saveNotes() async {
    if (!_live || _lessonId.isEmpty || _notes.text == _notesSaved || _notes.by != _link.me) return;
    final t = _notes.text;
    try {
      await Backend.I.saveLessonNotes(_lessonId, t);
      _notesSaved = t;
    } catch (_) {/* saved again with the next change or when the room closes */}
  }

  /// Saves the board when it changed (both sides do; the newest save wins, and both hold the same board).
  Future<void> _saveBoard() async {
    if (!_live || _lessonId.isEmpty) return;
    // Session 1 (5): an empty board is never saved before the saved one was looked at: it wrote a blank board
    // over the real one 20 seconds after someone came back.
    if (!canSaveBoard(items: _doc.itemCount, checked: _boardChecked)) return;
    final ops = _doc.snapshot();
    if (ops.isEmpty && _boardSaved.isEmpty) return;
    final s = jsonEncode(ops);
    if (s == _boardSaved) return;
    try {
      await Backend.I.saveLessonBoard(_lessonId, ops);
      _boardSaved = s;
    } catch (_) {}
  }

  /// Back in the room later (or after a restart): the saved notes and board come back while the other person
  /// is not here to send theirs.
  Future<void> _restoreSaved() async {
    try {
      final saved = await Backend.I.lessonSaved(_lessonId);
      _notesSaved = saved.notes;
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted || _gone) return;
      if (_notes.restore(saved.notes)) _setNotesText(_notes.text);
      // Session 1 (5): the board's page list is always in a snapshot, so "snapshot is empty" was never true and
      // the saved board never came back. Now: nothing drawn here yet (also when the other person came back at
      // the same time with an empty board) → the saved board, sent on to the other side too.
      if (shouldRestoreBoard(itemsHere: _doc.itemCount, saved: saved.boardOps)) {
        for (final op in saved.boardOps) {
          _doc.apply(op);
        }
        if (!_doc.hasPage(_boardPage)) _boardPage = _doc.pages.first.id;
        _boardSaved = jsonEncode(_doc.snapshot());
        if (_link.peer != null) _send(saved.boardOps);
      }
      _boardChecked = true;
      if (mounted) setState(() {});
    } catch (_) {
      _boardChecked = true;
    }
  }

  Widget _notesArea(BuildContext context) {
    final ar = context.isAr;
    return Container(
      color: Colors.white,
      margin: const EdgeInsets.all(6),
      child: Column(children: [
        Container(
          color: const Color(0xFFF1F5F9),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final sym in mathSymbols)
                InkWell(
                  key: Key('notes-sym-$sym'),
                  onTap: () => _addNotesSymbol(sym),
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    child: Text(sym, style: const TextStyle(fontSize: 17, color: Color(0xFF0F172A))),
                  ),
                ),
            ]),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              key: const Key('room-notes'),
              controller: _notesCtrl,
              onChanged: _onNotesTyped,
              maxLines: null,
              expands: true,
              maxLength: maxNotesChars,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: const TextStyle(fontSize: 17, height: 1.5, color: Color(0xFF0F172A)),
              decoration: InputDecoration(
                border: InputBorder.none,
                counterText: '',
                hintText: ar ? 'ملاحظات الدرس… يراها الطرفان وتُحفظ مع الدرس.' : 'Lesson notes… both of you see them, and they are saved with the lesson.',
              ),
            ),
          ),
        ),
      ]),
    );
  }

  // ───────────────────────────────────────────── board actions

  void _boardOps(List<Map<String, dynamic>> ops) => _send(ops);

  void _undo() {
    final id = _doc.lastOf(_link.me);
    if (id == null) return;
    final op = _doc.delOp([id]);
    _doc.apply(op);
    _send([op]);
    setState(() {});
  }

  Future<void> _clearPage() async {
    final ar = context.isAr;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'مسح هذه الصفحة؟' : 'Clear this page?'),
        content: Text(ar ? 'يُمسح كل ما كُتب على هذه الصفحة عند الطرفين.' : 'Everything written on this page is cleared on both sides.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(key: const Key('room-clear-ok'), onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'امسح' : 'Clear')),
        ],
      ),
    );
    if (ok != true) return;
    final op = _doc.clearOp(_currentPage);
    _doc.apply(op);
    _send([op]);
    setState(() {});
  }

  void _addPage(Paper paper) {
    if (_doc.pages.length >= maxBoardPages) {
      toast(context, context.isAr ? 'وصلت إلى 20 صفحة في هذا الدرس.' : 'This lesson already has 20 pages.', icon: Icons.info_outline);
      return;
    }
    final id = _doc.newPageId(_link.me);
    final op = _doc.pagesOp([..._doc.pages, BoardPage(id, paper)], _link.me);
    if (op == null) return;
    _doc.apply(op);
    _send([op]);
    _setBoardPage(id);
  }

  void _setPaper(Paper paper) {
    final list = [for (final p in _doc.pages) BoardPage(p.id, p.id == _boardPage ? paper : p.paper)];
    final op = _doc.pagesOp(list, _link.me);
    if (op == null) return;
    _doc.apply(op);
    _send([op]);
    setState(() {});
  }

  Future<void> _textAt(Offset at) async {
    final ar = context.isAr;
    final ctrl = TextEditingController();
    var size = 32.0;
    final text = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(ar ? 'اكتب على اللوح' : 'Write on the board'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(key: const Key('room-text-field'), controller: ctrl, autofocus: true, minLines: 1, maxLines: 4),
              const SizedBox(height: 10),
              // Owner question 10 (chosen for now): a bar of maths symbols
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (final s in mathSymbols)
                  InkWell(
                    onTap: () {
                      final sel = ctrl.selection;
                      final at = sel.isValid ? sel.start : ctrl.text.length;
                      ctrl.text = ctrl.text.substring(0, at) + s + ctrl.text.substring(sel.isValid ? sel.end : at);
                      ctrl.selection = TextSelection.collapsed(offset: at + s.length);
                    },
                    child: Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.line)),
                      child: Text(s, style: const TextStyle(fontSize: 17)),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              SegmentedButton<double>(
                segments: [
                  ButtonSegment(value: 22, label: Text(ar ? 'صغير' : 'Small')),
                  ButtonSegment(value: 32, label: Text(ar ? 'وسط' : 'Medium')),
                  ButtonSegment(value: 48, label: Text(ar ? 'كبير' : 'Large')),
                ],
                selected: {size},
                onSelectionChanged: (s) => set(() => size = s.first),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(ar ? 'إلغاء' : 'Cancel')),
            FilledButton(key: const Key('room-text-ok'), onPressed: () => Navigator.pop(c, ctrl.text), child: Text(ar ? 'أضف' : 'Add')),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (text == null || text.trim().isEmpty) return;
    // Contact details are hidden BEFORE the text goes live (the server masks only the saved copy).
    final safe = maskContacts(text.trim());
    if (safe != text.trim() && mounted) toast(context, contactMaskedNote(ar), icon: Icons.privacy_tip_outlined);
    final it = BoardItem(
      id: '${_link.me}-t${_now.toRadixString(36)}',
      by: _link.me,
      page: _currentPage,
      kind: ItemKind.text,
      color: _color,
      width: size,
      pts: [at],
      text: safe,
    );
    final op = _doc.addOp(it);
    _doc.apply(op);
    _send([op]);
    setState(() {});
  }

  void _laserAt(Offset at) {
    _laser.add(LaserDot(at, _now));
    _send([
      {'o': 'laser', 'pg': _currentPage, 'x': at.dx.round(), 'y': at.dy.round()}
    ]);
  }

  /// 13.2: a photo from the phone (camera or gallery) or a picture from the computer, put on this page.
  Future<void> _addPhoto() async {
    final ar = context.isAr;
    if (!_live || _lessonId.isEmpty) {
      toast(context, ar ? 'الصور على اللوح تعمل في الدروس الحقيقية فقط.' : 'Photos on the board work in real lessons only.', icon: Icons.info_outline);
      return;
    }
    String? source = 'gallery';
    if (Caps.cameraPhoto) {
      source = await showModalBottomSheet<String>(
        context: context,
        builder: (s) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(leading: const Icon(Icons.photo_camera_rounded), title: Text(ar ? 'التقط صورة' : 'Take a photo'), onTap: () => Navigator.pop(s, 'camera')),
            ListTile(
                leading: const Icon(Icons.photo_library_rounded), title: Text(ar ? 'من المعرض' : 'From the gallery'), onTap: () => Navigator.pop(s, 'gallery')),
          ]),
        ),
      );
    }
    if (source == null || !mounted) return;
    Uint8List? bytes;
    String name = 'photo.jpg';
    try {
      if (Caps.desktop) {
        final r = await SafePicker.run(() => FilePicker.platform.pickFiles(type: FileType.image, withData: true));
        final f = r?.files.firstOrNull;
        bytes = f?.bytes;
        name = f?.name ?? name;
      } else {
        final camera = source == 'camera';
        // Session 2 (J.8): the call holds the camera, so the phone's camera app could not open. The call
        // lets go of it (voice and board go on) and takes it back after the photo.
        final giveBack = camera ? await LiveCallScreen.lendCamera(_callKey) : null;
        try {
          final f = await SafePicker.run(() => ImagePicker().pickImage(source: camera ? ImageSource.camera : ImageSource.gallery, maxWidth: 2000, imageQuality: 82));
          bytes = await f?.readAsBytes();
          name = f?.name ?? name;
        } finally {
          await giveBack?.call();
        }
      }
    } on PlatformException catch (e) {
      if (mounted) toast(context, photoPickProblem(e.code, camera: source == 'camera', ar: ar), icon: Icons.error_outline);
      return;
    } catch (_) {
      if (mounted) toast(context, photoPickProblem('', camera: source == 'camera', ar: ar), icon: Icons.error_outline);
      return;
    }
    if (bytes == null || !mounted) return;
    final mime = sniffMime(bytes);
    if (!mime.startsWith('image/') || mime == 'image/heic') {
      toast(context, ar ? 'اختر صورة JPG أو PNG.' : 'Choose a JPG or PNG picture.', icon: Icons.error_outline);
      return;
    }
    final problem = fileProblem(pdf: false, bytes: bytes.length, ar: ar);
    if (problem != null) {
      toast(context, problem, icon: Icons.error_outline);
      return;
    }
    setState(() => _uploading = true);
    try {
      var w = 4.0, h = 3.0;
      try {
        final img = await decodeImageFromList(bytes);
        w = img.width.toDouble();
        h = img.height.toDouble();
        img.dispose();
      } catch (_) {}
      final stored = await Backend.I.addBoardPhoto(_lessonId, name.contains('.') ? name : '$name.${extForMime(mime)}', bytes);
      final fit = (pageW * 0.6 / w) < (pageH * 0.6 / h) ? pageW * 0.6 / w : pageH * 0.6 / h;
      final rw = w * fit, rh = h * fit;
      final it = BoardItem(
        id: '${_link.me}-i${_now.toRadixString(36)}',
        by: _link.me,
        page: _currentPage,
        kind: ItemKind.image,
        pts: [Offset((pageW - rw) / 2, (pageH - rh) / 2), Offset((pageW + rw) / 2, (pageH + rh) / 2)],
        src: stored,
      );
      final op = _doc.addOp(it);
      _doc.apply(op);
      _send([op]);
      unawaited(_loadFiles());
    } catch (e) {
      if (mounted) toast(context, ar ? 'تعذّر رفع الصورة' : 'Could not upload the photo', icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  // ───────────────────────────────────────────── files (13.3)

  Future<void> _loadFiles() async {
    if (!_live || _lessonId.isEmpty) return;
    try {
      final list = await Backend.I.lessonRoomFiles(_lessonId);
      if (mounted) setState(() => _files = list);
    } catch (_) {}
  }

  /// A signed link for a stored file (renewed before its hour runs out); null while it is being fetched.
  String? _url(String stored) {
    final have = _urls[stored];
    if (have != null && _now - have.$2 < 50 * 60 * 1000) return have.$1;
    if (!_live || stored.isEmpty || _fetching.contains(stored)) return have?.$1;
    _fetching.add(stored);
    Backend.I
        .fileUrl(stored)
        .then((u) {
          _urls[stored] = (u, _now);
          if (mounted) setState(() {});
        })
        .catchError((_) {})
        .whenComplete(() => _fetching.remove(stored));
    return have?.$1;
  }

  Future<void> _addFile() async {
    final ar = context.isAr;
    if (!_live || _lessonId.isEmpty) {
      toast(context, ar ? 'الملفات تعمل في الدروس الحقيقية فقط.' : 'Files work in real lessons only.', icon: Icons.info_outline);
      return;
    }
    FilePickerResult? r;
    try {
      r = await SafePicker.run(() => FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'], withData: true));
    } catch (_) {
      if (mounted) toast(context, ar ? 'تعذّر فتح الملفات' : 'Could not open the files', icon: Icons.error_outline);
      return;
    }
    final f = r?.files.firstOrNull;
    final bytes = f?.bytes;
    if (f == null || bytes == null || !mounted) return;
    await _addFileBytes(f.name, bytes);
  }

  Future<void> _addFileBytes(String fileName, Uint8List bytes) async {
    final ar = context.isAr;
    final mime = sniffMime(bytes);
    final pdf = mime == 'application/pdf';
    if (!pdf && (!mime.startsWith('image/') || mime == 'image/heic')) {
      toast(context, ar ? 'اختر ملف PDF أو صورة JPG / PNG.' : 'Choose a PDF or a JPG / PNG picture.', icon: Icons.error_outline);
      return;
    }
    int? pages;
    if (pdf) {
      try {
        // Session 1 (4): a copy. On the web the PDF reader takes the bytes it is given (they are moved to its
        // worker and left empty here), so every PDF then counted as "The file is empty." and uploaded empty.
        final d = await PdfDocument.openData(Uint8List.fromList(bytes), sourceName: 'room-$fileName-${bytes.length}');
        pages = d.pages.length;
        await d.dispose();
      } catch (_) {}
    }
    final problem = fileProblem(pdf: pdf, bytes: bytes.length, pages: pages, ar: ar);
    if (problem != null) {
      if (mounted) toast(context, problem, icon: Icons.error_outline);
      return;
    }
    setState(() => _uploading = true);
    try {
      final name = fileName.contains('.') ? fileName : '$fileName.${extForMime(mime)}';
      final stored = await Backend.I.addLessonFile(_lessonId, name, bytes, pdf: pdf, pages: pages);
      await _loadFiles();
      _send([roomFilesChanged]); // Session 1 (4): the other side lists it at once
      final added = _files.where((x) => x.path == stored).firstOrNull;
      if (added != null) {
        if (pages != null) _pdfPages[added.id] = pages;
        _setFile(added.id, 1);
        _setTab(RoomTab.file);
      }
    } catch (e) {
      if (mounted) toast(context, ar ? 'تعذّر رفع الملف' : 'Could not upload the file', icon: Icons.error_outline);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  RoomFile? get _file => _files.where((f) => f.id == _fileId).firstOrNull;

  int _pagesOf(RoomFile f) => f.pdf ? (_pdfPages[f.id] ?? f.pages ?? 1) : 1;

  Widget? _fileBackground() {
    final f = _file;
    if (f == null) return null;
    final url = _url(f.path);
    if (url == null) return const ColoredBox(color: Colors.white, child: Center(child: CircularProgressIndicator()));
    if (!f.pdf) return ColoredBox(color: Colors.white, child: Image.network(url, fit: BoxFit.contain));
    return ColoredBox(
      color: Colors.white,
      child: PdfDocumentViewBuilder.uri(
        Uri.parse(url),
        key: ValueKey('pdf-${f.id}'),
        builder: (context, document) {
          if (document == null) return const Center(child: CircularProgressIndicator());
          final n = document.pages.length;
          if (_pdfPages[f.id] != n) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _pdfPages[f.id] = n);
            });
          }
          return PdfPageView(document: document, pageNumber: _filePage.clamp(1, n));
        },
      ),
    );
  }

  // ───────────────────────────────────────────── screen share

  Future<void> _toggleScreen() async {
    if (_share.sharing) {
      await _share.stop();
      if (_renderersReady) _localScreen.srcObject = null;
      setState(() {});
      return;
    }
    try {
      Map<String, dynamic> constraints = {'video': true, 'audio': false};
      if (Caps.desktop) {
        final id = await pickScreenSource(context, () async {
          final sources = await desktopCapturer.getSources(types: [SourceType.Screen, SourceType.Window], thumbnailSize: ThumbnailSize(320, 180));
          return [
            for (final s in sources)
              if (s.name.trim().isNotEmpty || s.type == SourceType.Screen)
                ScreenChoice(id: s.id, name: s.name.trim().isEmpty ? 'Screen' : s.name, window: s.type == SourceType.Window, thumbnail: s.thumbnail),
          ];
        }, preview: (id) async {
          final r = await WebRTC.invokeMethod<Object?, Map<String, dynamic>>('getDesktopSourceThumbnail', {
            'sourceId': id,
            'thumbnailSize': {'width': 320, 'height': 180},
          });
          return screenPreviewBytes(r);
        });
        if (id == null) return;
        constraints = desktopShareConstraints(id);
      }
      final screen = await navigator.mediaDevices.getDisplayMedia(constraints);
      if (screen.getVideoTracks().isEmpty) throw Exception('no screen');
      if (_renderersReady) _localScreen.srcObject = screen;
      await _share.start(screen);
      if (_leader) _setTab(RoomTab.screen);
      setState(() {});
    } catch (_) {
      if (mounted) toast(context, context.isAr ? 'تعذّرت مشاركة الشاشة' : 'Could not share the screen', icon: Icons.error_outline);
    }
  }

  // ───────────────────────────────────────────── leaving

  Future<void> _openNormalCall() async {
    final ar = context.isAr;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? 'فتح المكالمة العادية؟' : 'Open the normal call?'),
        content: Text(ar
            ? 'تُغلق غرفة الدرس عندك وتفتح المكالمة العادية في نفس الدرس. يبقى الطرف الآخر في الدرس ويتصل بك من جديد.'
            : 'The lesson room closes here and the normal call of the same lesson opens. The other person stays in the lesson and reconnects to you.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(
              key: const Key('room-normal-ok'), onPressed: () => Navigator.pop(c, true), child: Text(ar ? 'افتح المكالمة العادية' : 'Open the normal call')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // Session 1 (1): end the room's call and free the camera first; the normal call opened while the room still
    // held it ("Camera error: 2") and the tablet hung on «جارٍ التحضير…».
    setState(() => _handingOver = true);
    await LiveCallScreen.endIn(_callKey);
    if (mounted) Navigator.of(context).pop(RoomExit.normalCall);
  }

  @override
  void dispose() {
    _gone = true;
    _tick?.cancel();
    _bubbleAt.dispose();
    _peerWatch?.cancel();
    _notesSend?.cancel();
    _notesSave?.cancel();
    _boardSave?.cancel();
    _meterSave?.cancel();
    unawaited(_rec?.close());
    if (_live && _lessonId.isNotEmpty) {
      unawaited(_saveNotes());
      unawaited(_saveBoard());
      unawaited(_saveMeter());
    }
    _meterTick.dispose();
    _notesCtrl.dispose();
    unawaited(_share.dispose());
    unawaited(_link.close());
    _boardView.dispose();
    if (_renderersReady) {
      _remoteScreen.srcObject = null;
      _localScreen.srcObject = null;
      unawaited(_remoteScreen.dispose());
      unawaited(_localScreen.dispose());
    }
    super.dispose();
  }

  // ───────────────────────────────────────────── UI

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final wide = wideRoom(box.maxWidth);
      return Scaffold(
        backgroundColor: const Color(0xFF0B1220),
        body: wide ? _wide(context) : _narrow(context, box),
      );
    });
  }

  Widget _wide(BuildContext context) => SafeArea(
        child: Row(children: [
          Expanded(child: _workColumn(context)),
          Container(
            width: 340,
            color: const Color(0xFF0F172A),
            child: Column(children: [
              SizedBox(height: 300, child: _callBox(small: false)),
              const Divider(height: 1, color: Color(0xFF1E293B)),
              Expanded(child: _chatPanel(context)),
            ]),
          ),
        ]),
      );

  Widget _narrow(BuildContext context, BoxConstraints box) => Stack(fit: StackFit.expand, children: [
        Offstage(offstage: _videoBig, child: SafeArea(child: _workColumn(context))),
        if (_videoBig) ...[
          Positioned.fill(child: _call),
          PositionedDirectional(
            top: MediaQuery.of(context).padding.top + 8,
            start: 8,
            child: FilledButton.icon(
              key: const Key('room-back-to-board'),
              onPressed: () => setState(() => _videoBig = false),
              icon: const Icon(Icons.dashboard_customize_rounded),
              label: Text(context.isAr ? 'العودة إلى اللوح' : 'Back to the board'),
            ),
          ),
        ] else
          ValueListenableBuilder<Offset?>(
              valueListenable: _bubbleAt,
              builder: (context, dragged, _) {
            // Session 1 (9): the bubble can be dragged anywhere (it covered the game's buttons on the tablet).
            final pad = MediaQuery.of(context).padding;
            final at = bubbleSpot(dragged, box.biggest, top: pad.top, bottom: pad.bottom, rtl: Directionality.of(context) == TextDirection.rtl);
            return Positioned(
              left: at.dx,
              top: at.dy,
              width: bubbleSize.width,
              height: bubbleSize.height,
              // A tap on the bubble opens the call big; a drag moves it. Session 2 leftovers (J.16): this sits AROUND
              // the call (it was a layer on top of it), so a tap on one of the call's buttons (mic, camera, end…)
              // does that button's job: the button's own tap wins, and only a tap elsewhere opens the call big.
              child: GestureDetector(
                key: const Key('room-video-bubble'),
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down, // the first bit of the drag moves it too
                onTap: () => setState(() => _videoBig = true),
                onPanUpdate: (d) => _bubbleAt.value = dragBubble(_bubbleAt.value, at, d.delta, box.biggest, top: pad.top, bottom: pad.bottom),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(fit: StackFit.expand, children: [
                    _callBox(small: true),
                    const PositionedDirectional(
                      top: 4,
                      start: 4,
                      child: IgnorePointer(child: Icon(Icons.open_with_rounded, color: Colors.white70, size: 16)),
                    ),
                  ]),
                ),
              ),
            );
          }),
      ]);

  /// Today's call, drawn at a fixed size and scaled into the box (its buttons stay where they always are).
  Widget _callBox({required bool small}) => MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        removeLeft: true,
        removeRight: true,
        child: FittedBox(
          fit: small ? BoxFit.cover : BoxFit.contain,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: 380, height: small ? 540 : 400, child: _call),
        ),
      );

  Widget _chatPanel(BuildContext context) => widget.practice
      ? Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.isAr
                  ? 'غرفة تجريبية: جرّب اللوح والملاحظات والمؤقّت بحرية. لا يُحفظ شيء ولا يراه أحد. الملفات والصور تعمل في الدروس الحقيقية.'
                  : 'Practice room: try the board, notes and timer freely. Nothing is saved or seen by anyone. Files and photos work in real lessons.',
              style: const TextStyle(color: Color(0xFF9FB0C8)),
            ),
          ),
        )
      : FutureBuilder<Conversation?>(
        future: _chat,
        builder: (context, snap) {
          final c = snap.data;
          if (c == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  snap.connectionState == ConnectionState.done
                      ? (context.isAr ? 'المحادثة غير متاحة هنا.' : 'The chat is not available here.')
                      : (context.isAr ? 'جارٍ فتح المحادثة…' : 'Opening the chat…'),
                  style: const TextStyle(color: Color(0xFF9FB0C8)),
                ),
              ),
            );
          }
          return ChatScreen(key: const Key('room-chat-panel'), conversation: c, inRoom: true, showBack: false);
        },
      );

  Future<void> _openChatSheet() async {
    final c = await _chat;
    if (!mounted) return;
    if (c == null) {
      toast(context, context.isAr ? 'المحادثة غير متاحة هنا.' : 'The chat is not available here.', icon: Icons.info_outline);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (s) => FractionallySizedBox(heightFactor: 0.88, child: ChatScreen(conversation: c, inRoom: true)),
    );
  }

  Widget _workColumn(BuildContext context) {
    final ar = context.isAr;
    final wide = MediaQuery.of(context).size.width >= 840;
    return Column(children: [
      _topBar(context, wide),
      if (_oldPeerHint)
        Container(
          key: const Key('room-old-peer'),
          width: double.infinity,
          color: const Color(0xFF78350F),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                ar
                    ? 'الطرف الآخر لم يفتح غرفة الدرس (ربما تطبيقه قديم). المكالمة ولوحها العادي يعملان؛ اطلب منه تحديث التطبيق.'
                    : 'The other person has not opened the lesson room (maybe an older app). The call and its normal board work; ask them to update.',
                style: const TextStyle(color: Colors.white, fontSize: 12.5),
              ),
            ),
            IconButton(onPressed: () => setState(() => _oldPeerHint = false), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 18)),
          ]),
        ),
      Expanded(
        child: Stack(children: [
          Positioned.fill(child: _workArea(context)),
          // reactions float in the middle for two seconds
          if (_reactions.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: Wrap(spacing: 8, children: [
                    for (final r in _reactions.take(5)) Text(r.$1, key: Key('room-reaction-${r.$1}'), style: const TextStyle(fontSize: 64)),
                  ]),
                ),
              ),
            ),
          if (_uploading) const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator(minHeight: 3)),
        ]),
      ),
      if (_tab == RoomTab.board || (_tab == RoomTab.file && _file != null)) _toolbar(context),
    ]);
  }

  Widget _topBar(BuildContext context, bool wide) {
    final ar = context.isAr;
    final t = _view.timer;
    String label(RoomTab x) => switch (x) {
          RoomTab.board => ar ? 'اللوح' : 'Board',
          RoomTab.file => ar ? 'ملف' : 'File',
          RoomTab.video => ar ? 'فيديو' : 'Video',
          RoomTab.screen => ar ? 'الشاشة' : 'Screen',
          RoomTab.notes => ar ? 'ملاحظات' : 'Notes',
          RoomTab.game => ar ? 'لعبة' : 'Game',
        };
    final tabs = [
      RoomTab.board,
      RoomTab.notes,
      RoomTab.file,
      RoomTab.video,
      if (_canShareScreen || _share.watching || _view.peerSharing) RoomTab.screen,
      // batch 11: the game tab shows while a game is on (or the tutor opened it to choose one)
      if (_view.gameId.isNotEmpty || _tab == RoomTab.game) RoomTab.game,
    ];
    return Container(
      color: const Color(0xFF111A2B),
      padding: EdgeInsetsDirectional.only(start: 6, end: wide ? 6 : 128, top: 4, bottom: 4),
      // Test round 1 (Z.7, 23 Dec): the recording chip sat in the middle of the scrolling bar and was cut in half
      // on the tablet. It is pinned at the start now, outside the scrolling part, so «Recording» always shows whole.
      child: Row(children: [
        if (_rec != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: RecordChip(key: const Key('room-record-pinned'), rec: _rec!, onTap: () => showRecordingSheet(context, _rec!)),
          ),
        Expanded(
          child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final x in tabs)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: ChoiceChip(
                key: Key('room-tab-${x.name}'),
                label: Text(label(x)),
                selected: _tab == x,
                onSelected: (_) => _setTab(x),
              ),
            ),
          const SizedBox(width: 6),
          if (t.isSet || _leader)
            ActionChip(
              key: const Key('room-timer'),
              avatar: Icon(t.isSet && t.doneAt(_now) ? Icons.timer_off_rounded : Icons.timer_rounded, size: 18),
              label: Text(t.isSet ? timerText(t.leftAt(_now)) : (ar ? 'مؤقّت' : 'Timer')),
              onPressed: _leader ? _timerSheet : null,
            ),
          PopupMenuButton<String>(
            key: const Key('room-react'),
            tooltip: ar ? 'تفاعل' : 'React',
            icon: const Icon(Icons.add_reaction_rounded, color: Colors.white),
            onSelected: _react,
            itemBuilder: (_) => [for (final e in roomReactions) PopupMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 26)))],
          ),
          // 20 Dec (9, 10): data saver (this device: lower video, or voice + board only) and "Report a problem"
          IconButton(
            key: const Key('room-weak'),
            tooltip: ar ? 'توفير البيانات' : 'Data saver',
            onPressed: _dataSaver,
            icon: Icon(Icons.network_check_rounded, color: _weak || DataSaver.on ? AppColors.accent : Colors.white),
          ),
          if (!widget.practice)
            IconButton(
              key: const Key('room-report-problem'),
              tooltip: ar ? 'الإبلاغ عن مشكلة' : 'Report a problem',
              onPressed: () => showReportProblem(context,
                  place: 'lesson_room', lessonId: widget.room.startsWith('lesson-') ? widget.room.substring(7) : null),
              icon: const Icon(Icons.bug_report_outlined, color: Colors.white),
            ),
          if (!wide && !widget.practice)
            IconButton(
                key: const Key('room-chat'),
                tooltip: ar ? 'المحادثة' : 'Chat',
                onPressed: _openChatSheet,
                icon: const Icon(Icons.chat_rounded, color: Colors.white)),
          if (widget.practice)
            TextButton.icon(
              key: const Key('practice-leave'),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.logout_rounded, color: Color(0xFFFFD48A), size: 18),
              label: Text(ar ? 'إنهاء التجربة' : 'End the practice', style: const TextStyle(color: Color(0xFFFFD48A))),
            )
          else
            TextButton.icon(
              key: const Key('room-normal-call'),
              onPressed: _handingOver ? null : _openNormalCall,
              icon: const Icon(Icons.call_rounded, color: Color(0xFFFFD48A), size: 18),
              label: Text(
                  _handingOver
                      ? (ar ? 'جارٍ فتح المكالمة العادية…' : 'Opening the normal call…')
                      : (ar ? 'فتح المكالمة العادية' : 'Open the normal call'),
                  style: const TextStyle(color: Color(0xFFFFD48A))),
            ),
          // batch 11 (14.8): the tutor starts a game (after «open the normal call» so it never hides it)
          if (_leader && _view.gameId.isEmpty && _tab != RoomTab.game)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: ActionChip(
                key: const Key('room-game-start'),
                avatar: const Icon(Icons.extension_rounded, size: 18),
                label: Text(ar ? 'لعبة' : 'Game'),
                onPressed: () => _setTab(RoomTab.game),
              ),
            ),
          // batch 11 (14.9): the tutor's plan for this lesson (only the tutor sees it); after «open the normal call» so it never hides it
          if (_leader)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: ActionChip(
                key: const Key('room-plan'),
                avatar: const Icon(Icons.view_timeline_rounded, size: 18),
                label: Text(ar ? 'الخطة' : 'Plan'),
                tooltip: ar ? 'خطة الدرس (تراها أنت فقط)' : 'Lesson plan (only you see it)',
                onPressed: () => showLessonPlanSheet(context, lessonId: _lessonId, live: _live, onStart: _startStep),
              ),
            ),
          // last, so it never pushes «open the normal call» out of sight on a narrow screen
          if (_meter != null) _meterChip(ar),
        ]),
          ),
        ),
      ]),
    );
  }

  /// The tutor's participation meter: the student's share of the talking; a tap shows the details.
  Widget _meterChip(bool ar) => ValueListenableBuilder<int>(
        valueListenable: _meterTick,
        builder: (context, _, __) {
          final m = _meter!;
          final p = m.studentTalkPercent;
          final low = ParticipationMeter.levelOf(p) == ParticipationLevel.low;
          return Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: ActionChip(
              key: const Key('room-meter'),
              backgroundColor: low ? const Color(0xFFFFE8C2) : null,
              avatar: Icon(Icons.record_voice_over_rounded, size: 18, color: low ? const Color(0xFFB45309) : null),
              label: Text(p == null ? (ar ? 'المشاركة' : 'Participation') : (ar ? 'الطالب $p%' : 'Student $p%')),
              tooltip: ar ? 'مشاركة الطالب (تراها أنت فقط)' : 'Student participation (only you see it)',
              onPressed: _meterSheet,
            ),
          );
        },
      );

  Future<void> _meterSheet() async {
    final ar = context.isAr;
    await showModalBottomSheet<void>(
      context: context,
      builder: (s) => SafeArea(
        child: ValueListenableBuilder<int>(
          valueListenable: _meterTick,
          builder: (context, _, __) {
            final m = _meter!;
            final p = m.studentTalkPercent;
            Widget row(String a, String b, {Key? key}) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [Expanded(child: Text(a)), Text(b, key: key, style: const TextStyle(fontWeight: FontWeight.w800))]),
                );
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(ar ? 'مشاركة الطالب' : 'Student participation', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text(ar ? 'تراها أنت فقط، ولا يراها الطالب ولا وليّ الأمر.' : 'Only you see this; the student and the parent do not.',
                    style: const TextStyle(color: AppColors.text2, fontSize: 12.5)),
                const SizedBox(height: 12),
                if (p != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      key: const Key('meter-bar'),
                      value: p / 100,
                      minHeight: 12,
                      backgroundColor: const Color(0xFFDDE5F0),
                      color: ParticipationMeter.levelOf(p) == ParticipationLevel.low ? const Color(0xFFF59E0B) : AppColors.success,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                row(ar ? 'حديث الطالب' : 'Student talking', '${mmss(m.studentTalkMs)}${p == null ? '' : '  ($p%)'}', key: const Key('meter-student-talk')),
                row(ar ? 'حديثك' : 'You talking', mmss(m.tutorTalkMs)),
                row(ar ? 'على اللوح (الطالب / أنت)' : 'On the board (student / you)', '${m.studentBoard} / ${m.tutorBoard}', key: const Key('meter-board')),
                row(ar ? 'حروف في الملاحظات (الطالب / أنت)' : 'Letters in the notes (student / you)', '${m.studentChars} / ${m.tutorChars}', key: const Key('meter-notes')),
                if (ParticipationMeter.levelOf(p) == ParticipationLevel.low)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(ar ? 'الطالب قليل الكلام حتى الآن: جرّب سؤالاً مفتوحاً أو اطلب منه الحلّ على اللوح.' : 'The student is talking little so far: try an open question, or ask them to solve it on the board.',
                        style: const TextStyle(color: Color(0xFFB45309))),
                  ),
                const SizedBox(height: 6),
                Text(ar ? 'يُحفظ مع الدرس، وتجده عند كتابة ملخص الدرس.' : 'Saved with the lesson; you find it when you write the lesson summary.',
                    style: const TextStyle(color: AppColors.text3, fontSize: 12)),
              ]),
            );
          },
        ),
      ),
    );
  }

  Future<void> _timerSheet() async {
    final ar = context.isAr;
    final t = _view.timer;
    await showModalBottomSheet<void>(
      context: context,
      builder: (s) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ar ? 'مؤقّت للطرفين' : 'A timer on both screens', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in timerChoices)
                OutlinedButton(
                  key: Key('room-timer-$m'),
                  onPressed: () {
                    Navigator.pop(s);
                    _setTimer(RoomTimer.off.start(m * 60000, _now));
                  },
                  child: Text(ar ? '$m د' : '$m min'),
                ),
            ]),
            if (t.isSet) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(s);
                    _setTimer(t.running ? t.pause(_now) : t.resume(_now));
                  },
                  icon: Icon(t.running ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  label: Text(t.running ? (ar ? 'إيقاف مؤقت' : 'Pause') : (ar ? 'متابعة' : 'Resume')),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(s);
                    _setTimer(t.add(60000, _now));
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: Text(ar ? 'دقيقة' : '1 min'),
                ),
                TextButton.icon(
                  key: const Key('room-timer-off'),
                  onPressed: () {
                    Navigator.pop(s);
                    _setTimer(RoomTimer.off);
                  },
                  icon: const Icon(Icons.timer_off_rounded),
                  label: Text(ar ? 'إخفاء المؤقّت' : 'Remove the timer'),
                ),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _workArea(BuildContext context) {
    switch (_tab) {
      case RoomTab.board:
        final page = _doc.pages.firstWhere((p) => p.id == _boardPage, orElse: () => _doc.pages.first);
        return Column(children: [
          _boardPages(context),
          Expanded(child: _board(page.id, page.paper)),
        ]);
      case RoomTab.file:
        return _fileArea(context);
      case RoomTab.video:
        return RoomVideoPanel(
          video: _view.video,
          leader: _leader,
          weak: _weak,
          onLeader: (v) {
            setState(() => _view.video = v);
            _send([v.toOp(_now)]);
          },
        );
      case RoomTab.screen:
        return _screenArea(context);
      case RoomTab.notes:
        return _notesArea(context);
      case RoomTab.game:
        return RoomGamePanel(
          leader: _leader,
          gameId: _view.gameId,
          live: _live,
          result: _gameResult,
          onPick: _pickGame,
          onResult: _gameDone,
        );
    }
  }

  // ───────────────────────────────────────────── batch 11: game and plan

  void _pickGame(TeachItem it) {
    setState(() {
      _view.gameId = it.id;
      _gameResult = null;
    });
    _send([
      {'o': 'game', 'id': it.id}
    ]);
  }

  /// The student finished the game: the score goes to the tutor's app (the server keeps the result too).
  void _gameDone(QuizResult r) => _send([
        {'o': 'gans', 'id': _view.gameId, 'score': r.score, 'total': r.total, 'pct': r.percent}
      ]);

  void _startStep(PlanStep s) => _setTimer(RoomTimer.off.start(s.min * 60000, _now));

  /// Adds one of my materials (or a library one) to the lesson's files.
  Future<void> _addFromLibrary() async {
    final ar = context.isAr;
    if (!_live || _lessonId.isEmpty) {
      toast(context, ar ? 'الملفات تعمل في الدروس الحقيقية فقط.' : 'Files work in real lessons only.', icon: Icons.info_outline);
      return;
    }
    final it = await pickTeachItem(context, kind: 'material');
    if (it == null || !mounted) return;
    if (it.filePath.isEmpty) {
      toast(context, ar ? 'هذه المادة بلا ملف.' : 'This material has no file.', icon: Icons.info_outline);
      return;
    }
    setState(() => _uploading = true);
    final bytes = await Backend.I.storedBytes(it.filePath);
    if (!mounted) return;
    setState(() => _uploading = false);
    if (bytes == null) {
      toast(context, ar ? 'تعذّر فتح الملف' : 'Could not open the file', icon: Icons.error_outline);
      return;
    }
    await _addFileBytes(it.fileName.isEmpty ? it.filePath.split('/').last : it.fileName, bytes);
  }

  Widget _board(String page, Paper paper, {Widget? background}) => Padding(
        padding: const EdgeInsets.all(6),
        child: BoardPageView(
          key: ValueKey('board-$page'),
          doc: _doc,
          page: page,
          paper: paper,
          tool: _tool,
          color: _color,
          width: _width,
          me: _link.me,
          onOps: _boardOps,
          onTextAt: _textAt,
          imageUrl: _url,
          background: background,
          laser: _laser,
          onLaser: _laserAt,
          quarterTurns: _turns,
          viewController: _boardView,
        ),
      );

  Widget _boardPages(BuildContext context) {
    final ar = context.isAr;
    final i = _doc.pages.indexWhere((p) => p.id == _boardPage);
    final n = _doc.pages.length;
    final page = i >= 0 ? _doc.pages[i] : _doc.pages.first;
    String paperName(Paper p) => switch (p) {
          Paper.blank => ar ? 'أبيض' : 'Plain',
          Paper.squared => ar ? 'مربعات' : 'Squared',
          Paper.lined => ar ? 'أسطر' : 'Lined',
          Paper.axes => ar ? 'محاور' : 'Axes',
        };
    return Container(
      height: 44,
      color: const Color(0xFF111A2B),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          IconButton(
            key: const Key('room-page-prev'),
            onPressed: i > 0 ? () => _setBoardPage(_doc.pages[i - 1].id) : null,
            icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
          ),
          Text('${ar ? 'صفحة' : 'Page'} ${i < 0 ? 1 : i + 1} / $n', key: const Key('room-page-label'), style: const TextStyle(color: Colors.white)),
          IconButton(
            key: const Key('room-page-next'),
            onPressed: i >= 0 && i < n - 1 ? () => _setBoardPage(_doc.pages[i + 1].id) : null,
            icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ),
          PopupMenuButton<Paper>(
            key: const Key('room-page-add'),
            tooltip: ar ? 'صفحة جديدة' : 'New page',
            icon: const Icon(Icons.note_add_rounded, color: Colors.white),
            onSelected: _addPage,
            itemBuilder: (_) => [for (final p in Paper.values) PopupMenuItem(value: p, child: Text(paperName(p)))],
          ),
          PopupMenuButton<Paper>(
            key: const Key('room-paper'),
            tooltip: ar ? 'نوع الورقة' : 'Paper',
            onSelected: _setPaper,
            itemBuilder: (_) => [for (final p in Paper.values) CheckedPopupMenuItem(value: p, checked: p == page.paper, child: Text(paperName(p)))],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                const Icon(Icons.grid_on_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 4),
                Text(paperName(page.paper), style: const TextStyle(color: Colors.white)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _fileArea(BuildContext context) {
    final ar = context.isAr;
    final f = _file;
    return Column(children: [
      Container(
        height: 44,
        color: const Color(0xFF111A2B),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final x in _files)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: ChoiceChip(
                      avatar: Icon(x.pdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded, size: 16),
                      label: Text(x.name.length > 22 ? '${x.name.substring(0, 20)}…' : x.name),
                      selected: x.id == _fileId,
                      onSelected: (_) => _setFile(x.id, 1),
                    ),
                  ),
              ]),
            ),
          ),
          TextButton.icon(
            key: const Key('room-file-add'),
            onPressed: _uploading ? null : _addFile,
            icon: const Icon(Icons.upload_file_rounded, color: Colors.white),
            label: Text(ar ? 'أضف PDF أو صورة' : 'Add a PDF or picture', style: const TextStyle(color: Colors.white)),
          ),
          if (_leader)
            IconButton(
              key: const Key('room-file-library'),
              tooltip: ar ? 'من موادي أو المكتبة' : 'From my materials or the library',
              onPressed: _uploading ? null : _addFromLibrary,
              icon: const Icon(Icons.local_library_rounded, color: Colors.white),
            ),
        ]),
      ),
      if (f != null && f.pdf)
        Container(
          height: 40,
          color: const Color(0xFF0F172A),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
              key: const Key('room-file-prev'),
              onPressed: _filePage > 1 ? () => _setFile(f.id, _filePage - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
            ),
            Text('$_filePage / ${_pagesOf(f)}', style: const TextStyle(color: Colors.white)),
            IconButton(
              key: const Key('room-file-next'),
              onPressed: _filePage < _pagesOf(f) ? () => _setFile(f.id, _filePage + 1) : null,
              icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ),
          ]),
        ),
      Expanded(
        child: f == null
            ? Center(
                child: Text(
                  _files.isEmpty
                      ? (ar ? 'لا توجد ملفات بعد. أضف ملف PDF أو صورة لتكتبا عليها معاً.' : 'No files yet. Add a PDF or a picture to write on together.')
                      : (ar ? 'اختر ملفاً من الأعلى.' : 'Choose a file above.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF9FB0C8)),
                ),
              )
            : _board(filePage(f.id, _filePage), Paper.blank, background: _fileBackground()),
      ),
    ]);
  }

  Widget _screenArea(BuildContext context) {
    final ar = context.isAr;
    if (_share.watching && _renderersReady) {
      return RTCVideoView(_remoteScreen, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain);
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_share.sharing && _renderersReady)
            SizedBox(
              width: 360,
              height: 200,
              child: RTCVideoView(_localScreen, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
            ),
          const SizedBox(height: 12),
          Text(
            _share.sharing
                ? (ar ? 'تشارك شاشتك، والكاميرا تعمل في المكالمة.' : 'You are sharing your screen; your camera stays on in the call.')
                : _canShareScreen
                    ? (ar ? 'شارك شاشتك مع بقاء الكاميرا.' : 'Share your screen and keep your camera on.')
                    : (ar ? 'ستظهر هنا شاشة الطرف الآخر عندما يشاركها.' : 'The other person\'s screen shows here when they share it.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF9FB0C8)),
          ),
          const SizedBox(height: 12),
          if (_canShareScreen)
            FilledButton.icon(
              key: const Key('room-screen-share'),
              onPressed: _toggleScreen,
              icon: Icon(_share.sharing ? Icons.stop_screen_share_rounded : Icons.screen_share_rounded),
              label: Text(_share.sharing ? (ar ? 'أوقف المشاركة' : 'Stop sharing') : (ar ? 'شارك الشاشة' : 'Share the screen')),
            ),
        ]),
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final ar = context.isAr;
    Widget tool(BoardTool t, IconData icon, String tip) => IconButton(
          key: Key('room-tool-${t.name}'),
          tooltip: tip,
          isSelected: _tool == t,
          style: IconButton.styleFrom(backgroundColor: _tool == t ? Colors.white : null),
          onPressed: () => setState(() => _tool = t),
          icon: Icon(icon, color: _tool == t ? const Color(0xFF0B1220) : Colors.white),
        );
    return Container(
      color: const Color(0xFF111A2B),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          tool(BoardTool.pen, Icons.edit_rounded, ar ? 'قلم' : 'Pen'),
          tool(BoardTool.highlight, Icons.border_color_rounded, ar ? 'تظليل' : 'Highlighter'),
          tool(BoardTool.eraser, Icons.auto_fix_normal_rounded, ar ? 'ممحاة' : 'Eraser'),
          tool(BoardTool.text, Icons.title_rounded, ar ? 'نص ورموز' : 'Text and symbols'),
          PopupMenuButton<BoardTool>(
            key: const Key('room-shapes'),
            tooltip: ar ? 'أشكال' : 'Shapes',
            onSelected: (t) => setState(() => _tool = t),
            icon: Icon(
              switch (_tool) {
                BoardTool.line => Icons.horizontal_rule_rounded,
                BoardTool.arrow => Icons.arrow_right_alt_rounded,
                BoardTool.ellipse => Icons.circle_outlined,
                _ => Icons.crop_square_rounded,
              },
              color: isShapeTool(_tool) ? AppColors.accent : Colors.white,
            ),
            itemBuilder: (_) => [
              PopupMenuItem(value: BoardTool.line, child: Text(ar ? 'خط' : 'Line')),
              PopupMenuItem(value: BoardTool.arrow, child: Text(ar ? 'سهم' : 'Arrow')),
              PopupMenuItem(value: BoardTool.rect, child: Text(ar ? 'مستطيل' : 'Rectangle')),
              PopupMenuItem(value: BoardTool.ellipse, child: Text(ar ? 'دائرة' : 'Circle')),
            ],
          ),
          tool(BoardTool.laser, Icons.highlight_rounded, ar ? 'مؤشّر ليزر' : 'Laser pointer'),
          tool(BoardTool.hand, Icons.pan_tool_rounded, ar ? 'تحريك وتكبير' : 'Move and zoom'),
          const SizedBox(width: 6),
          for (final c in boardColors)
            GestureDetector(
              key: Key('room-color-${c.toRadixString(16)}'),
              onTap: () => setState(() => _color = c),
              child: Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(color: _color == c ? Colors.white : Colors.transparent, width: 3),
                ),
              ),
            ),
          const SizedBox(width: 6),
          for (final w in boardWidths)
            IconButton(
              tooltip: '${w.round()}',
              onPressed: () => setState(() => _width = w),
              icon: Container(
                width: 22,
                height: w.clamp(3, 12) + 0.0,
                decoration: BoxDecoration(color: _width == w ? Colors.white : const Color(0xFF64748B), borderRadius: BorderRadius.circular(6)),
              ),
            ),
          IconButton(key: const Key('room-undo'), tooltip: ar ? 'تراجع' : 'Undo', onPressed: _undo, icon: const Icon(Icons.undo_rounded, color: Colors.white)),
          IconButton(
              key: const Key('room-photo'),
              tooltip: ar ? 'صورة' : 'Photo',
              onPressed: _uploading ? null : _addPhoto,
              icon: const Icon(Icons.add_photo_alternate_rounded, color: Colors.white)),
          IconButton(
            key: const Key('room-rotate'),
            tooltip: ar ? 'تدوير عرضي' : 'Turn my view',
            onPressed: () => setState(() {
              _turns = (_turns + 1) % 4;
              _boardView.value = Matrix4.identity();
            }),
            icon: const Icon(Icons.screen_rotation_alt_rounded, color: Colors.white),
          ),
          IconButton(
            tooltip: ar ? 'حجم العرض الأصلي' : 'Fit the page',
            onPressed: () => setState(() => _boardView.value = Matrix4.identity()),
            icon: const Icon(Icons.fit_screen_rounded, color: Colors.white),
          ),
          IconButton(
              key: const Key('room-clear'),
              tooltip: ar ? 'مسح الصفحة' : 'Clear the page',
              onPressed: _clearPage,
              icon: const Icon(Icons.delete_sweep_rounded, color: Colors.white)),
        ]),
      ),
    );
  }
}

bool isShapeTool(BoardTool t) => t == BoardTool.line || t == BoardTool.arrow || t == BoardTool.rect || t == BoardTool.ellipse;
