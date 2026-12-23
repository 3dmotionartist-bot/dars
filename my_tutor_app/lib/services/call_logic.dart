/// Round D: the call decisions that need no phone, kept here so they can be unit-tested.
///
/// - D0: what a failed connection looked like (which routes each side found, whether the relay answered),
///   and which message to show.
/// - D3: rebuilding the connection on both sides ("restart" with a counter), retry timing, "is this the same
///   person rejoining?".
/// - D4: "is this call still ringing?" without trusting the phone's clock.
library;

import '../data/models.dart' show Message, MsgType;
import 'calls.dart';

/// The kind of route an ICE candidate offers: 'host' (same network), 'srflx' / 'prflx' (through the router),
/// 'relay' (through the call relay). '' if the text is not a candidate.
String candidateType(String? candidate) {
  final m = RegExp(r'\btyp\s+(host|srflx|prflx|relay)\b').firstMatch(candidate ?? '');
  return m?.group(1) ?? '';
}

/// Why the call could not connect, as far as one side can tell.
enum FailureKind {
  /// No relay is set up at all and the direct route was blocked.
  noRelay,

  /// A relay is set up, but this side never got a relay route from it (allowance used up, wrong or expired
  /// password, relay unreachable).
  relayNotAnswering,

  /// A relay route was available and it still failed (the network blocks even the relay, or the other side
  /// is unreachable).
  network,
}

FailureKind failureKind({required bool relayConfigured, required bool relayGathered}) {
  if (!relayConfigured) return FailureKind.noRelay;
  if (!relayGathered) return FailureKind.relayNotAnswering;
  return FailureKind.network;
}

/// Connection details collected during a call; kept when it fails ("details" line, saved on the phone).
class IceDiag {
  final Map<String, int> local = {};
  final Map<String, int> remote = {};
  String gathering = '';
  String iceState = '';
  String selected = ''; // e.g. "relay → srflx"
  String relayHost = '';
  String lastError = '';
  int attempts = 0;

  bool get relayGathered => (local['relay'] ?? 0) > 0;

  void addLocal(String? candidate) {
    final t = candidateType(candidate);
    if (t.isNotEmpty) local[t] = (local[t] ?? 0) + 1;
  }

  void addRemote(String? candidate) {
    final t = candidateType(candidate);
    if (t.isNotEmpty) remote[t] = (remote[t] ?? 0) + 1;
  }

  /// Starts over for a rebuilt connection (the relay host and the attempt count stay).
  void resetRoutes() {
    local.clear();
    remote.clear();
    gathering = '';
    iceState = '';
    selected = '';
  }

  static String _counts(Map<String, int> m) => m.isEmpty
      ? 'none'
      : [for (final k in const ['host', 'srflx', 'prflx', 'relay']) if ((m[k] ?? 0) > 0) '$k ${m[k]}'].join(', ');

  /// One short line, e.g. "me: host 2, srflx 1 · them: host 1 · relay: no (turn.example.com) · ice failed".
  String summary() => [
        'me: ${_counts(local)}',
        'them: ${_counts(remote)}',
        'relay: ${relayGathered ? 'yes' : 'no'}${relayHost.isEmpty ? '' : ' ($relayHost)'}',
        if (selected.isNotEmpty) 'pair: $selected',
        if (gathering.isNotEmpty) 'gather $gathering',
        if (iceState.isNotEmpty) 'ice $iceState',
        if (attempts > 0) 'tries $attempts',
        if (lastError.isNotEmpty) 'err: $lastError',
      ].join(' · ');

  Map<String, dynamic> toJson() => {
        'local': local,
        'remote': remote,
        'relay': relayGathered,
        'relay_host': relayHost,
        'selected': selected,
        'gathering': gathering,
        'ice': iceState,
        'attempts': attempts,
        'error': lastError,
      };
}

