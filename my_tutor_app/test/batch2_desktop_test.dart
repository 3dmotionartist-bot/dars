import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/desktop_rules.dart';

// Batch 2 (11.1–11.3): the Windows app's tray, notification and incoming-call choices.
void main() {
  group('Windows notifications follow the switches', () {
    test('nothing while "Do not disturb" is on', () {
      for (final e in DeskEvent.values) {
        expect(deskToastAllowed(e, focused: false, dnd: true), isFalse, reason: '$e');
      }
    });

    test('nothing while Dars is on screen, except calls', () {
      expect(deskToastAllowed(DeskEvent.message, focused: true, dnd: false), isFalse);
      expect(deskToastAllowed(DeskEvent.notification, focused: true, dnd: false), isFalse);
      expect(deskToastAllowed(DeskEvent.reminder, focused: true, dnd: false), isFalse);
      expect(deskToastAllowed(DeskEvent.call, focused: true, dnd: false), isTrue);
    });

    test('messages: the "Messages" switch and muted chats', () {
      expect(deskToastAllowed(DeskEvent.message, focused: false, dnd: false), isTrue);
      expect(deskToastAllowed(DeskEvent.message, focused: false, dnd: false, messagesOn: false), isFalse);
      expect(deskToastAllowed(DeskEvent.message, focused: false, dnd: false, chatMuted: true), isFalse);
    });

    test('reminders and calls have their own switches', () {
      expect(deskToastAllowed(DeskEvent.reminder, focused: false, dnd: false, remindersOn: false), isFalse);
      expect(deskToastAllowed(DeskEvent.reminder, focused: false, dnd: false, messagesOn: false), isTrue);
      expect(deskToastAllowed(DeskEvent.missedCall, focused: false, dnd: false, callsOn: false), isFalse);
      expect(deskToastAllowed(DeskEvent.notification, focused: false, dnd: false, messagesOn: false), isTrue);
    });

    test('calls ring unless "Do not disturb"; with "Calls" off only while on screen', () {
      expect(deskRingAllowed(dnd: false, callsOn: true, focused: false), isTrue);
      expect(deskRingAllowed(dnd: true, callsOn: true, focused: true), isFalse);
      expect(deskRingAllowed(dnd: false, callsOn: false, focused: false), isFalse);
      expect(deskRingAllowed(dnd: false, callsOn: false, focused: true), isTrue);
    });
  });

  group('Tray and start with Windows', () {
    test('start with Windows: on for tutors, off for students', () {
      expect(startWithWindowsDefault(tutor: true), isTrue);
      expect(startWithWindowsDefault(tutor: false), isFalse);
    });

    test('Windows starts Dars hidden in the tray', () {
      expect(autostartCommand(r'C:\Users\a b\AppData\Local\Programs\Dars\Dars.exe'),
          r'"C:\Users\a b\AppData\Local\Programs\Dars\Dars.exe" --tray');
      expect(startedInTray(['--tray']), isTrue);
      expect(startedInTray(const []), isFalse);
    });

    test('red dot and count while something is unread', () {
      expect(trayIconFor(0), 'assets/tray/tray.ico');
      expect(trayIconFor(3), 'assets/tray/tray_unread.ico');
      expect(trayTip(0, ar: false), 'Dars');
      expect(trayTip(3, ar: false), 'Dars — 3 unread');
      expect(trayTip(250, ar: true), 'درس — 99+ غير مقروء');
    });

    test('tray menu: open · do not disturb (ticked when on) · quit', () {
      final off = trayMenu(ar: false, dnd: false);
      expect(off.map((m) => m.key), ['open', 'dnd', 'quit']);
      expect(off[1].label, 'Do not disturb');
      expect(trayMenu(ar: false, dnd: true)[1].label, '✓ Do not disturb');
      expect(trayMenu(ar: true, dnd: false)[0].label, 'فتح درس');
    });
  });

  group('Answered on another device', () {
    test('only the same account on another device stops the ringing', () {
      final p = {
        'payload': {'by': 'u1', 'device': 'laptop'}
      };
      expect(pickedUpElsewhere(p, me: 'u1', myDevice: 'phone'), isTrue);
      expect(pickedUpElsewhere(p, me: 'u1', myDevice: 'laptop'), isFalse); // our own message
      expect(pickedUpElsewhere(p, me: 'u2', myDevice: 'phone'), isFalse); // someone else answered
      expect(pickedUpElsewhere({'by': 'u1', 'device': 'laptop'}, me: 'u1', myDevice: 'phone'), isTrue);
      expect(pickedUpElsewhere({'by': 'u1'}, me: 'u1', myDevice: 'phone'), isFalse);
      expect(pickedUpElsewhere('x', me: 'u1', myDevice: 'phone'), isFalse);
      expect(pickedUpElsewhere(p, me: null, myDevice: 'phone'), isFalse);
    });
  });

  group('Reminders missed while the computer was off', () {
    final now = DateTime(2026, 12, 5, 18, 5);
    DeskLesson l(String id, DateTime start, [int minutes = 60]) => (id: id, start: start, minutes: minutes);

    test('running and soon-starting lessons, each once', () {
      final ls = [
        l('running', DateTime(2026, 12, 5, 18, 0)),
        l('soon', DateTime(2026, 12, 5, 18, 12)),
        l('later', DateTime(2026, 12, 5, 19, 0)),
        l('over', DateTime(2026, 12, 5, 16, 0)),
      ];
      expect(lessonsToRemind(ls, now, {}).map((x) => x.id), ['running', 'soon']);
      expect(lessonsToRemind(ls, now, {'running'}).map((x) => x.id), ['soon']);
      expect(lessonsToRemind(ls, now, {}, lead: const Duration(minutes: 5)).map((x) => x.id), ['running']);
    });

    test('texts', () {
      final started = reminderText(l('a', DateTime(2026, 12, 5, 18, 0)), now, ar: false, subject: 'Maths');
      expect(started.title, 'Your lesson has started');
      expect(started.body, 'The lesson started at 18:00 — Maths');
      final soon = reminderText(l('b', DateTime(2026, 12, 5, 18, 15)), now, ar: true);
      expect(soon.title, 'درس قريب');
      expect(soon.body, 'الدرس الساعة 18:15 (بعد 10 دقيقة)');
    });
  });
}
