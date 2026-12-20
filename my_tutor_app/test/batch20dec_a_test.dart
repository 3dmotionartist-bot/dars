import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/screens/student/tutor_list_screen.dart';

void main() {
  group('20 Dec item 1: price filter (test 3.1)', () {
    test('the Tutors tab starts with no filter on: nothing is copied from the profile', () {
      final src = File('lib/screens/student/tutor_list_screen.dart').readAsStringSync();
      expect(src.contains('_f.level = app.levelId'), isFalse, reason: 'was the first of the "2 filters" at start');
      expect(src.contains('_f.curriculum = app.curriculumId'), isFalse, reason: 'was the second');
      expect(TutorFilters().activeCount, 0);
      // The screen is built at app start; when the profile's level arrives the list is searched again, so
      // the prices (and the price filter) are the student's own level price.
      expect(src.contains('if (lv != _pricedAt)'), isTrue);
      expect(src.contains("_SquareButton(key: const Key('tutors-filter'), icon: Icons.tune_rounded, onTap: _openFilters"), isTrue);
      expect(src.contains('useRootNavigator: true'), isTrue);
    });

    test('the price is only sent when the slider moved; the level only when the student picked one', () {
      final src = File('lib/screens/student/tutor_list_screen.dart').readAsStringSync();
      expect(src.contains('priceMin: _f.price.start > 5 ? _f.price.start : null'), isTrue);
      expect(src.contains('priceMax: _f.price.end < 40 ? _f.price.end : null'), isTrue);
      final backend = File('lib/data/backend.dart').readAsStringSync();
      expect(backend.contains("if (level != null && level.isNotEmpty && level != 'all') 'p_level': level"), isTrue);
    });

    testWidgets('the filter sheet opens, and Apply with nothing chosen gives 0 filters', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TutorFilters? got;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open'),
                onPressed: () async => got = await showModalBottomSheet<TutorFilters>(
                  context: ctx,
                  useRootNavigator: true,
                  isScrollControlled: true,
                  builder: (_) => TutorFilterSheet(initial: TutorFilters()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('filter-level')), findsOneWidget);
      expect(find.byKey(const Key('filter-curriculum')), findsOneWidget);
      expect(find.byType(RangeSlider), findsOneWidget);
      final apply = find.descendant(of: find.byType(TutorFilterSheet), matching: find.byType(ElevatedButton));
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(got, isNotNull);
      expect(got!.activeCount, 0);
      expect(got!.level, 'all');
    });
  });
}
