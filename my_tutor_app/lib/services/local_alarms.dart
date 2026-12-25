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
  /// Session 1 (6): "lessonId|kind" of the alarms this phone rings by itself (Android), so the open app
  /// doesn't ring a second time for the same thing.
  static final Set<String> _planned = {};
  static bool plannedHere(String lessonId, String kind) => _planned.contains('$lessonId|$kind');
  /// Session 1 (6): opens the Join box when a lesson's start time comes in an open tab or window.
  static void Function(String lessonId)? onStart;

  /// Build 83: the person is inside this lesson right now (its room or call is open here): its start does not
  /// ring or open the Join box.
  static bool Function(String lessonId)? inLesson;

  /// Tester 18 Dec: the lesson the person joined on this device ('' = none). Android rang a lesson's alarms
  /// even with the person already in it; joining now cancels that lesson's alarms (and stops one that rings),
  /// and the phone skips them until the lesson ends or the person leaves (android_src/LessonAlarm.kt).
  static String _inLessonId = '';
  static List<Lesson> _lastLessons = const [];
  static bool _lastAr = true;
  static String get inLessonId => _inLessonId;

  /// The person opened this lesson's room or call here.
  static Future<void> enteredLesson(String lessonId, DateTime until) async {
    if (lessonId.isEmpty) return;
    _inLessonId = lessonId;
    _planned.removeWhere((k) => k.startsWith('$lessonId|'));
    if (!Caps.android) {
      // web and Windows: the open app's timers for this lesson are planned again without it
      if (_lastLessons.isNotEmpty) await plan(_lastLessons, ar: _lastAr);
      return;
    }
    try {
      await _ch.invokeMethod('inLesson', {'lesson_id': lessonId, 'until': until.millisecondsSinceEpoch});
    } catch (_) {}
  }

  /// The person left the lesson's room or call here.
  static Future<void> leftLesson() async {
    if (_inLessonId.isEmpty) return;
    _inLessonId = '';
    if (!Caps.android) return;
    try {
      await _ch.invokeMethod('leftLesson');
    } catch (_) {}
  }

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
    _lastLessons = lessons;
    _lastAr = ar;
    final list = planAlarms(lessons, settings, DateTime.now(), ar: ar, inLessonId: _inLessonId);
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _planned.clear();
    if (Caps.android) {
      _planned.addAll(list.map((a) => '${a.lessonId}|${a.kind}'));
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
      // The start ring in an open tab: the server's ring opens the Join box; this rings if that one doesn't come.
      _timers.add(Timer(wait, () {
        if (a.kind == 'start' && (inLesson?.call(a.lessonId) ?? false)) return;
        // Night session 24 Dec (5): a start alert says "starts in N minutes" if it fires early (a timer woken late
        // fires on time or after, so this only guards a changed clock)
        final txt = a.kind == 'start' ? lessonStartText(a.at, DateTime.now(), ar: _lastAr) : null;
        final early = txt != null && a.at.difference(DateTime.now()).inSeconds > 60;
        alert(title: early ? txt.title : a.title, body: early ? txt.body : a.body, key: '${a.lessonId}${a.kind}', open: 'lessons', sound: a.sound.isEmpty ? null : a.sound);
        if (a.kind == 'start') onStart?.call(a.lessonId);
      }));
    }
    return _timers.length;
  }

  static Future<void> cancel() async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _planned.clear();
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
