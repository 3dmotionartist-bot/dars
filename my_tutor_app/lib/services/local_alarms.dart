import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../data/backend.dart';
import '../data/models.dart';
import 'batch4_backend.dart';
import 'desktop_shell.dart';
import 'platform_caps.dart';
import 'reminder_plan.dart';
import 'ringer.dart';
import 'ringer_web_stub.dart' if (dart.library.js_interop) 'ringer_web.dart' as web;

/// Batch 4 (6.2, 12.1): the alarms before each lesson and the ring for a nudge or a lesson that starts now.
/// Android: the phone rings by itself at the planned times (no internet needed; android_src/LessonAlarm.kt).
/// Windows and the web: while Dars is open, it rings at those times (a closed tab or app cannot).
class LocalAlarms {
  static const _ch = MethodChannel('dars/ring');
  static ReminderSettings settings = const ReminderSettings();
  static bool _loaded = false;
  static final List<Timer> _timers = [];

  static Future<ReminderSettings> load({bool force = false}) async {
    if (_loaded && !force) return settings;
    try {
      settings = await Backend.I.myReminderSettings();
      _loaded = true;
    } catch (_) {}
    return settings;
  }

  static Future<ReminderSettings> save(Map<String, dynamic> changes) async {
    settings = await Backend.I.setReminderSettings(changes);
    _loaded = true;
    return settings;
  }

  /// Plans the alarms of the coming week again (after the lessons load, a booking or a change of settings).
  static Future<int> plan(List<Lesson> lessons, {required bool ar}) async {
    await load();
    final list = planAlarms(lessons, settings, DateTime.now(), ar: ar);
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    if (Caps.android) {
      try {
        return await _ch.invokeMethod<int>('scheduleAlarms', {
              'alarms': list.map((a) => a.toMap()).toList(),
              'sound': settings.alarmSound,
              'ring_sound': settings.ringSound,
            }) ??
            0;
      } catch (_) {
        return 0;
      }
    }
    final now = DateTime.now();
    for (final a in list) {
      final wait = a.at.difference(now);
      if (wait > const Duration(days: 2)) continue; // timers in an open tab: the next two days are enough
      _timers.add(Timer(wait, () => alert(title: a.title, body: a.body, key: '${a.lessonId}${a.kind}', open: 'lessons')));
    }
    return _timers.length;
  }

  static Future<void> cancel() async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _loaded = false;
    settings = const ReminderSettings();
    if (!Caps.android) return;
    try {
      await _ch.invokeMethod('cancelAlarms');
    } catch (_) {}
  }

  /// Rings now with the person's sound (a nudge, the start of a lesson, a planned alarm in an open tab).
  static Future<void> alert({required String title, required String body, String key = '', String open = 'notifications', String? sound}) async {
    if (Caps.desktop) {
      if (DesktopShell.I.dnd) return;
      SystemSound.play(SystemSoundType.alert);
      Timer(const Duration(milliseconds: 900), () => SystemSound.play(SystemSoundType.alert));
      Timer(const Duration(milliseconds: 1800), () => SystemSound.play(SystemSoundType.alert));
      return DesktopShell.I.toast(title, body);
    }
    if (kIsWeb) {
      try {
        web.ring(title, body);
        Timer(const Duration(seconds: 6), web.stop);
      } catch (_) {}
      return;
    }
    if (Caps.android) {
      try {
        await _ch.invokeMethod('alert', {
          'title': title,
          'body': body,
          'key': key,
          'open': open,
          'sound': sound ?? settings.ringSound,
        });
        return;
      } catch (_) {}
    }
    await Ringer.notify(title: title, body: body);
  }
}
