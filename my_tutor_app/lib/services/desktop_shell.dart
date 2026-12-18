import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show Alignment, Rect, Size, VoidCallback;
import 'package:local_notifier/local_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'desktop_io.dart';
import 'desktop_rules.dart';
import 'platform_caps.dart';

/// Batch 2 (11.1–11.3): the Windows app's tray icon, Windows notifications and incoming-call corner window.
/// Everything here does nothing outside the Windows app (phone app, web app, tests).
class DesktopShell with WindowListener, TrayListener {
  DesktopShell._();
  static final DesktopShell I = DesktopShell._();

  static const _dndKey = 'dars_desk_dnd';
  static const _autoKey = 'dars_desk_autostart';

  bool _ready = false;
  bool _quitting = false;
  bool _ar = true;
  int _unread = -1;

  /// The Dars window is on screen and in use.
  bool focused = true;

  /// "Do not disturb" from the tray menu: no Windows notifications and no ringing (calls become missed calls).
  bool dnd = false;

  /// "Start Dars when the computer starts".
  bool startWithWindowsOn = false;

  /// A Windows notification was clicked: open what it is about (set by the app state).
  void Function(Map<String, dynamic> data)? onOpen;

  /// The window or the tray changed something the app shows (do-not-disturb, autostart).
  VoidCallback? onChanged;

  /// Launch fixes: a call or lesson is running (set by the app state).
  bool Function()? inCall;

  /// Launch fixes: asks "Leave the lesson?" in the app (set by the app state).
  Future<CallCloseChoice> Function()? askLeaveCall;

  /// Launch fixes: ends the running call (set by the app state).
  VoidCallback? leaveCall;

  bool _callShown = false;
  bool _asking = false;

  bool get ready => _ready;

