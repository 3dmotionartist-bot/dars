import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/config.dart';
import 'package:my_tutor_app/screens/student/booking_screen.dart' show BookingBarAmount;
import 'package:my_tutor_app/services/call_logic.dart';
import 'package:my_tutor_app/widgets/screen_picker.dart';

Widget _ar(Widget child) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('Test 1d: booking bottom bar', () {
    testWidgets('label is «المتبقي للدفع», not «الإجمالي»', (t) async {
      await t.pumpWidget(_ar(const BookingBarAmount(total: 24, fromBalance: 4)));
      expect(find.text('المتبقي للدفع'), findsOneWidget);
      expect(find.text('الإجمالي'), findsNothing);
    });
    testWidgets('amount is what is left after the balance, never below 0', (t) async {
      await t.pumpWidget(_ar(const BookingBarAmount(total: 24, fromBalance: 4)));
      final left = t.widget<Text>(find.byKey(const Key('bar-left'))).data!;
      await t.pumpWidget(_ar(const BookingBarAmount(total: 20, fromBalance: 0)));
      expect(t.widget<Text>(find.byKey(const Key('bar-left'))).data, left);
      await t.pumpWidget(_ar(const BookingBarAmount(total: 12, fromBalance: 12)));
      final zero = t.widget<Text>(find.byKey(const Key('bar-left'))).data!;
      await t.pumpWidget(_ar(const BookingBarAmount(total: 0, fromBalance: 0)));
      expect(t.widget<Text>(find.byKey(const Key('bar-left'))).data, zero);
    });
  });

  group('Test 1d: version with build number', () {
    test('shows "1.0.0 (69)" for build 69', () => expect(DarsConfig.versionText(69), '1.0.0 (69)'));
    test('local build (0) shows just 1.0.0', () => expect(DarsConfig.versionText(0), '1.0.0'));
  });

  group('Test 1d (T3): the tutor left the lesson', () {
    test('a student in a lesson is told the tutor left', () {
      expect(whoLeft(room: 'lesson-42', iAmTutor: false), WhoLeft.tutor);
      expect(waitingText(peerLeft: true, who: WhoLeft.tutor, ar: true), contains('غادر المعلّم الدرس'));
      expect(waitingText(peerLeft: true, who: WhoLeft.tutor, ar: false), contains('The tutor left the lesson'));
    });
    test('a tutor in a lesson is told the student left', () {
      expect(whoLeft(room: 'lesson-42', iAmTutor: true), WhoLeft.student);
      expect(waitingText(peerLeft: true, who: WhoLeft.student, ar: true), contains('غادر الطالب الدرس'));
    });
    test('a meeting room says "the other person"', () {
      expect(whoLeft(room: 'meet-abc', iAmTutor: false), WhoLeft.other);
      expect(waitingText(peerLeft: true, who: WhoLeft.other, ar: false), contains('The other person left'));
    });
    test('before anyone came, it still says waiting for the other person to join', () {
      for (final w in WhoLeft.values) {
        expect(waitingText(peerLeft: false, who: w, ar: true), 'بانتظار انضمام الطرف الآخر…');
      }
    });
    test('the room stays open so the tutor can come back (lessons wait, chat calls end)', () {
      expect(afterBye(direct: false), AfterBye.waitForReturn);
      expect(afterBye(direct: true), AfterBye.endCall);
    });
  });

  group('Test 1d (T2): screen picker previews', () {
    final png = Uint8List.fromList(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, //
      0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, //
      0x42, 0x60, 0x82,
    ]);

    test('a fresh picture wins over the list one; none gives the icon', () {
      final listed = Uint8List.fromList(const [1, 2, 3]);
      final a = ScreenChoice(id: 'a', name: 'A', window: true, thumbnail: listed);
      const b = ScreenChoice(id: 'b', name: 'B', window: true);
      expect(screenTilePicture(a, const {}), listed);
      expect(screenTilePicture(a, {'a': png}), png);
      expect(screenTilePicture(b, const {}), isNull);
      expect(screenTilePicture(b, {'b': Uint8List(0)}), isNull);
    });

    test('the engine answer becomes bytes, or null when empty or missing', () {
      expect(screenPreviewBytes(png), png);
      expect(screenPreviewBytes(<int>[7, 8]), Uint8List.fromList(const [7, 8]));
      expect(screenPreviewBytes(Uint8List(0)), isNull);
      expect(screenPreviewBytes(null), isNull);
      expect(screenPreviewBytes('x'), isNull);
    });

    testWidgets('tiles show a picture for every source, also two windows with the same name', (t) async {
      final asked = <String>[];
      await t.pumpWidget(_ar(ScreenPickerDialog(
        load: () async => const [
          ScreenChoice(id: 's1', name: 'Screen 1', window: false),
          ScreenChoice(id: 'w1', name: 'Chrome', window: true),
          ScreenChoice(id: 'w2', name: 'Chrome', window: true),
        ],
        preview: (id) async {
          asked.add(id);
          return png;
        },
      )));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(asked, ['s1', 'w1', 'w2']);
      expect(find.byKey(const Key('screen-pic-s1')), findsOneWidget);
      expect(find.byKey(const Key('screen-pic-w1')), findsOneWidget);
      expect(find.byKey(const Key('screen-pic-w2')), findsOneWidget);
      // pictures are taken again while the picker is open
      await t.pump(screenPreviewEvery);
      await t.pump();
      await t.pump();
      expect(asked.length, greaterThanOrEqualTo(6));
      await t.pumpWidget(const SizedBox()); // closing stops the timer
    });

    testWidgets('a source with no picture keeps its icon; a failing source does not stop the others', (t) async {
      await t.pumpWidget(_ar(ScreenPickerDialog(
        load: () async => const [
          ScreenChoice(id: 'w1', name: 'Hidden', window: true),
          ScreenChoice(id: 'w2', name: 'Board', window: true),
          ScreenChoice(id: 'w3', name: 'Notes', window: true),
        ],
        preview: (id) async {
          if (id == 'w1') return null;
          if (id == 'w2') throw StateError('minimised');
          return png;
        },
      )));
      for (var i = 0; i < 4; i++) {
        await t.pump();
      }
      expect(find.byKey(const Key('screen-pic-w1')), findsNothing);
      expect(find.byKey(const Key('screen-pic-w2')), findsNothing);
      expect(find.byKey(const Key('screen-pic-w3')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('without a preview source the picker works as before (no timer)', (t) async {
      await t.pumpWidget(_ar(ScreenPickerDialog(load: () async => const [ScreenChoice(id: 's1', name: 'Screen 1', window: false)])));
      await t.pump();
      expect(find.byKey(const Key('screen-s1')), findsOneWidget);
      expect(find.byKey(const Key('screen-pic-s1')), findsNothing);
    });
  });
}
