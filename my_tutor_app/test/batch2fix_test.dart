import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/screens/shared/live_call_screen.dart';
import 'package:my_tutor_app/services/app_font.dart';
import 'package:my_tutor_app/services/call_window.dart';
import 'package:my_tutor_app/theme.dart';
import 'package:my_tutor_app/widgets/common.dart';

// Batch 2-fix: calls closed = a clear message that stays; the call screen never waits for ever.
void main() {
  testWidgets('the calls-closed message stays until OK', (t) async {
    final w = CallWindow.fromJson({'allowed': false, 'anytime': false, 'next_starts_at': DateTime(2026, 12, 11, 15).toIso8601String()});
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showNotice(context, title: 'Calls are closed now', text: callsClosedText(w, ar: false, now: DateTime(2026, 12, 11, 14))),
            child: const Text('call'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('call'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('notice-dialog')), findsOneWidget);
    expect(find.text('Calls are closed now'), findsOneWidget);
    expect(find.textContaining('3:00 PM'), findsOneWidget);
    await t.pump(const Duration(seconds: 10)); // a bar would be gone by now
    expect(find.byKey(const Key('notice-dialog')), findsOneWidget);
    await t.tap(find.byKey(const Key('notice-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('notice-dialog')), findsNothing);
  });

  test('"preparing" gives up after 30 seconds', () {
    expect(callStartTimeoutSeconds, 30);
  });

  test('the other bundled font draws the signs the main font lacks (→ ✓)', () {
    final before = AppFont.family;
    AppFont.family = 'Tajawal';
    expect(AppFont.fallback, ['IBMPlexSansArabic']);
    // Build 83: the colour emoji fonts come after it.
    expect(buildTheme().textTheme.bodyMedium?.fontFamilyFallback, ['IBMPlexSansArabic', ...emojiFontFallback]);
    AppFont.family = 'IBMPlexSansArabic';
    expect(AppFont.fallback, ['Tajawal']);
    AppFont.family = before;
  });
}
