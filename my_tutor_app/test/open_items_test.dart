// Open items, 18 Dec 2026 (security review of PR #62 + tester findings): chat files that could run as a program,
// right-to-left tricks in file names, the attendance heartbeat, the contact mask before the board and shared
// notes go live, lists that failed to load, deleting a whole game or material, and the rating reminder text.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/data/models.dart';
import 'package:my_tutor_app/services/after_lesson.dart';
import 'package:my_tutor_app/services/contact_mask.dart';
import 'package:my_tutor_app/services/file_safety.dart';
import 'package:my_tutor_app/state/app_state.dart';
import 'package:my_tutor_app/teach/teach_screens.dart' show deleteItemTitle, deleteItemBody, deletedItemText;
import 'package:my_tutor_app/widgets/common.dart';

String _src(String path) => File(path).readAsStringSync();
Uint8List _b(List<int> x) => Uint8List.fromList([...x, ...List.filled(64, 0x20)]);

void main() {
  group('Item 1: a chat file never runs as a program', () {
    test('only known kinds of file per message kind', () {
      expect(fileTypeAllowed('pdf', ChatFileKind.doc), isTrue);
      expect(fileTypeAllowed('docx', ChatFileKind.doc), isTrue);
      expect(fileTypeAllowed('m4a', ChatFileKind.voice), isTrue);
      expect(fileTypeAllowed('jpg', ChatFileKind.image), isTrue);
      for (final bad in ['exe', 'bat', 'cmd', 'ps1', 'msi', 'lnk', 'js', 'vbs', 'scr', 'jar', 'apk', 'html', 'svg']) {
        expect(fileTypeAllowed(bad, ChatFileKind.doc), isFalse, reason: bad);
        expect(blockedExts.contains(bad), isTrue, reason: bad);
      }
      expect(fileTypeAllowed('pdf', ChatFileKind.voice), isFalse);
      expect(fileTypeAllowed('mp3', ChatFileKind.image), isFalse);
    });

    test('a program renamed to .pdf / .m4a is caught by its first bytes', () {
      final exe = _b([0x4D, 0x5A, 0x90, 0x00]); // MZ
      expect(looksLikeProgram(exe), isTrue);
      expect(bytesFitExt(exe, 'pdf'), isFalse);
      expect(bytesFitExt(exe, 'm4a'), isFalse);
      expect(canSendFile('lesson.pdf', exe, ChatFileKind.doc), isFalse);
      expect(looksLikeProgram(_b('#!/bin/sh'.codeUnits)), isTrue);
      final pdf = _b('%PDF-1.7'.codeUnits);
      expect(bytesFitExt(pdf, 'pdf'), isTrue);
      expect(canSendFile('lesson.pdf', pdf, ChatFileKind.doc), isTrue);
      final png = _b([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(bytesFitExt(png, 'png'), isTrue);
      expect(bytesFitExt(png, 'pdf'), isFalse);
    });

    test('sending: a program or an unknown kind is refused before upload', () {
      final exe = _b([0x4D, 0x5A]);
      expect(AppState.sendExt(MsgType.file, 'notes.pdf', exe, 'pdf'), isNull);
      expect(AppState.sendExt(MsgType.file, 'run.bat', _b('echo'.codeUnits), 'bin'), isNull);
      expect(AppState.sendExt(MsgType.file, 'sheet.pdf', _b('%PDF-1.4'.codeUnits), 'pdf'), 'pdf');
      // a picture with an odd name keeps what its bytes say
      final png = _b([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(AppState.sendExt(MsgType.image, 'photo.xyz', png, 'jpg'), 'png');
      expect(fileTypeRefused(true), 'هذا النوع من الملفات غير مسموح');
      expect(fileTypeRefused(false), 'This file type is not allowed');
    });

    test('opening a chat file: blocked kinds never reach the system "open", and the link is never launched instead', () {
      final io = _src('lib/services/doc_open_io.dart');
      expect(io, contains('if (!fileTypeAllowed('));
      expect(io, contains('bytesFitExt('));
      expect(io, contains('DocOpen.blocked'));
      final media = _src('lib/widgets/media.dart');
      expect(media, contains('fileTypeRefused('));
      expect(media, contains('r == DocOpen.blocked'));
    });
  });

  group('Item 6: right-to-left tricks in file names', () {
    test('direction marks are removed and the real extension is shown', () {
      const evil = 'photo\u202Egnp.exe';
      expect(stripBidi(evil), 'photognp.exe');
      final m = Message(mine: false, text: 'invoice\u202Efdp.exe', time: DateTime(2026), type: MsgType.file, url: 'chat-files/u/x.pdf');
      final label = fileLabel(m, ar: false);
      expect(label.contains('\u202E'), isFalse);
      expect(label, endsWith('(.pdf)'));
      expect(docFileName(m).contains('\u202E'), isFalse);
      expect(docFileName(m), endsWith('.pdf'));
      final ok = Message(mine: false, text: 'lesson.pdf', time: DateTime(2026), type: MsgType.file, url: 'chat-files/u/y.pdf');
      expect(fileLabel(ok, ar: false), 'lesson.pdf');
    });
  });

  group('Item 2: attendance counts only time spent in the lesson', () {
    test('the app reports "still here" every minute while in the lesson', () {
      expect(AppState.attendanceBeat, const Duration(minutes: 1));
      expect(_src('lib/state/app_state.dart'), contains("logAttendance(l.id, 'here'"));
    });

    test('the tutor is told the 2-minute rule', () {
      final s = _src('lib/screens/tutor/tutor_lessons_screen.dart');
      expect(s, contains('at least 2 minutes during the lesson time, it will be refused'));
      expect(s, contains('دقيقتين على الأقل'));
    });
  });

  group('Item 7: contact details are hidden BEFORE the board and notes go live', () {
    // the same texts and answers as the server's mask_contacts (checked against Postgres)
    const same = {
      'call me 0933 123 456 please': 'call me ••• please',
      'my number +963 933 123 456': 'my number •••',
      '٠٩٣٣١٢٣٤٥٦': '•••',
      'zero nine three three one two three four five six': '•••',
      'o933l23456': '•••',
      'ahmad@gmail.com is my mail': '••• is my mail',
      'ahmad at gmail dot com': '•••',
      'my insta is @ahmad_99': 'my insta is •••',
      'wa.me/963933123456': '•••',
      'https://t.me/ahmad': '•••',
      '00963933123456': '•••',
      // not contact details: stay as they are
      'the lesson is at 10:30 on 2026-12-20': 'the lesson is at 10:30 on 2026-12-20',
      '2 4 6 8 10 12 14 16 18': '2 4 6 8 10 12 14 16 18',
      'price 15.000.000 SYP': 'price 15.000.000 SYP',
      'x = 3.14159 and y = 2/3': 'x = 3.14159 and y = 2/3',
      '0933 123': '0933 123',
      'solve 2x + 5 = 11': 'solve 2x + 5 = 11',
      'see you @ 5': 'see you @ 5',
      'email me': 'email me',
    };
    for (final e in same.entries) {
      test('"${e.key}"', () => expect(maskContacts(e.key), e.value));
    }

    test('the writer is told, in Arabic and English', () {
      expect(contactMaskedNote(true), contains('•••'));
      expect(contactMaskedNote(false), contains('•••'));
    });

    test('the room masks board text and notes before sending, and masks what an older app sends', () {
      final s = _src('lib/room/lesson_room_screen.dart');
      final textAt = s.substring(s.indexOf('Future<void> _textAt('), s.indexOf('void _laserAt('));
      expect(textAt.indexOf('maskContacts('), lessThan(textAt.indexOf('_send([op])')));
      expect(textAt, contains('text: safe,'));
      final notes = s.substring(s.indexOf('void _sendNotes()'), s.indexOf('void _addNotesSymbol('));
      expect(notes.indexOf('maskContacts('), lessThan(notes.indexOf('_send([_notes.op()])')));
      expect(s, contains('Timer(const Duration(milliseconds: 350), _sendNotes)'));
      expect(s, contains('_setNotesText(maskContacts(_notes.text))'));
      expect(s, contains("'t': safe"));
    });
  });

  group('Item 8: a list that failed to load is never "nothing here"', () {
    Widget host(Widget w) => MaterialApp(home: Scaffold(body: w));
    const empty = Text('لا توجد دروس هنا', key: Key('really-empty'));

    testWidgets('failed: "could not load" with Try again, not the empty state', (t) async {
      var tried = 0;
      await t.pumpWidget(host(ListEmptyOr(failed: true, waiting: false, retry: () async => tried++, empty: empty)));
      expect(find.byKey(const Key('load-failed')), findsOneWidget);
      expect(find.byKey(const Key('really-empty')), findsNothing);
      await t.tap(find.byKey(const Key('load-retry')));
      expect(tried, 1);
    });

    testWidgets('still loading: a spinner, not the empty state', (t) async {
      await t.pumpWidget(host(ListEmptyOr(failed: false, waiting: true, retry: () async {}, empty: empty)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byKey(const Key('really-empty')), findsNothing);
    });

    testWidgets('loaded and really empty: the empty state', (t) async {
      await t.pumpWidget(host(ListEmptyOr(failed: false, waiting: false, retry: () async {}, empty: empty)));
      expect(find.byKey(const Key('really-empty')), findsOneWidget);
    });

    testWidgets('a list kept from before shows "could not update"', (t) async {
      await t.pumpWidget(host(LoadFailedBanner(retry: () async {})));
      expect(find.text(loadStaleText(false)), findsOneWidget);
    });

    test('each list loads on its own and is kept on the device; the screens use the failed state', () {
      final app = _src('lib/state/app_state.dart');
      expect(app, contains("_loadPart('notifications', _loadNotifications)"));
      expect(app, contains("_loadPart('lessons', _loadLessons)"));
      expect(app, contains("ChatCache.save(uid, {'role': role.name, ..._listsCache}, kind: 'lists')"));
      expect(app, contains('await _loadListsCache();'));
      for (final f in [
        'lib/screens/student/lessons_screen.dart',
        'lib/screens/tutor/tutor_lessons_screen.dart',
        'lib/screens/shared/notifications_screen.dart',
      ]) {
        expect(_src(f), contains('ListEmptyOr('), reason: f);
      }
      final ws = _src('lib/workspace/workspace_screen.dart');
      expect(ws, contains('workspaceSeen[widget.studentId]'));
      expect(ws, contains('LoadFailedBanner(retry: _load)'));
    });
  });

  group('Item 9: delete a whole game or material', () {
    test('the menu has Delete with a warning, and the server call removes the file', () {
      final s = _src('lib/teach/teach_screens.dart');
      expect(s, contains("Key('teach-do-delete')"));
      expect(s, contains("case 'delete':"));
      expect(s, contains('Backend.I.deleteTeachItem(it.id)'));
      final b = _src('lib/teach/teach_backend.dart');
      expect(b, contains("db.rpc('delete_teach_item'"));
      expect(b, contains('.remove([f.substring(i + 1)])'));
      expect(deleteItemTitle('Fractions', ar: false), 'Delete "Fractions" for good?');
      expect(deleteItemTitle('الكسور', ar: true), contains('حذف'));
      expect(deleteItemBody(ar: false), contains('archived instead'));
      expect(deletedItemText(true, ar: true), 'حُذف.');
      expect(deletedItemText(false, ar: false), contains('Archived instead'));
    });
  });

  group('Item 10: the rating reminder comes 24 hours after the lesson END', () {
    final end = DateTime(2026, 12, 18, 18);
    test('"Later" asks again at the same time as the push', () {
      expect(rateAgainAt(end, end.add(const Duration(minutes: 5))), end.add(const Duration(hours: 24)));
      expect(rateAgainAt(end, end.add(const Duration(hours: 30))), end.add(const Duration(hours: 54)));
    });
    test('the text says so', () {
      expect(rateLaterText(end, end.add(const Duration(minutes: 5)), ar: true), 'سنذكّرك بتقييم الدرس بعد 24 ساعة من نهايته.');
      expect(rateLaterText(end, end.add(const Duration(minutes: 5)), ar: false), contains('24 hours after the lesson ended'));
      expect(rateLaterText(end, end.add(const Duration(hours: 30)), ar: false), contains('ask again tomorrow'));
      expect(_src('lib/widgets/after_lesson_prompt.dart'), isNot(contains('سنذكّرك لاحقاً')));
    });
  });
}
