import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/backend.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/local_alarms.dart';
import '../../services/platform_caps.dart';
import '../../services/reminder_plan.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// Batch 4 (6.2, 04): when lesson reminders come, the alarm that rings even with no internet (Android), the ring
/// when a lesson starts, the sounds, and which emails come.
class ReminderSettingsScreen extends StatefulWidget {
  const ReminderSettingsScreen({super.key, this.initial});

  /// For tests: start from these settings instead of loading them.
  final ReminderSettings? initial;

  @override
  State<ReminderSettingsScreen> createState() => _ReminderSettingsScreenState();
}

class _ReminderSettingsScreenState extends State<ReminderSettingsScreen> {
  ReminderSettings _s = const ReminderSettings();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      _s = widget.initial!;
      _loading = false;
    } else {
      LocalAlarms.load(force: true).then((s) {
        if (!mounted) return;
        setState(() {
          _s = s;
          _loading = false;
        });
      });
    }
  }

  Future<void> _save(Map<String, dynamic> changes, ReminderSettings optimistic) async {
    final before = _s;
    setState(() {
      _s = optimistic;
      _saving = true;
    });
    if (widget.initial != null) {
      setState(() => _saving = false);
      return; // tests: nothing is sent
    }
    final app = context.read<AppState>();
    if (!app.live) {
      setState(() => _saving = false);
      return;
    }
    try {
      final s = await LocalAlarms.save(changes);
      if (mounted) setState(() => _s = s);
      await LocalAlarms.plan(app.role == UserRole.tutor ? app.tutorLessons : app.lessons, ar: app.locale.languageCode == 'ar');
    } catch (e) {
      if (mounted) setState(() => _s = before);
      app.say(Backend.errorText(e), bad: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggleMinute(int m, bool on) {
    final list = [..._s.minutes];
    if (on) {
      if (list.length >= 4) {
        toast(context, context.isAr ? 'اختر 4 أوقات تذكير على الأكثر' : 'Pick at most 4 reminder times', icon: Icons.info_outline_rounded);
        return;
      }
      list.add(m);
    } else {
      list.remove(m);
    }
    list.sort((a, b) => b.compareTo(a));
    _save({'minutes': list}, _s.copyWith(minutes: list));
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.text2)),
      );

  Widget _sound(String key, String label, String value, void Function(String) set) {
    final ar = context.isAr;
    return ListTile(
      key: Key(key),
      title: Text(label),
      trailing: DropdownButton<String>(
        value: _s.sounds.contains(value) ? value : _s.sounds.first,
        underline: const SizedBox.shrink(),
        items: [for (final s in _s.sounds) DropdownMenuItem(value: s, child: Text(soundLabel(s, ar)))],
        onChanged: _saving ? null : (v) => v == null ? null : set(v),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'التذكير والأصوات والبريد' : 'Reminders, sounds and emails')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              _head(ar ? 'متى يصلك التذكير قبل الدرس (حتى 4 أوقات)' : 'When reminders come before a lesson (up to 4)'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final m in _s.choices)
                    FilterChip(
                      key: Key('remind-$m'),
                      label: Text(reminderLabel(m, ar)),
                      selected: _s.minutes.contains(m),
                      onSelected: _saving ? null : (v) => _toggleMinute(m, v),
                    ),
                ]),
              ),
              if (_s.minutes.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(ar ? 'لن يصلك أي تذكير قبل الدروس.' : 'You will get no reminders before lessons.',
                      style: const TextStyle(color: AppColors.text3)),
                ),
              if (Caps.android)
                SwitchListTile(
                  key: const Key('alarm-on'),
                  value: _s.alarmOn,
                  onChanged: _saving ? null : (v) => _save({'alarm_on': v}, _s.copyWith(alarmOn: v)),
                  title: Text(ar ? 'منبّه يرن حتى دون إنترنت' : 'An alarm that rings even offline'),
                  subtitle: Text(ar
                      ? 'يحفظه الهاتف عند فتح درس؛ بعد إعادة تشغيل الهاتف افتح درس مرة'
                      : 'The phone keeps it when Dars opens; after a phone restart, open Dars once'),
                ),
              if (!Caps.android)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Text(ar ? 'على الكمبيوتر والمتصفح يرن التذكير ودرس مفتوح.' : 'On a computer or in a browser, reminders ring while Dars is open.',
                      style: const TextStyle(color: AppColors.text3)),
                ),
              SwitchListTile(
                key: const Key('start-ring'),
                value: _s.startRing,
                onChanged: _saving ? null : (v) => _save({'start_ring': v}, _s.copyWith(startRing: v)),
                title: Text(ar ? 'رنين عند بدء الدرس' : 'Ring when the lesson starts'),
                subtitle: Text(ar ? 'يرن هاتفك وهاتف الطرف الآخر في موعد الدرس' : 'Your phone and the other person\'s ring at the lesson time'),
              ),
              if (Caps.android) ...[
                _head(ar ? 'الأصوات (من أصوات هاتفك)' : 'Sounds (your phone\'s own)'),
                _sound('alarm-sound', ar ? 'صوت التذكير' : 'Reminder alarm', _s.alarmSound,
                    (v) => _save({'alarm_sound': v}, _s.copyWith(alarmSound: v))),
                _sound('ring-sound', ar ? 'رنين بدء الدرس والنكز' : 'Lesson start and nudges', _s.ringSound,
                    (v) => _save({'ring_sound': v}, _s.copyWith(ringSound: v))),
              ],
              _head(ar ? 'البريد الإلكتروني' : 'Email'),
              if (!_s.emailEnabled || !_s.hasEmail)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Text(
                    !_s.emailEnabled
                        ? (ar ? 'رسائل البريد غير مفعّلة بعد في درس.' : 'Emails are not switched on in Dars yet.')
                        : (ar ? 'أضف بريدك في الملف الشخصي لتصلك الرسائل.' : 'Add your email in your profile to get emails.'),
                    style: const TextStyle(color: AppColors.text3),
                  ),
                ),
              SwitchListTile(
                key: const Key('email-lessons'),
                value: _s.emailLessons,
                onChanged: _saving ? null : (v) => _save({'email_lessons': v}, _s.copyWith(emailLessons: v)),
                title: Text(ar ? 'الحجز والنقل والإلغاء' : 'Bookings, moves and cancellations'),
              ),
              SwitchListTile(
                key: const Key('email-reminders'),
                value: _s.emailReminders,
                onChanged: _saving ? null : (v) => _save({'email_reminders': v}, _s.copyWith(emailReminders: v)),
                title: Text(ar ? 'التذكير (ساعة فأكثر قبل الدرس)' : 'Reminders (an hour or more before)'),
              ),
              SwitchListTile(
                key: const Key('email-weekly'),
                value: _s.emailWeekly,
                onChanged: _saving ? null : (v) => _save({'email_weekly': v}, _s.copyWith(emailWeekly: v)),
                title: Text(ar ? 'ملخص أسبوعي لولي الأمر' : 'Weekly summary for parents'),
              ),
              const SizedBox(height: 24),
            ]),
    );
  }
}