  /// Called once from main(), before the app starts. [args]: the command line ("--tray" at Windows sign-in).
  Future<void> init(List<String> args) async {
    if (!Caps.desktop) return;
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      await windowManager.setPreventClose(true); // closing the window keeps Dars in the tray
      if (startedInTray(args)) {
        focused = false;
        await windowManager.hide();
      }
      final p = await SharedPreferences.getInstance();
      dnd = p.getBool(_dndKey) ?? false;
      startWithWindowsOn = p.getBool(_autoKey) ?? false;
      trayManager.addListener(this);
      _ready = true;
      await _setTray(force: true);
    } catch (e) {
      debugPrint('[dars-desk] window/tray: $e');
    }
    try {
      await localNotifier.setup(appName: 'Dars', shortcutPolicy: ShortcutPolicy.requireCreate);
    } catch (e) {
      debugPrint('[dars-desk] notifications: $e');
    }
  }

  // ---- tray ----

  /// Unread messages + notifications (red dot and tooltip) and the app language (menu texts).
  void setUnread(int n, {required bool ar}) {
    if (!_ready) return;
    final langChanged = ar != _ar;
    _ar = ar;
    if (n == _unread && !langChanged) return;
    unawaited(_setTray(unread: n, force: langChanged));
  }

  Future<void> _setTray({int? unread, bool force = false}) async {
    final n = unread ?? (_unread < 0 ? 0 : _unread);
    final iconChanged = force || _unread < 0 || (n > 0) != (_unread > 0);
    _unread = n;
    try {
      if (iconChanged) await trayManager.setIcon(trayIconFor(n, inCall: _callShown));
      await trayManager.setToolTip(trayTip(n, ar: _ar, inCall: _callShown));
      if (force) await _setMenu();
    } catch (e) {
      debugPrint('[dars-desk] tray: $e');
    }
  }

  Future<void> _setMenu() => trayManager.setContextMenu(Menu(items: [
        for (final m in trayMenu(ar: _ar, dnd: dnd)) ...[
          if (m.key == 'quit') MenuItem.separator(),
          MenuItem(key: m.key, label: m.label),
        ],
      ]));

  @override
  void onTrayIconMouseDown() => unawaited(showWindow());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        unawaited(showWindow());
      case 'dnd':
        unawaited(setDnd(!dnd));
      case 'quit':
        unawaited(quit());
    }
  }

  Future<void> setDnd(bool on) async {
    dnd = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_dndKey, on);
      await _setMenu();
    } catch (_) {}
    onChanged?.call();
  }

  /// Tray → Quit: Dars really ends (nothing can ring on this computer until it is opened again).
  Future<void> quit() async {
    _quitting = true;
    try {
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
      await windowManager.destroy();
    } catch (_) {}
  }

  // ---- window ----

  Future<void> showWindow() async {
    if (!_ready) return;
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      if (_maximizeOnShow) {
        _maximizeOnShow = false;
        await windowManager.maximize();
      }
      await windowManager.focus();
      focused = true;
    } catch (_) {}
  }

  @override
  void onWindowClose() {
    if (_quitting) return;
    if (closeAction(inCall: inCall?.call() ?? false) == CloseAction.askAboutCall && askLeaveCall != null) {
      unawaited(_closeDuringCall());
      return;
    }
    focused = false;
    unawaited(windowManager.hide());
  }

  /// Launch fixes (test 1c: X during a lesson hid Dars with the call, camera and mic still on, no message).
  Future<void> _closeDuringCall() async {
    if (_asking) return;
    _asking = true;
    try {
      final choice = await askLeaveCall!();
      switch (choice) {
        case CallCloseChoice.leave:
          leaveCall?.call();
          focused = false;
          await windowManager.hide();
        case CallCloseChoice.keepInBackground:
          focused = false;
          await windowManager.hide();
          await setCallInTray(true);
          await toast(_ar ? 'الدرس مستمر' : 'Your lesson is still on',
              _ar ? 'الكاميرا والميكروفون يعملان. اضغط هنا أو على أيقونة درس للعودة.' : 'Camera and microphone are on. Click here or the Dars icon to return.');
        case CallCloseChoice.cancel:
          break;
      }
    } catch (e) {
      debugPrint('[dars-desk] close during call: $e');
    } finally {
      _asking = false;
    }
  }

  /// Launch fixes: the tray shows a running call (green dot, "call in progress" tip) — set when the call goes
  /// to the background, cleared when it ends.
  Future<void> setCallInTray(bool on) async {
    if (!_ready || _callShown == on) return;
    _callShown = on;
    try {
      await trayManager.setIcon(trayIconFor(_unread < 0 ? 0 : _unread, inCall: on));
      await trayManager.setToolTip(trayTip(_unread < 0 ? 0 : _unread, ar: _ar, inCall: on));
    } catch (e) {
      debugPrint('[dars-desk] tray call: $e');
    }
  }

  @override
  void onWindowFocus() => focused = true;

  @override
  void onWindowBlur() => focused = false;

  @override
  void onWindowMinimize() => focused = false;

  // ---- start with Windows ----

  /// First sign-in on this computer: on for tutors, off for students. Later: the user's own choice, written
  /// again each start (the path of Dars.exe is the same after an update).
  Future<void> applyAutostartDefault({required bool tutor}) async {
    if (!_ready) return;
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getBool(_autoKey);
      if (saved == null) {
        await setStartWithWindowsPref(startWithWindowsDefault(tutor: tutor));
      } else if (saved) {
        await setStartWithWindows(true, command: autostartCommand(darsExecutable()));
      }
    } catch (_) {}
  }

  Future<void> setStartWithWindowsPref(bool on) async {
    startWithWindowsOn = on;
    onChanged?.call();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_autoKey, on);
    } catch (_) {}
    await setStartWithWindows(on, command: autostartCommand(darsExecutable()));
  }

  // ---- Windows notifications ----

  int _seq = 0;

  /// A Windows notification; clicking it opens Dars on [data] (chat, lesson…).
  Future<void> toast(String title, String body, {Map<String, dynamic> data = const {}}) async {
    if (!Caps.desktop || dnd) return;
    try {
      final n = LocalNotification(identifier: 'dars-${DateTime.now().millisecondsSinceEpoch}-${_seq++}', title: title, body: body);
      n.onClick = () {
        unawaited(showWindow());
        onOpen?.call(data);
      };
      await n.show();
    } catch (e) {
      debugPrint('[dars-desk] toast: $e');
    }
  }

  // ---- incoming call: small always-on-top window in the corner ----

  LocalNotification? _callToast;
  Rect? _savedBounds;
  bool _wasMax = false;
  bool _wasVisible = true;
  bool _inCorner = false;

  /// Build 83: the window was maximized before a call rang while it waited in the tray. Maximizing a hidden
  /// window shows it, so it is maximized again only when it is opened next.
  bool _maximizeOnShow = false;

  /// Build 83 (Decline in the corner window opened the full Dars window): the corner window's steps run one
  /// after the other, so "call ended" never runs in the middle of "call rings" (which then showed the window
  /// again, full size).
  Future<void> _cornerSteps = Future<void>.value();

  Future<void> _inOrder(Future<void> Function() step) {
    final next = _cornerSteps.then((_) => step()).catchError((Object e) => debugPrint('[dars-desk] call window: $e'));
    _cornerSteps = next;
    return next;
  }

  Future<void> callCorner({
    required String who,
    required bool video,
    required bool ar,
    required VoidCallback onAnswer,
    required VoidCallback onDecline,
  }) async {
    if (!_ready) return;
    var ended = false;
    await _inOrder(() async {
      try {
        if (!_inCorner) {
          _wasVisible = await windowManager.isVisible() && !await windowManager.isMinimized();
          _wasMax = await windowManager.isMaximized();
          _savedBounds = await windowManager.getBounds();
          _inCorner = true;
        }
        if (await windowManager.isMinimized()) await windowManager.restore();
        if (await windowManager.isMaximized()) await windowManager.unmaximize();
        await windowManager.setAlwaysOnTop(true);
        await windowManager.setSize(const Size(380, 300));
        await windowManager.setAlignment(Alignment.bottomRight);
        await windowManager.show();
        // Build 83 (the first press of Answer did nothing): the corner window takes the focus, so the first
        // click is a press on its button and not the click that activates the window.
        await windowManager.focus();
        focused = true;
      } catch (e) {
        debugPrint('[dars-desk] call window: $e');
      }
      ended = !_inCorner;
    });
    if (ended) return; // answered or declined while the window was moving
    try {
      final n = LocalNotification(
        identifier: 'dars-call-${DateTime.now().millisecondsSinceEpoch}',
        title: who,
        body: video ? (ar ? 'مكالمة فيديو واردة' : 'Incoming video call') : (ar ? 'مكالمة صوتية واردة' : 'Incoming voice call'),
        actions: [
          LocalNotificationAction(text: ar ? 'رد' : 'Answer'),
          LocalNotificationAction(text: ar ? 'رفض' : 'Decline'),
        ],
      );
      var acted = false;
      n.onClickAction = (i) {
        acted = true;
        if (i == 0) {
          onAnswer();
        } else {
          onDecline();
        }
      };
      // Build 83: a click on the notification's Decline must not also open the window.
      n.onClick = () {
        if (!acted) unawaited(showWindow());
      };
      _callToast = n;
      await n.show();
    } catch (e) {
      debugPrint('[dars-desk] call notification: $e');
    }
  }

  /// The call stopped ringing: the window goes back to where it was (or the call screen, when answered).
  /// Declined or missed while Dars waited in the tray: it stays in the tray.
  Future<void> callCornerEnd({required bool answered}) async {
    final t = _callToast;
    _callToast = null;
    if (t != null) {
      try {
        await t.close();
      } catch (_) {}
    }
    if (!_ready) return;
    await _inOrder(() async {
      if (!_inCorner) return;
      _inCorner = false;
      try {
        await windowManager.setAlwaysOnTop(false);
        final backToTray = cornerEndsInTray(answered: answered, wasVisible: _wasVisible);
        if (backToTray) {
          // hidden first, so restoring the size and place never shows the full window
          focused = false;
          await windowManager.hide();
        }
        final b = _savedBounds;
        if (b != null) await windowManager.setBounds(b);
        if (_wasMax) {
          if (backToTray) {
            _maximizeOnShow = true;
          } else {
            await windowManager.maximize();
          }
        }
        if (answered) await showWindow();
      } catch (e) {
        debugPrint('[dars-desk] call window end: $e');
      }
    });
  }
}
