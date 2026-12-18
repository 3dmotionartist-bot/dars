/// Batch 2 (11.1–11.3): the choices the Windows app makes about the tray, Windows notifications and the
/// incoming-call window. Plain functions, so they are unit-tested without a Windows computer.
library;

/// What a Windows notification would be about.
enum DeskEvent { message, notification, reminder, call, missedCall }

/// Should this event show a Windows notification?
/// [focused]: the Dars window is on screen and in use (then the app shows it itself).
/// [dnd]: "Do not disturb" from the tray menu. Windows' own Focus mode is applied by Windows itself.
bool deskToastAllowed(
  DeskEvent e, {
  required bool focused,
  required bool dnd,
  bool messagesOn = true,
  bool callsOn = true,
  bool remindersOn = true,
  bool chatMuted = false,
}) {
  if (dnd) return false;
  if (focused && e != DeskEvent.call) return false;
  return switch (e) {
    DeskEvent.message => messagesOn && !chatMuted,
    DeskEvent.reminder => remindersOn,
    DeskEvent.call || DeskEvent.missedCall => callsOn,
    DeskEvent.notification => true,
  };
}

/// Does an incoming call ring on this computer (sound + corner window)? With "Do not disturb" on it only
/// leaves a missed-call notice; with "Calls" switched off it rings only while Dars is on screen.
bool deskRingAllowed({required bool dnd, required bool callsOn, required bool focused}) => !dnd && (callsOn || focused);

/// "Start Dars when the computer starts": on for tutors (students' calls reach them), off for students.
bool startWithWindowsDefault({required bool tutor}) => tutor;

/// The command Windows runs at sign-in: Dars starts hidden in the tray.
String autostartCommand(String exe) => '"$exe" --tray';

/// Dars was started by Windows at sign-in (stays in the tray, no window).
bool startedInTray(List<String> args) => args.contains('--tray');

/// The tray icon: green dot during a call or lesson (Launch fixes), red dot while something is unread.
String trayIconFor(int unread, {bool inCall = false}) =>
    inCall ? 'assets/tray/tray_call.ico' : (unread > 0 ? 'assets/tray/tray_unread.ico' : 'assets/tray/tray.ico');

/// The text shown when the mouse is over the tray icon.
String trayTip(int unread, {required bool ar, bool inCall = false}) {
  if (inCall) return ar ? 'درس — مكالمة جارية (اضغط للعودة)' : 'Dars — call in progress (click to return)';
  if (unread <= 0) return ar ? 'درس' : 'Dars';
  final n = unread > 99 ? '99+' : '$unread';
  return ar ? 'درس — $n غير مقروء' : 'Dars — $n unread';
}

/// The tray menu: Open Dars · Do not disturb (✓ when on) · Quit.
List<({String key, String label})> trayMenu({required bool ar, required bool dnd}) => [
      (key: 'open', label: ar ? 'فتح درس' : 'Open Dars'),
      (key: 'dnd', label: '${dnd ? '✓ ' : ''}${ar ? 'عدم الإزعاج' : 'Do not disturb'}'),
      (key: 'quit', label: ar ? 'إنهاء درس' : 'Quit Dars'),
    ];

/// "Answered on another device": the same account answered this call on its other phone / computer.
/// [payload] is the broadcast as the realtime client hands it over (the body may sit under 'payload').
bool pickedUpElsewhere(Object? payload, {required String? me, required String myDevice}) {
  if (payload is! Map || me == null || me.isEmpty) return false;
  final inner = payload['payload'];
  final body = inner is Map ? inner : payload;
  final by = '${body['by'] ?? ''}';
  final device = '${body['device'] ?? ''}';
  return by == me && device.isNotEmpty && device != myDevice;
}

/// One lesson, as far as reminders are concerned.
typedef DeskLesson = ({String id, DateTime start, int minutes});

/// Lessons to remind about now: starting within [lead], or already running, and not reminded before.
/// Called when Dars starts and after every reload, so a reminder that fell while the computer was off is
/// shown once when Dars starts ("Your lesson started at 18:00").
List<DeskLesson> lessonsToRemind(List<DeskLesson> lessons, DateTime now, Set<String> shown,
    {Duration lead = const Duration(minutes: 15)}) {
  return [
    for (final l in lessons)
      if (!shown.contains(l.id) &&
          !now.isBefore(l.start.subtract(lead)) &&
          now.isBefore(l.start.add(Duration(minutes: l.minutes))))
        l,
  ];
}

String _two(int n) => n.toString().padLeft(2, '0');

/// The reminder's text: "Lesson at 18:00 (in 12 minutes)" or "Your lesson started at 18:00".
({String title, String body}) reminderText(DeskLesson l, DateTime now, {required bool ar, String subject = ''}) {
  final hm = '${_two(l.start.hour)}:${_two(l.start.minute)}';
  final what = subject.isEmpty ? '' : ' — $subject';
  if (!now.isBefore(l.start)) {
    return (
      title: ar ? 'بدأ درسك' : 'Your lesson has started',
      body: ar ? 'بدأ الدرس الساعة $hm$what' : 'The lesson started at $hm$what',
    );
  }
  final mins = (l.start.difference(now).inSeconds + 59) ~/ 60; // rounded up
  return (
    title: ar ? 'درس قريب' : 'Lesson soon',
    body: ar ? 'الدرس الساعة $hm (بعد $mins دقيقة)$what' : 'Lesson at $hm (in $mins min)$what',
  );
}

/// Launch fixes (test 1c): what closing the window (X) does. Outside a call it hides Dars in the tray as before;
/// during a call or lesson it first asks "Leave the lesson?" (camera and microphone stay on otherwise).
enum CloseAction { hideToTray, askAboutCall }

CloseAction closeAction({required bool inCall}) => inCall ? CloseAction.askAboutCall : CloseAction.hideToTray;

/// The answer to "Leave the lesson?".
enum CallCloseChoice { leave, keepInBackground, cancel }

/// Build 83: after a call rang in the corner window, does Dars go back to the tray? Yes when it was not on
/// screen before the call and the call was declined or missed (test: Decline opened the full window).
bool cornerEndsInTray({required bool answered, required bool wasVisible}) => !answered && !wasVisible;

/// Build 83: the corner window's buttons act on the press itself (the first press on a window that was not
/// active could lose its release). Phones and the web keep acting on a full tap.
bool actOnPointerDown({required bool desktop}) => desktop;