/// The relay's host name from the ICE server list ('' when there is no relay).
String relayHostOf(List<Map<String, dynamic>> iceServers) {
  for (final s in iceServers) {
    final urls = s['urls'];
    for (final u in urls is List ? urls : [urls]) {
      final m = RegExp(r'^turns?:([^:?]+)').firstMatch('$u');
      if (m != null) return m.group(1)!;
    }
  }
  return '';
}

/// D3: wait before the n-th automatic retry (0 = right away), within a 60-second window.
Duration retryDelay(int n) {
  const steps = [0, 3, 6, 12, 20];
  return Duration(seconds: steps[n.clamp(0, steps.length - 1)]);
}

/// Build 83 (reconnecting took 55–75 s after the internet came back): the wait before the n-th automatic retry,
/// never more than 8 seconds.
Duration quickRetryDelay(int n) {
  const steps = [0, 2, 4, 6, 8];
  return Duration(seconds: steps[n.clamp(0, steps.length - 1)]);
}

/// Build 83: how often the call looks whether the device's internet is back while it is off.
const netWatchEvery = Duration(seconds: 2);

/// Build 83: what the reconnecting call says. The relay is blamed only when this device's internet works.
enum ReconnectReason { plain, relayNotAnswering, internetOff }

ReconnectReason reconnectReason({required bool? deviceOnline, required bool relayWarn}) {
  if (deviceOnline == false) return ReconnectReason.internetOff;
  return relayWarn ? ReconnectReason.relayNotAnswering : ReconnectReason.plain;
}

/// D3: keep retrying by itself while the first failure is less than [window] ago.
bool keepRetrying(DateTime firstFailure, DateTime now, {Duration window = const Duration(seconds: 60)}) =>
    now.difference(firstFailure) < window;

/// D3: what to do with an offer that carries [offerGen] when this side is at [myGen].
/// Older apps send no counter: their offers are always taken ("legacy").
enum OfferAction { ignore, accept, rebuildThenAccept }

OfferAction offerAction({required bool peerHasRestart, required int myGen, required int offerGen, required bool connectionUsed}) {
  if (!peerHasRestart) return OfferAction.accept;
  if (offerGen < myGen) return OfferAction.ignore; // an offer for a connection both sides already dropped
  if (offerGen > myGen && connectionUsed) return OfferAction.rebuildThenAccept;
  return OfferAction.accept;
}

/// D3: the counter for a new "restart": higher than anything either side has used.
int nextGen(int mine, int theirs) => (mine > theirs ? mine : theirs) + 1;

/// D4: a "hello" from a new id while this side still has a partner. Is it the same person coming back (the
/// app crashed, the page was reloaded)? Then take them instead of answering "call is full".
bool isRejoin({
  required String helloUid,
  required String partnerUid,
  required Duration sincePartnerSeen,
  Duration stale = const Duration(seconds: 15),
}) {
  if (helloUid.isNotEmpty && helloUid == partnerUid) return true;
  return sincePartnerSeen > stale; // older apps / guests without an id: the old partner went quiet
}

/// D4: should a call message ring? Messages that arrive live always do (the phone's clock does not matter);
/// ones found by a reload only while the call is less than [maxAge] old by the SERVER's clock.
bool callStillRinging({
  required bool arrivedLive,
  required DateTime sentAt,
  DateTime? serverNow,
  Duration maxAge = const Duration(seconds: 45),
}) {
  if (arrivedLive) return true;
  if (serverNow == null) return false; // unknown server time: a reloaded call is not rung
  final age = serverNow.difference(sentAt);
  return age < maxAge && age > const Duration(seconds: -30);
}

/// D4: the caller's screen, when the call ends before the other person ever connected:
/// tell the other phone ("missed call", which also stops its ringing).
bool sendMissedCall({required bool outgoing, required bool everConnected, required bool declined}) =>
    outgoing && !everConnected && !declined;

/// What the screen does when the other person says "bye" (hung up).
enum AfterBye { endCall, waitForReturn }

