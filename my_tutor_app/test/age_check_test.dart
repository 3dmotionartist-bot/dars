// 24 Dec 2026 (owner session on build 103): age step for every account, server age check, home Join.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/l10n.dart';
import 'package:my_tutor_app/screens/student/lessons_screen.dart' show homeJoinOpen, homeJoinLeadMinutes;
import 'package:my_tutor_app/services/age_rules.dart';

String _src(String path) => File(path).readAsStringSync();
const _mig = '../my_tutor_backend/supabase/migrations/20261224000059_age_check.sql';

void main() {
  group('age rules (same as the server)', () {
    const y = 2026;
    test('students: under 13 refused, 13 and over allowed', () {
      expect(signUpAgeRefusal(UserRole.student, y - 12, thisYear: y), AgeRefusal.under13);
      expect(signUpAgeRefusal(UserRole.student, y - 13, thisYear: y), AgeRefusal.none);
      expect(signUpAgeRefusal(UserRole.student, y - 17, thisYear: y), AgeRefusal.none);
    });
    test('parents and tutors: adults only (18+)', () {
      for (final r in [UserRole.parent, UserRole.tutor]) {
        expect(signUpAgeRefusal(r, y - 10, thisYear: y), AgeRefusal.adultOnly);
        expect(signUpAgeRefusal(r, y - 18, thisYear: y), AgeRefusal.adultOnly);
        expect(signUpAgeRefusal(r, y - 19, thisYear: y), AgeRefusal.none);
      }
    });
    test('the year list covers 5 to 100 years ago', () {
      final ys = signUpYears(thisYear: y);
      expect(ys.first, y - 5);
      expect(ys.last, y - 100);
    });
  });

  group('sign-up flow (app and web)', () {
    test('the age step comes first for every account type, with no Skip', () {
      final welcome = _src('lib/screens/onboarding/welcome_screen.dart');
      expect(welcome, contains('builder: (_) => AgeScreen('));
      final age = _src('lib/screens/onboarding/age_screen.dart');
      expect(age, isNot(contains("tr('skip')")));
      expect(age, contains('app.noteSignUpRefusal(widget.role, no)'));
    });
    test('the year goes with the sign-up call; no new phone account without it', () {
      final b = _src('lib/data/backend.dart');
      expect(b, contains("if (birthYear != null) 'birth_year': birthYear"));
      expect(b, contains('shouldCreateUser: birthYear != null'));
    });
    test('an account without a year gives it before the wizard; the wizard has no year field', () {
      final login = _src('lib/screens/auth/login_screen.dart');
      expect(login, contains('if (app.live && app.birthYear == null)'));
      expect(_src('lib/screens/onboarding/student_wizard_screen.dart'), isNot(contains('DropdownButtonFormField<int>')));
    });
    test('texts exist in both languages', () {
      for (final k in ['age_step_t', 'age_step_sub', 'adult_only_t', 'adult_only_b']) {
        expect(trOf(k, 'ar'), isNot(k), reason: k);
        expect(trOf(k, 'en'), isNot(k), reason: k);
      }
    });
  });

  group('server (migration 059)', () {
    final sql = _src(_mig);
    test('the sign-up trigger refuses a missing or under-age year from the sign-in service', () {
      expect(sql, contains("(session_user = 'supabase_auth_admin' or"));
      expect(sql, contains("raise exception '%', why"));
      expect(sql, contains("when p_role in ('parent', 'tutor') and extract(year from now())::int - p_year <= 18"));
      expect(sql, contains('extract(year from now())::int - p_year <= 12'));
    });
    test('refusals keep no personal data and are capped', () {
      final i = sql.indexOf('create table if not exists signup_refusals');
      expect(i, greaterThan(0));
      final table = sql.substring(i, sql.indexOf(');', i));
      // no column for a person: only id, at, role, reason, source
      final cols = RegExp(r'^\s+(\w+)\s', multiLine: true).allMatches(table).map((m) => m.group(1)).toSet();
      expect(cols, {'id', 'at', 'role', 'reason', 'source'});
      expect(sql, contains(">= 20 then return"));
      expect(sql, contains('grant execute on function note_signup_refusal(text, text) to anon, authenticated'));
    });
  });

  test('Terms say ages come from the year of birth (Arabic and English)', () {
    final t = _src('../my_tutor_website/lib/legal.ts');
    expect(t, contains('تُحسب هذه الأعمار من سنة الميلاد فقط'));
    expect(t, contains('These ages are worked out from the year of birth only'));
  });

  group('home Join (item 4)', () {
    final start = DateTime(2027, 1, 10, 18);
    Lesson lesson({String group = ''}) => Lesson(
        id: 'l1', tutor: MockData.tutors.first, studentName: const L('سارة', 'Sara'), subject: const L('رياضيات', 'Math'),
        start: start, minutes: 60, online: true, status: LessonStatus.upcoming, price: 10, commission: 1.5, groupId: group);
    test('hidden for a lesson tomorrow, shown 15 minutes before, gone after the end', () {
      for (final l in [lesson(), lesson(group: 'g1')]) {
        expect(homeJoinOpen(l, start.subtract(const Duration(days: 1))), isFalse);
        expect(homeJoinOpen(l, start.subtract(const Duration(minutes: homeJoinLeadMinutes + 1))), isFalse);
        expect(homeJoinOpen(l, start.subtract(const Duration(minutes: homeJoinLeadMinutes))), isTrue);
        expect(homeJoinOpen(l, start.add(const Duration(minutes: 30))), isTrue);
        expect(homeJoinOpen(l, start.add(const Duration(hours: 5))), isFalse);
      }
    });
    test('the home button opens the lesson itself', () {
      expect(_src('lib/screens/student/home_screen.dart'), contains('app.live ? app.joinLesson(next) : shell?.go(3)'));
    });
  });
}
