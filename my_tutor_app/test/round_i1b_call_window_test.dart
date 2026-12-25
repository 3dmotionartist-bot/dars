import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/services/call_window.dart';

void main() {
  final now = DateTime(2026, 12, 2, 10, 0);

  group('Round I1b (1.2): the call buttons follow the server\'s answer', () {
    test('reads the server answer', () {
      final w = CallWindow.fromJson({
        'allowed': false,
        'anytime': false,
        'lesson_id': null,
        'ends_at': null,
        'grace_minutes': 10,
        'next_starts_at': '2026-12-02T15:00:00+00:00',
      });
      expect(w.allowed, isFalse);
      expect(w.nextStartsAt, DateTime.utc(2026, 12, 2, 15).toLocal());
    });

    test('before the first answer (or an old server) the buttons work as before', () {
      expect(CallWindow.unknown.allowed, isTrue);
      expect(CallWindow.unknown.nextChange(now), isNull);
    });

    test('the screen re-checks when the next lesson starts', () {
      final start = now.add(const Duration(hours: 2));
      expect(CallWindow(allowed: false, nextStartsAt: start).nextChange(now), start);
    });

    test('and when the running lesson closes (end + grace)', () {
      final end = now.add(const Duration(minutes: 30));
      expect(CallWindow(allowed: true, endsAt: end, graceMinutes: 10).nextChange(now), end.add(const Duration(minutes: 10)));
    });

    test('"Any time" never changes by itself', () {
      expect(const CallWindow(allowed: true, anytime: true).nextChange(now), isNull);
    });
  });

  group('Round I1b (1.2): the grey button explains when calls open', () {
    test('with the next lesson today', () {
      final w = CallWindow(allowed: false, nextStartsAt: DateTime(2026, 12, 2, 18, 30));
      expect(callsClosedText(w, ar: false, now: now), 'Calls open at the lesson time. Next lesson: today 6:30 PM');
      expect(callsClosedText(w, ar: true, now: now), 'المكالمات تُفتح في وقت الدرس. الدرس القادم: اليوم 6:30 م');
    });
    test('tomorrow and later', () {
      expect(callsClosedText(CallWindow(allowed: false, nextStartsAt: DateTime(2026, 12, 3, 9, 5)), ar: false, now: now),
          'Calls open at the lesson time. Next lesson: tomorrow 9:05 AM');
      expect(callsClosedText(CallWindow(allowed: false, nextStartsAt: DateTime(2026, 12, 9, 9, 5)), ar: false, now: now),
          'Calls open at the lesson time. Next lesson: 2026-12-09 9:05 AM');
    });
    test('no booked lesson', () {
      expect(callsClosedText(const CallWindow(allowed: false), ar: false, now: now),
          'Calls open at the lesson time. You have no upcoming lesson with this person.');
    });
    test('the notice in the call when the lesson time is over', () {
      expect(lessonEndedText(10, ar: false), 'The lesson time is over. The call will close in 10 minutes.');
    });
  });

  group('Round I1b (1.2): wired into the chat and the call', () {
    test('chat buttons are grey outside the lesson and re-checked every minute', () {
      final s = File('lib/screens/shared/chat_screen.dart').readAsStringSync();
      expect(s.contains("_app.chatCallWindow(widget.conversation.id)"), isTrue);
      expect(s.contains('_loadCalls(); // re-checked every minute'), isTrue);
      expect(s.contains('_calls.allowed ? AppColors.primary : AppColors.text3'), isTrue);
    });
    test('a call or meeting link is checked again just before it is sent', () {
      final s = File('lib/state/app_state.dart').readAsStringSync();
      expect(s.contains('if (!await _callsOpen(c)) return;'), isTrue);
      expect(s.contains('if (!await _callsOpen(c)) return null;'), isTrue);
      expect(s.contains("_b.rpc('chat_call_allowed', {'p_conversation': conversationId})"), isTrue);
    });
    test('the call is not dropped at the lesson end: a notice, then it closes after the grace', () {
      final s = File('lib/screens/shared/live_call_screen.dart').readAsStringSync();
      expect(s.contains('widget.callWindow?.then(_watchLessonEnd'), isTrue);
      expect(s.contains('lessonEndedText('), isTrue);
      expect(s.contains('if (mounted && !_closing) _hangUp();'), isTrue);
    });
    test('"Join lesson" is unchanged (lesson rooms are not limited)', () {
      final s = File('lib/state/app_state.dart').readAsStringSync();
      expect(s.contains("if (!live || room.startsWith('lesson-')) return null;"), isTrue);
    });
  });
}