/// Round D fix: a one-to-one call from a chat ends on both sides when one person hangs up. Meetings and
/// lessons keep waiting, so people can leave and come back.
AfterBye afterBye({required bool direct}) => direct ? AfterBye.endCall : AfterBye.waitForReturn;

/// Round D fix: ask about switched-off full-screen call alerts at most once a week.
bool askFullScreenAgain({required int lastAskedMs, required int nowMs, Duration every = const Duration(days: 7)}) =>
    nowMs - lastAskedMs >= every.inMilliseconds;

/// Where a person turns on calls over the lock screen: Xiaomi phones need Xiaomi's own permissions page
/// ("Other permissions" → "Show on lock screen" + background pop-ups); other phones Android's setting.
enum LockScreenFix { androidSetting, xiaomiPermissions }

LockScreenFix lockScreenFix({required bool xiaomi}) => xiaomi ? LockScreenFix.xiaomiPermissions : LockScreenFix.androidSetting;

/// Which account this phone's notifications belong to, for the phone's own push code: the user id while
/// signed in, '' once surely signed out (then a push that still arrives is dropped, not rung), or null when it
/// is not known yet (offline with a saved sign-in): leave it as it was. Phone test 22 Nov 2026: a signed-out
/// dual app still rang for the tutor.
String? pushAccount({required bool loggedIn, required bool hasSavedSession, String? uid}) {
  if (loggedIn && uid != null && uid.isNotEmpty) return uid;
  if (!loggedIn && !hasSavedSession) return '';
  return null;
}

/// Whether a call heard by the app itself (live updates, not a push) may ring. With "Calls" switched off in
/// Notification settings, only while Dars is open on screen; in the background it stays silent, like the
/// push path already does on the server (phone test 22 Nov 2026: a swiped-away Dars still rang through its
/// live connection with "Calls" off).
bool mayRingCall({required bool callsOn, required bool foreground}) => callsOn || foreground;

/// Build 83 (owner's decision): "Do not disturb" also stops calls. While the person's own do-not-disturb runs,
/// an incoming call does not ring or open the ringing window; it is only listed as a missed call.
bool dndSilencesCalls({DateTime? dndUntil, required DateTime now}) => dndUntil != null && dndUntil.isAfter(now);

/// Build 83: the silent missed-call notice for a call stopped by do-not-disturb.
({String title, String body}) dndMissedCallText(String who, {required bool ar}) => ar
    ? (title: 'مكالمة فائتة', body: 'مكالمة فائتة من $who (عدم الإزعاج)')
    : (title: 'Missed call', body: 'Missed call from $who (Do not disturb)');

/// Build 83: "Your lesson starts now" is never offered over that lesson itself (its room or its call open here).
/// [callRoom]: the room of the call open on this device ('' when none).
bool shouldOfferLessonStart({required String lessonId, required String callRoom}) =>
    lessonId.isNotEmpty && callRoom != 'lesson-$lessonId';

/// "Receive calls" setup (26 Nov 2026): what an Android phone needs so calls ring while it sleeps. Phone test
/// 25–26 Nov: with Xiaomi's Autostart off and Dars held back by battery saving, a call to a sleeping phone did
/// not ring; with them on, it rang in the background, with the app swiped away and in deep sleep.
class CallSetup {
  final bool notifications;
  final bool fullScreen;
  final bool battery;

  /// 'on' / 'off' (Xiaomi can tell), 'unknown' (a brand with its own Autostart page that can't be read),
  /// 'none' (no such page on this phone).
  final String autostart;
  final String brand;

  /// The person said they switched Autostart on (where the phone can't tell).
  final bool autostartConfirmed;

  const CallSetup({
    this.notifications = true,
    this.fullScreen = true,
    this.battery = true,
    this.autostart = 'none',
    this.brand = 'other',
    this.autostartConfirmed = false,
  });

