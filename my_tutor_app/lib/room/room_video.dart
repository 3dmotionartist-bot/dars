import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../l10n.dart';
import 'room_state.dart';

/// The YouTube player runs inside the app on Android and in the web app. The Windows app has no web view
/// for it: there the room shows the video's place and play / pause, and opens the video on YouTube.
bool get youtubeInApp => kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// Session 1 (13): whether this Android device has a working system WebView ("Android System WebView"). The
/// player needs one; without it the tablet only logged "No WebView installed" and the tab stayed blank. Older
/// app builds' native code does not answer: then the player is tried as before.
Future<bool>? _webViewCheck;
Future<bool> androidHasWebView() => _webViewCheck ??= () async {
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
      try {
        return await const MethodChannel('dars/ring').invokeMethod<bool>('hasWebView') ?? true;
      } catch (_) {
        return true;
      }
    }();

/// The text shown where the player would be when it cannot play inside the app.
String noPlayerText({required bool ar, required bool noWebView}) => noWebView
    ? (ar
        ? 'لا يستطيع هذا الجهاز عرض الفيديو داخل درس. افتحه في يوتيوب. (السبب: «Android System WebView» غير مثبّت أو متوقف؛ يمكنك تثبيته أو تفعيله من Google Play.)'
        : "This device can't show videos inside Dars. Open it on YouTube. (Android System WebView is missing or turned off; you can install or turn it on from Google Play.)")
    : (ar ? 'مشغّل يوتيوب داخل التطبيق غير متاح على الكمبيوتر بعد.' : 'The YouTube player inside the app is not on the computer yet.');

/// Build 83: a device whose WebView check said yes but whose player never answered (the tab stayed blank):
/// after this long with no word from the player, the message and "Open on YouTube" show over it.
const playerStuckAfter = Duration(seconds: 25);

/// Test round 1 (J.11, 23 Dec): the address the phone's player says it is on. YouTube now refuses to play inside
/// an app whose player gives no real site (the Redmi showed "Error 152-4" while the web played the same videos):
/// the player was on youtube.com's own address, which is not where it really is. Dars's own site is.
const youtubePlayerOrigin = 'https://3dmotionartist-bot.github.io';

/// J.11: YouTube refused to play the video here (or the video can't be played inside an app): the message shown
/// with "Open on YouTube".
String playerRefusedText({required bool ar}) => ar
    ? 'يوتيوب لم يسمح بتشغيل هذا الفيديو داخل Dars على هذا الجهاز. افتحه في يوتيوب، والمعلّم يتابع معك من هنا.'
    : "YouTube didn't let this video play inside Dars on this device. Open it on YouTube; the tutor goes on with you from here.";

/// Batch 7 (14.2): a YouTube video playing in sync on both sides. The tutor's player leads: when the tutor
/// plays, pauses or jumps, the student's player follows (and every few seconds while playing, so the two
/// stay within [videoDriftSeconds]). In weak-internet mode the video is paused here (owner question 11).
class RoomVideoPanel extends StatefulWidget {
  const RoomVideoPanel({super.key, required this.video, required this.leader, required this.weak, required this.onLeader});

  final RoomVideo video;

  /// This side leads (the tutor).
  final bool leader;
  final bool weak;

  /// The leader's player changed (video chosen, played, paused, moved): the room sends it.
  final void Function(RoomVideo v) onLeader;

  @override
  State<RoomVideoPanel> createState() => _RoomVideoPanelState();
}

class _RoomVideoPanelState extends State<RoomVideoPanel> {
  YoutubePlayerController? _c;
  StreamSubscription<YoutubePlayerValue>? _sub;
  Timer? _beat;
  String _loaded = '';
  PlayerState _state = PlayerState.unknown;
  final _link = TextEditingController();
  String? _linkError;
  bool? _webView; // Session 1 (13): null while the Android check runs
  Timer? _stuckTimer; // Build 83: started with the player, stopped by its first word
  bool _heard = false, _stuck = false;
  bool _refused = false; // J.11: the player reported an error for this video

  /// The player can run here: web, iPhone, or Android once the device is known to have a WebView.
  bool get _inApp => youtubeInApp && (kIsWeb || defaultTargetPlatform != TargetPlatform.android || _webView == true);

