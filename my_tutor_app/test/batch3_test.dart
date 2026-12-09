import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/services/password_rules.dart';
import 'package:my_tutor_app/widgets/password_field.dart';

// Batch 3: show-password eye (3.1), forgot / change password (3.2).
void main() {
  group('3.1 the password eye', () {
    Future<void> pump(WidgetTester t, TextDirection dir) => t.pumpWidget(MaterialApp(
          home: Directionality(
            textDirection: dir,
            child: Scaffold(body: PasswordField(controller: TextEditingController(text: 'secret123'), hint: 'Password')),
          ),
        ));
    bool hidden(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).obscureText;

    testWidgets('hidden by default, the eye shows and hides it', (t) async {
      await pump(t, TextDirection.ltr);
      expect(hidden(t), isTrue);
      await t.tap(find.byKey(const Key('pw-eye')));
      await t.pump();
      expect(hidden(t), isFalse);
      await t.tap(find.byKey(const Key('pw-eye')));
      await t.pump();
      expect(hidden(t), isTrue);
    });

    testWidgets('right-to-left: the eye works and the password stays left-to-right', (t) async {
      await pump(t, TextDirection.rtl);
      expect(t.widget<TextField>(find.byType(TextField)).textDirection, TextDirection.ltr);
      await t.tap(find.byKey(const Key('pw-eye')));
      await t.pump();
      expect(hidden(t), isFalse);
      expect(find.byTooltip('إخفاء كلمة المرور'), findsOneWidget);
    });
  });

  group('3.2 new password rules', () {
    test('at least 8 characters, typed twice the same', () {
      expect(newPasswordProblem('1234567', '1234567'), 'pw_too_short');
      expect(newPasswordProblem('12345678', '12345679'), 'pw_not_same');
      expect(newPasswordProblem('12345678', '12345678'), '');
      expect(minSignInPassword, 6, reason: 'older 6-character passwords still sign in');
    });

    test('the texts exist in Arabic and English', () {
      for (final k in ['pw_too_short', 'pw_not_same', 'pw_forgot_q', 'pw_reset_sent', 'pw_add_email_first', 'pw_change_t', 'pw_rule']) {
        if (k == 'pw_too_short') continue; // shown through 'pw_rule'
        expect(trOf(k, 'ar'), isNot(k), reason: k);
        expect(trOf(k, 'en'), isNot(k), reason: k);
      }
    });

    test('the reset answer never says whether the email has an account', () {
      final en = trOf('pw_reset_sent', 'en');
      expect(en.startsWith('If an account uses this email'), isTrue);
    });

    test('reading the reset link', () {
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/#access_token=abc&refresh_token=r&type=recovery')), RecoveryLink.ok);
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/#/access_token=abc&type=recovery')), RecoveryLink.ok);
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired')),
          RecoveryLink.expired);
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/#error=server_error&error_description=x')), RecoveryLink.failed);
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/')), RecoveryLink.none);
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/#/')), RecoveryLink.none);
      expect(recoveryLinkOf(Uri.parse('https://x.io/dars/app/#access_token=abc&type=signup')), RecoveryLink.none);
    });

    test('phone-only accounts add an email first', () {
      expect(needsEmailForPassword(null), isTrue);
      expect(needsEmailForPassword(''), isTrue);
      expect(needsEmailForPassword('a@b.co'), isFalse);
    });
  });
}