  factory CallSetup.fromMap(Map<String, dynamic> m) => CallSetup(
        notifications: m['notifications'] != false,
        fullScreen: m['fullScreen'] != false,
        battery: m['battery'] != false,
        autostart: '${m['autostart'] ?? 'none'}',
        brand: '${m['brand'] ?? 'other'}',
      );

  CallSetup withConfirmed(bool v) => CallSetup(
      notifications: notifications, fullScreen: fullScreen, battery: battery, autostart: autostart, brand: brand, autostartConfirmed: v);

  bool get showAutostart => autostart != 'none';
  bool get autostartOk => autostart == 'on' || (autostart == 'unknown' && autostartConfirmed);

  /// The steps still to do, in the order shown.
  List<String> get missing => [
        if (!notifications) 'notifications',
        if (!fullScreen) 'fullScreen',
        if (!battery) 'battery',
        if (showAutostart && !autostartOk) 'autostart',
      ];

  bool get done => missing.isEmpty;
}

/// Batch 3-fix2 (test 1b): a call invite goes out only within this time of the tap. One that could not be sent
/// (no internet) is never sent later and never retried, so a call cannot ring the other person minutes late.
const callSendWindow = Duration(seconds: 60);

/// May this call invite still be sent? [tappedAt] is when the caller tapped Call (this phone's clock).
bool callInviteSendable(DateTime tappedAt, DateTime now, {Duration window = callSendWindow}) {
  final age = now.difference(tappedAt);
  return age <= window && age > const Duration(seconds: -5);
}

/// Batch 3-fix2: is "Join call" still offered on a call message? Not once the call ended on this device
/// ([endedHere]: declined, missed, hung up), and not after [window] (a call nobody joined by then has ended;
/// the two people in a call are on the call screen, not in the chat). Meeting links are not calls and keep it.
bool callJoinable({required DateTime sentAt, required DateTime now, bool endedHere = false, Duration window = const Duration(seconds: 90)}) {
  if (endedHere) return false;
  final age = now.difference(sentAt);
  return age < window && age > const Duration(minutes: -2);
}

/// Batch 3-fix2: failed messages that may be sent again (tap or connection back). Not call invites: a call that
/// did not go out stays "not made"; a meeting link is a normal message and may be retried.
bool messageRetryable(Message m) => m.type != MsgType.call || (Calls.parse(m.text)?.meet ?? false);

/// Batch 3-fix2: "Answer" on a ringing screen the app no longer counts as ringing still opens the call, unless
/// I am already in a call or that call ended (declined, cancelled by the caller, missed).
bool answerOrphanedRing({required bool inCall, required bool ended}) => !inCall && !ended;

/// Test 1d (T3): who the waiting screen says left. A lesson room is always one tutor and one student, so the
/// other person is the student when I am the tutor and the tutor otherwise; meetings say "the other person".
enum WhoLeft { tutor, student, other }

WhoLeft whoLeft({required String room, required bool iAmTutor}) =>
    !room.startsWith('lesson-') ? WhoLeft.other : (iAmTutor ? WhoLeft.student : WhoLeft.tutor);

/// Test 1d (T3): the text of the waiting screen. Lessons and meetings keep the room open so people can come
/// back (round D), but once the other person was here and left, the screen says so instead of
/// "waiting for the other person to join" (a student kept waiting 80 s for a tutor who had left).
String waitingText({required bool peerLeft, required WhoLeft who, required bool ar}) {
  if (!peerLeft) return ar ? 'بانتظار انضمام الطرف الآخر…' : 'Waiting for the other person to join…';
  return switch (who) {
    WhoLeft.tutor => ar
        ? 'غادر المعلّم الدرس. قد يعود، فيمكنك الانتظار هنا أو الخروج.'
        : 'The tutor left the lesson. They may come back, so you can wait here or leave.',
    WhoLeft.student => ar
        ? 'غادر الطالب الدرس. قد يعود، فيمكنك الانتظار هنا أو الخروج.'
        : 'The student left the lesson. They may come back, so you can wait here or leave.',
    WhoLeft.other => ar
        ? 'غادر الطرف الآخر المكالمة. قد يعود، فيمكنك الانتظار هنا أو الخروج.'
        : 'The other person left the call. They may come back, so you can wait here or leave.',
  };
}