  int get _now => DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    androidHasWebView().then((ok) {
      if (!mounted) return;
      setState(() => _webView = ok);
      _follow();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    if (widget.leader) {
      _beat = Timer.periodic(const Duration(seconds: 4), (_) => _heartbeat());
    }
  }

  @override
  void didUpdateWidget(covariant RoomVideoPanel old) {
    super.didUpdateWidget(old);
    if (old.video.atMs != widget.video.atMs || old.video.id != widget.video.id || old.weak != widget.weak) _follow();
  }

  /// The player is made only once there is a video to show (no web view is opened for an empty tab).
  YoutubePlayerController? _player() {
    if (!_inApp || !widget.video.isSet) return _c;
    if (_c == null) {
      _c = YoutubePlayerController(
        params: const YoutubePlayerParams(
          showControls: true,
          showFullscreenButton: false,
          strictRelatedVideos: true,
          origin: youtubePlayerOrigin, // J.11 (the web uses its own address by itself)
        ),
      );
      _sub = _c!.stream.listen(_onPlayer);
      if (!kIsWeb) {
        _stuckTimer = Timer(playerStuckAfter, () {
          if (mounted && !_heard) setState(() => _stuck = true);
        });
      }
    }
    return _c;
  }

  Future<void> _follow() async {
    final c = _player(), v = widget.video;
    if (c == null || !v.isSet) return;
    try {
      if (_loaded != v.id) {
        _loaded = v.id;
        _refused = false;
        if (v.playing && !widget.weak) {
          await c.loadVideoById(videoId: v.id, startSeconds: v.posAt(_now));
        } else {
          await c.cueVideoById(videoId: v.id, startSeconds: v.posAt(_now));
        }
        return;
      }
      if (widget.leader) return; // the leader's own player already is where it is
      if (widget.weak) {
        await c.pauseVideo();
        return;
      }
      final mine = await c.currentTime;
      if (needsSeek(mine, v.posAt(_now))) await c.seekTo(seconds: v.posAt(_now), allowSeekAhead: true);
      if (v.playing && _state != PlayerState.playing) await c.playVideo();
      if (!v.playing && _state == PlayerState.playing) await c.pauseVideo();
    } catch (_) {/* the player is still loading: the next message syncs it */}
  }

  void _onPlayer(YoutubePlayerValue value) {
    _heard = true;
    _stuckTimer?.cancel();
    _stuck = false;
    final was = _state;
    _state = value.playerState;
    _refused = value.hasError; // J.11: shown with "Open on YouTube" instead of the player's own error
    if (mounted) setState(() {});
    if (!widget.leader || !widget.video.isSet) return;
    if (was != _state && (_state == PlayerState.playing || _state == PlayerState.paused || _state == PlayerState.ended)) _heartbeat();
  }

  Future<void> _heartbeat() async {
    final c = _c;
    if (!widget.leader || !widget.video.isSet) return;
    if (c == null) return; // Windows: the buttons below send changes themselves
    try {
      final pos = await c.currentTime;
      final playing = _state == PlayerState.playing || _state == PlayerState.buffering;
      if (!playing && !widget.video.playing && (pos - widget.video.posAt(_now)).abs() < 1) return; // nothing new
      widget.onLeader(RoomVideo(id: widget.video.id, playing: playing, posSec: pos, atMs: _now));
    } catch (_) {}
  }

  void _choose() {
    final id = youtubeId(_link.text);
    if (id == null) {
      setState(() => _linkError = context.isAr ? 'ليس رابط فيديو يوتيوب' : 'Not a YouTube video link');
      return;
    }
    _linkError = null;
    widget.onLeader(RoomVideo(id: id, playing: false, posSec: youtubeStart(_link.text).toDouble(), atMs: _now));
    _link.clear();
    FocusScope.of(context).unfocus();
  }

  /// Windows (no player inside the app): the leader still controls the shared position.
  void _remote({bool? play, double? jump}) {
    final v = widget.video;
    final pos = (v.posAt(_now) + (jump ?? 0)).clamp(0, 24 * 3600).toDouble();
    widget.onLeader(RoomVideo(id: v.id, playing: play ?? v.playing, posSec: pos, atMs: _now));
  }

  Future<void> _openOnYouTube() async {
    final v = widget.video;
    if (!v.isSet) return;
    await launchUrl(Uri.parse('https://www.youtube.com/watch?v=${v.id}&t=${v.posAt(_now).floor()}s'), mode: LaunchMode.externalApplication);
  }

  @override
  void dispose() {
    _beat?.cancel();
    _stuckTimer?.cancel();
    _sub?.cancel();
    _c?.close();
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final v = widget.video;
    return Container(
      color: const Color(0xFF0B1220),
      child: Column(children: [
        if (widget.leader)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('room-yt-link'),
                  controller: _link,
                  style: const TextStyle(color: Colors.white),
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: ar ? 'الصق رابط فيديو يوتيوب' : 'Paste a YouTube video link',
                    hintStyle: const TextStyle(color: Color(0xFF8D93A1)),
                    errorText: _linkError,
                    filled: true,
                    fillColor: const Color(0xFF1C2638),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  onSubmitted: (_) => _choose(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(key: const Key('room-yt-show'), onPressed: _choose, child: Text(ar ? 'اعرض' : 'Show')),
            ]),
          ),
        Expanded(
          child: !v.isSet
              ? Center(
                  child: Text(
                    widget.leader
                        ? (ar ? 'الصق رابط فيديو ليشاهده الطالب معك.' : 'Paste a video link to watch it together.')
                        : (ar ? 'لم يختر المعلّم فيديو بعد.' : 'The tutor has not chosen a video yet.'),
                    style: const TextStyle(color: Color(0xFF9FB0C8)),
                    textAlign: TextAlign.center,
                  ),
                )
              : Stack(children: [
                  if (_inApp)
                    Center(child: YoutubePlayer(controller: _player()!, aspectRatio: 16 / 9))
                  else if (youtubeInApp && _webView == null)
                    const Center(child: CircularProgressIndicator())
                  else
                    Center(child: _noPlayer(ar, v)),
                  if (_inApp && _refused && !_stuck)
                    Positioned.fill(
                      child: ColoredBox(
                        key: const Key('room-yt-refused'),
                        color: const Color(0xF00B1220),
                        child: Center(child: SingleChildScrollView(child: _noPlayer(ar, v, refused: true))),
                      ),
                    ),
                  if (_inApp && _stuck)
                    Positioned.fill(
                      child: ColoredBox(
                        color: const Color(0xF00B1220),
                        child: Center(child: SingleChildScrollView(child: _noPlayer(ar, v, noWebView: true))),
                      ),
                    ),
                  if (widget.weak && !widget.leader)
                    Positioned.fill(
                      child: ColoredBox(
                        color: const Color(0xDD0B1220),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              ar ? 'الفيديو متوقف في وضع الإنترنت الضعيف. أوقف الوضع لمشاهدته.' : 'The video is paused in weak-internet mode. Turn the mode off to watch.',
                              key: const Key('room-yt-weak'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white, fontSize: 15),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }

  Widget _noPlayer(bool ar, RoomVideo v, {bool noWebView = false, bool refused = false}) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.smart_display_rounded, color: Color(0xFFEF4444), size: 48),
          const SizedBox(height: 10),
          Text(
            '${v.playing ? (ar ? 'يعمل' : 'Playing') : (ar ? 'متوقف' : 'Paused')} · ${timerText((v.posAt(_now) * 1000).round())}',
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            refused ? playerRefusedText(ar: ar) : noPlayerText(ar: ar, noWebView: noWebView || (youtubeInApp && _webView == false)),
            key: const Key('room-yt-no-player'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF9FB0C8)),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            if (widget.leader) ...[
              OutlinedButton.icon(onPressed: () => _remote(jump: -10), icon: const Icon(Icons.replay_10_rounded), label: const Text('10')),
              FilledButton.icon(
                key: const Key('room-yt-remote-play'),
                onPressed: () => _remote(play: !v.playing),
                icon: Icon(v.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(v.playing ? (ar ? 'إيقاف' : 'Pause') : (ar ? 'تشغيل عند الطالب' : 'Play for the student')),
              ),
              OutlinedButton.icon(onPressed: () => _remote(jump: 10), icon: const Icon(Icons.forward_10_rounded), label: const Text('10')),
            ],
            OutlinedButton.icon(onPressed: _openOnYouTube, icon: const Icon(Icons.open_in_new_rounded), label: Text(ar ? 'افتح في يوتيوب' : 'Open on YouTube')),
          ]),
        ]),
      );
}
