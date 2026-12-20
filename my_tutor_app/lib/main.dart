import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'config.dart';
import 'data/backend.dart';
import 'data/models.dart';
import 'screens/shared/report_problem_sheet.dart' show problemShotKey;
import 'screens/onboarding/welcome_screen.dart';
import 'screens/shared/legal_screens.dart';
import 'screens/shared/live_call_screen.dart';
import 'screens/shared/update_required_screen.dart';
import 'screens/student/student_shell.dart';
import 'screens/tutor/tutor_shell.dart';
import 'services/crash_report.dart';
import 'services/app_font.dart';
import 'services/desktop_shell.dart';
import 'state/app_state.dart';
import 'theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashReport.install(); // Round H2: errors on users' phones reach the admins
  // Round G polish: the app stays upright on phones (sideways, the keyboard hid the chat box); calls may turn.
  if (!kIsWeb) SystemChrome.setPreferredOrientations(uprightOnly);
  // Batch 2 (11.1): Windows app — tray icon, close-to-tray, Windows notifications (nothing elsewhere).
  await DesktopShell.I.init(args);
  // Batch 3 (3.4): the font chosen in Admin → Settings at the last start (Tajawal by default).
  await AppFont.load(query: kIsWeb ? Uri.base.queryParameters : const {});
  // Batch 3-fix (E.11): …and the one chosen now, when the server answers quickly.
  if (DarsConfig.live) {
    await AppFont.fetchNow(() async {
      await Backend.I.init();
      return Backend.I.setting('app_font');
    });
  }
  // Batch 3-fix2: in the browser the text shows at once in Tajawal; a chosen IBM Plex follows when loaded.
  if (kIsWeb) await AppFont.startWeb();
  runApp(ChangeNotifierProvider(create: (_) => AppState(), child: const DarsApp()));
}

/// The phone app stays upright except in a call.
const uprightOnly = [DeviceOrientation.portraitUp];

class DarsApp extends StatelessWidget {
  const DarsApp({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    Widget home;
    // Developer connection test (debug builds only): /app/?calltest=<room> joins that call room directly.
    final testRoom = kIsWeb && kDebugMode ? (Uri.base.queryParameters['calltest'] ?? '') : '';
    if (RegExp(r'^[a-zA-Z0-9-]{8,64}$').hasMatch(testRoom)) {
      home = LiveCallScreen(room: testRoom, video: false, myName: 'Test', testMode: true);
    } else if (app.updateRequired) {
      home = const UpdateRequiredScreen();
    } else if (app.booting) {
      home = const _Splash();
    } else if (!app.loggedIn) {
      home = const WelcomeScreen();
    } else if (app.live && app.deletionAfter != null) {
      home = const DeletionPendingScreen();       // Round E4: asked to delete, signed in again
    } else if (app.needsConsent) {
      home = const ConsentScreen();               // Round E4: Terms / Privacy (new version) not accepted yet
    } else if (app.role == UserRole.tutor) {
      home = const TutorShell();
    } else {
      home = const StudentShell();
    }
    return ValueListenableBuilder<int>(
      valueListenable: AppFont.changes, // Batch 3-fix2: the web switches to IBM Plex once it has loaded
      builder: (context, version, child) => MaterialApp(
      title: 'Dars | درس',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      navigatorKey: navigatorKey,
      theme: buildTheme(),
      locale: app.locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
      // 20 Dec (10): "Report a problem" can attach a picture of the screen the person was on.
      builder: (context, child) => RepaintBoundary(key: problemShotKey, child: child ?? const SizedBox.shrink()),
    ),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: AppColors.primary,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('درس', style: TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w800)),
            SizedBox(height: 18),
            SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white)),
          ]),
        ),
      );
}