/// Session 1 (13): the height the call buttons take at the bottom of the call screen: 58 px buttons 16 apart,
/// rows 12 apart, 28 px from the bottom. The waiting texts are laid out above it, so in the lesson room's narrow
/// side panel (buttons on several rows) they are no longer drawn behind the buttons.
double callButtonsHeight(double width, int buttons) {
  if (buttons <= 0) return 28;
  var perRow = ((width + 16) / (58 + 16)).floor();
  if (perRow < 1) perRow = 1;
  final rows = (buttons / perRow).ceil();
  return 28 + rows * 58 + (rows - 1) * 12;
}


/// Test round 1 (T.5, 23 Dec): the tester saw "Reconnecting" about 6 times in an hour and could not tell whether the
/// internet or the app was the cause. Each moment is kept with its cause, how long it lasted and the route the call
/// came back on, and sent once at the end of the call.
/// Causes: "ice" (the connection dropped), "peer" (the other side rebuilt the call), "signal" (the call room's
/// line came back after a drop), "offline" (this device's internet was off), "relay" (the call relay did not answer).
/// Each falls in one group the owner asked for: network, turn (the call relay), server (the call room) or peer.
String reconnectGroup(String cause, {bool viaRelay = false}) => switch (cause) {
      'offline' => 'network',
      'relay' => 'turn',
      'signal' => 'server',
      'peer' => 'peer',
      _ => viaRelay ? 'turn' : 'network',
    };

class ReconnectLog {
  final List<({String cause, String group, int secs, String route, bool done})> entries = [];
  String? _cause;
  String? _group;
  DateTime? _since;

  bool get open => _since != null;

  /// A reconnect starts. A second start while one is open keeps the first cause, except "offline" and "relay",
  /// which say more.
  void start(String cause, DateTime at, {bool viaRelay = false}) {
    if (_since == null) {
      _since = at;
      _cause = cause;
      _group = reconnectGroup(cause, viaRelay: viaRelay);
    } else if (cause == 'offline' || cause == 'relay') {
      _cause = cause;
      _group = reconnectGroup(cause);
    }
  }

  void _add(DateTime at, String route, bool done) {
    final since = _since;
    if (since == null) return;
    entries.add((cause: _cause ?? '?', group: _group ?? '?', secs: at.difference(since).inSeconds, route: route, done: done));
    _since = null;
    _cause = null;
    _group = null;
  }

  /// The call is back; [route] e.g. "relay → srflx".
  void end(DateTime at, {String route = ''}) => _add(at, route, true);

  /// The call ended while still reconnecting.
  void close(DateTime at) => _add(at, '', false);

  /// e.g. "3 reconnects, 74 s (network 2, turn 1): network/ice 12s (relay → srflx), turn/relay 50s, network/offline 12s
  /// (not back)". Empty when none.
  String summary() {
    if (entries.isEmpty) return '';
    final total = entries.fold<int>(0, (a, e) => a + e.secs);
    final groups = <String, int>{};
    for (final e in entries) {
      groups[e.group] = (groups[e.group] ?? 0) + 1;
    }
    final byGroup = [for (final g in const ['network', 'turn', 'server', 'peer']) if (groups[g] != null) '$g ${groups[g]}'].join(', ');
    final parts = [
      for (final e in entries.take(12))
        '${e.group}/${e.cause} ${e.secs}s${!e.done ? ' (not back)' : (e.route.isEmpty ? '' : ' (${e.route})')}',
    ];
    final more = entries.length > 12 ? ', +${entries.length - 12} more' : '';
    return '${entries.length} reconnect${entries.length == 1 ? '' : 's'}, $total s ($byGroup): ${parts.join(', ')}$more';
  }
}
