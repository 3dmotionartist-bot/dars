import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/mock_data.dart';

void main() {
  group('Subjects follow Admin → Subjects & levels (20 Dec)', () {
    tearDown(() {
      MockData.allSubjects = MockData.builtInSubjects;
      MockData.subjects = MockData.builtInSubjects;
    });

    final rows = <Map<String, dynamic>>[
      {'id': 'english', 'name_ar': 'اللغة الإنجليزية', 'name_en': 'English', 'color': '#7B61FF', 'sort': 2, 'active': true},
      {'id': 'math', 'name_ar': 'الرياضيات', 'name_en': 'Mathematics', 'color': '#2F6BFF', 'sort': 1, 'active': true},
      {'id': 'quran', 'name_ar': 'القرآن والتجويد', 'name_en': 'Quran & Tajweed', 'color': '#0A6E61', 'sort': 3, 'active': false},
      {'id': 'science', 'name_ar': 'العلوم', 'name_en': 'Science', 'color': '#22B573', 'sort': 4, 'active': true},
    ];

    test('the server list sets the order and names; hidden subjects are left out of the choices', () {
      final r = MockData.subjectsFromRows(rows);
      expect(r.all.map((s) => s.id), ['math', 'english', 'quran', 'science']);
      expect(r.shown.map((s) => s.id), ['math', 'english', 'science']);
      expect(r.all.first.name.en, 'Mathematics', reason: 'a name changed in Admin shows in the app');
    });

    test('a subject the admin added gets a book icon and its colour; known ones keep their icon', () {
      final r = MockData.subjectsFromRows(rows);
      final sci = r.all.firstWhere((s) => s.id == 'science');
      expect(sci.icon, Icons.menu_book_rounded);
      expect(sci.color, const Color(0xFF22B573));
      expect(sci.name.ar, 'العلوم');
      expect(r.all.firstWhere((s) => s.id == 'math').icon, Icons.calculate_rounded);
    });

    test('an empty or broken list keeps the built-in subjects', () {
      final r = MockData.subjectsFromRows([]);
      expect(r.shown.length, 12);
      expect(MockData.subjectsFromRows([{'name_en': 'x'}]).all.length, 12);
      expect(MockData.parseHexColor('nope'), isNull);
    });

    test('a hidden subject still has its name for old bookings and profiles, and stays on the person who chose it', () {
      final r = MockData.subjectsFromRows(rows);
      MockData.allSubjects = r.all;
      MockData.subjects = r.shown;
      expect(MockData.subject('quran').name.en, 'Quran & Tajweed');
      expect(MockData.subjectsWith(const []).map((s) => s.id), ['math', 'english', 'science']);
      expect(MockData.subjectsWith(const ['quran']).map((s) => s.id), ['math', 'english', 'quran', 'science']);
      // An id the app does not know shows as itself, never as Math (it used to).
      expect(MockData.subject('history').name.en, 'history');
    });

    test('the app reads the list at start and every picker follows it', () {
      final state = File('lib/state/app_state.dart').readAsStringSync();
      expect(state.contains('final rows = await _b.subjectRows();'), isTrue);
      expect(state.contains('MockData.subjects = r.shown;'), isTrue);
      expect(File('lib/data/backend.dart').readAsStringSync().contains("db.from('subjects').select('id, name_ar, name_en, icon, color, sort, active').order('sort')"), isTrue);
      for (final f in [
        'lib/screens/shared/edit_profile_screen.dart',
        'lib/screens/tutor/tutor_registration_screen.dart',
        'lib/screens/onboarding/student_wizard_screen.dart',
        'lib/screens/student/help_me_find_screen.dart',
        'lib/screens/student/tutor_list_screen.dart',
        'lib/screens/student/live_help_screen.dart',
        'lib/teach/teach_screens.dart',
      ]) {
        expect(File(f).readAsStringSync().contains('MockData.subjectsWith('), isTrue, reason: f);
      }
    });
  });
}
