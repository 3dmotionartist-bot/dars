import 'dart:async';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart' show AuthException, PostgrestException;
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/backend.dart';
import '../data/mock_data.dart';
import '../data/models.dart';
import '../l10n.dart';
import '../screens/shared/call_setup_screen.dart';
import '../screens/shared/incoming_call_screen.dart';
import '../screens/shared/live_call_screen.dart';
import '../room/lesson_room_screen.dart' show LessonRoomScreen, RoomExit;
import '../room/room_state.dart' show useLessonRoom;
import '../screens/shared/notifications_screen.dart';
import '../screens/shared/transfer_screens.dart';
import '../services/after_lesson.dart';
import '../services/age_rules.dart';
import '../services/batch5_backend.dart';
import '../services/local_alarms.dart';
import '../services/call_logic.dart';
import '../services/call_native.dart';
import '../services/calls.dart';
import '../services/chat_cache.dart';
import '../services/crash_report.dart';
import '../services/live_privacy.dart';
import '../services/media_bridge.dart';
import '../services/push.dart';
import '../services/ringer.dart';
import '../services/server_text.dart';
import '../services/safe_picker.dart';
import '../services/file_safety.dart';
import '../services/session_guard.dart';
import '../services/teach_rule.dart';
import '../services/platform_caps.dart';
import '../services/browser_signals.dart';
import '../services/desktop_rules.dart';
import '../services/desktop_shell.dart';
import '../services/pay_from_balance.dart';
import '../services/call_window.dart';
import '../services/app_font.dart';
import '../services/push_open.dart';
import '../services/invite_rules.dart';
import '../services/tutor_link.dart';
import '../services/problem_report.dart';
import '../screens/student/tutor_profile_screen.dart' show TutorProfileScreen;
import '../services/invite_weekly_backend.dart';
import '../services/device_id.dart';
import '../screens/shared/weekly_report_screen.dart';
import '../services/debounce.dart';
import '../services/batch10_backend.dart';
import '../services/ai_draft.dart';
import '../services/duty_hours.dart' as duty;
import '../services/net_retry.dart';
import '../services/tutor_counts.dart';
import '../services/cancel_rule.dart';
import '../services/reminder_plan.dart' show nextUpcomingLesson, lessonIdOfRoom, inLessonUntil, lessonStartText;
import '../screens/shared/chat_logic.dart' show placeFailedByTime;
import '../services/password_rules.dart';
import '../services/url_fragment.dart';
import '../screens/shared/account_security.dart';
import 'poll_policy.dart';
import 'tutor_lookup.dart';
import '../widgets/common.dart' show LeaveCallDialog, Money, money, showNotice;
import '../widgets/rate_lesson_sheet.dart' show rateSheetInCall;
import '../screens/student/lessons_screen.dart' show OneLessonScreen;
import '../teach/teach_screens.dart' show TeachingToolsScreen;
import '../workspace/workspace_backend.dart';
import '../workspace/workspace_logic.dart' show Homework;
import '../workspace/workspace_screen.dart' show WorkspaceScreen, WorkspaceMode;
import '../group/group_backend.dart';
import '../recording/recording_backend.dart';
import '../recording/upload_queue.dart';
import '../premium/premium_backend.dart';
import '../premium/premium_logic.dart';
import '../group/group_logic.dart' show oneAlarmPerGroup;
import '../group/group_screens.dart' show GroupRoomScreen;

/// Lets the state show short messages (errors, confirmations) from anywhere.
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Lets the state show the incoming-call pop-up from anywhere.
final navigatorKey = GlobalKey<NavigatorState>();

/// Batch 3-fix (B.3): a burst of wallet rows (a booking writes several) is reloaded once, this long after the last.
const walletReloadDelay = Duration(milliseconds: 600);

/// Single app-wide store.
/// DEMO mode (config.dart empty): works offline with sample data.
/// LIVE mode: every action goes to the Supabase backend — the same data the admin dashboard manages.
class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(ServerText.loadCache()); // Arabic for server texts, from the last start (Round H1)
    rateSheetInCall = () => inCallNow; // Build 83: no "How was the lesson?" over a call
    if (Caps.desktop) {
      // Batch 2 (11.1–11.2): the Windows app's tray (red dot + count) and its notifications' clicks.
      DesktopShell.I.onOpen = _openFromDesktop;
      DesktopShell.I.onChanged = notifyListeners;
      // Launch fixes (test 1c): closing the window during a call or lesson asks first.
      DesktopShell.I.inCall = () => _inCall && (_callRoute?.isActive ?? false);
      DesktopShell.I.askLeaveCall = _askLeaveCall;
      DesktopShell.I.leaveCall = _leaveCallNow;
      addListener(_deskBadge);
    }
    if (live) _boot();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _presenceTick(); // Round G2: "last seen" only while Dars is open
    // Batch 2 (11.1): the Windows app keeps its 90-second safety reload while it waits in the tray.
    if (!_foreground && !Caps.desktop) {
      // No reloading while in the background (saves the server and the battery); one reload on return.
      _poll?.cancel();
      _poll = null;
    }
    if (_foreground && live && loggedIn) _resume();
  }

  bool _foreground = true;

  /// Dars is on screen and in use: the app window (Windows: focused, not hidden in the tray) or the phone app.
  bool get _onScreen => Caps.desktop ? DesktopShell.I.focused : _foreground;

  /// Coming back to the app: wake the sign-in up again and fetch anything missed.
  Future<void> _resume() async {
    _handleLaunchAction();
    checkFullScreen(); // back from the phone's settings: hide the warning once it is on
    checkLaunchLink();
    checkAppVersion();
    if (await _b.restore()) {
      _startRealtime();
      await refresh();
      retryFailedMessages();
      _setupPush();
      _handlePushOpen();
    } else {
      _scheduleRestore();
    }
  }

  final bool live = DarsConfig.live;
  Backend get _b => Backend.I;

  /// True while a saved session is being restored on launch (live mode).
  bool booting = DarsConfig.live;

  // ---------- session ----------
  Locale locale = const Locale('ar');
  bool loggedIn = false;
  UserRole role = UserRole.student;
  String phone = '';
  String name = DarsConfig.live ? '' : 'محمد';
  String levelId = 'high';
  String curriculumId = 'syrian';
  /// Session 1 (10): true once the profile came from the server in this run. Until then [levelId] may be the
  /// default or a cached value, so a booking sends no level and the server uses the student's own.
  bool profileLoaded = false;
  String? get bookingLevel => profileLoaded ? levelId : null;
  final Set<String> interests = {'math', 'english'};

  String avatarUrl = ''; // my profile photo

  // ---------- navigation ----------
  int tutorTab = 0;
  void goTutorTab(int i) {
    tutorTab = i;
    notifyListeners();
  }

  int studentTab = 0;
  String? subjectFilter;
  void goTab(int i, {String? subject}) {
    studentTab = i;
    if (subject != null) subjectFilter = subject;
    notifyListeners();
  }

  // ---------- catalog ----------
  final List<Tutor> tutors = DarsConfig.live ? <Tutor>[] : List.of(MockData.tutors);
  Tutor? tutorById(String id) {
    for (final t in tutors) {
      if (t.id == id) return t;
    }
    return null;
  }

  // ---------- student data ----------
  final List<Lesson> lessons = DarsConfig.live ? <Lesson>[] : MockData.studentLessons();
  final List<HoursPackage> packages = DarsConfig.live ? <HoursPackage>[] : MockData.packages();
  final List<Conversation> conversations = DarsConfig.live ? <Conversation>[] : MockData.conversations();
  final List<AppNotification> notifications = DarsConfig.live ? <AppNotification>[] : MockData.notifications();
  final List<WalletTx> transactions = DarsConfig.live ? <WalletTx>[] : MockData.transactions();
  final Set<String> favorites = DarsConfig.live ? <String>{} : {'t1'};
  double walletBalance = DarsConfig.live ? 0 : 25;
  String callPermission = 'mine'; // all | mine | ask
  /// Amount still to pay for the last booking (live mode; 0 = fully paid).
  double lastAmountDue = 0;
  /// The waiting payment of the last booking (live mode; null = nothing to pay).
  String? lastPaymentId;
  /// Pay-to accounts set up by Dars, by method: sham_cash, syriatel_cash, mtn_cash, bank ('' = not offered).
  Map<String, String> payTo = const {};
  /// My wallet top-ups (newest first).
  final List<PaymentInfo> topUps = [];
  /// How long a booking without a receipt holds the tutor's time (setting unpaid_hold_hours).
  int unpaidHoldHours = 6;

  // ---------- tutor data ----------
  final List<Lesson> tutorLessons = DarsConfig.live ? <Lesson>[] : MockData.tutorLessons();
  final List<LiveRequest> liveRequests = DarsConfig.live ? <LiveRequest>[] : MockData.liveRequests();
  bool tutorAvailable = !DarsConfig.live;

  /// Batch 10 (14.7): «ساعات المناوبة», weekly duty hours for live help (the tutor's own clock).
  List<WorkPeriod> dutyHours = const [];

  /// When do-not-disturb ends (null = not running).
  DateTime? dndUntil;

  /// I am inside one of my duty periods now.
  bool get onDutyNow => duty.onDutyAt(dutyHours, DateTime.now());

  /// Live-help requests reach me now: "available" is on, or I am on duty, and do-not-disturb is not running.
  bool get liveHelpOn => duty.liveHelpOn(switchedOn: tutorAvailable, onDuty: onDutyNow, dndUntil: dndUntil, now: DateTime.now());

  /// Batch 10 (14.5): the AI first draft of the lesson report is switched on by the Dars team (setting
  /// 'ai_report_enabled'); then each person may say yes for themselves.
  bool aiReportEnabled = false;
  bool aiReportOk = false;
  /// Session 2 (O.3): do-not-disturb chosen in minutes (30 minutes was added), 0 = off.
  int dndMinutes = 0;
  bool instantBooking = true;
  bool packagesEnabled = true;
  String realtimeMode = 'any'; // any | working
  double tutorPending = DarsConfig.live ? 0 : 180;
  double tutorConfirmed = DarsConfig.live ? 0 : 420;
  /// Earnings in their hold (48 h after the lesson) or frozen by a dispute: not yet withdrawable.
  double tutorHeld = 0;
  int earningsHoldHours = 48;
  /// The tutor's package discounts by size (hours → %). New tutors start at 0 % (Round F).
  final Map<int, int> packageDiscounts = DarsConfig.live ? {4: 0, 8: 0, 12: 0, 20: 0} : {4: 5, 8: 10, 12: 15, 20: 20};
  /// The signed-in tutor's weekly working hours (their own local time). Empty = not set yet.
  List<WorkPeriod> workHours = const [
    WorkPeriod(6, 16 * 60, 22 * 60), WorkPeriod(0, 16 * 60, 22 * 60), WorkPeriod(1, 16 * 60, 22 * 60),
    WorkPeriod(2, 16 * 60, 22 * 60), WorkPeriod(3, 16 * 60, 22 * 60),
  ];
  /// Live mode: 'pending' | 'approved' | 'rejected' for the signed-in tutor.
  String? tutorVerification;
  String? rejectionReason;
  /// Round E2: my verification documents [{id, kind, file_path, created_at}] and my edits waiting for review.
  List<Map<String, dynamic>> tutorDocs = const [];
  Map<String, dynamic>? pendingTutorChanges;
  Tutor? _me;

  /// The signed-in tutor's public card.
  /// The signed-in tutor. Live: never the built-in sample tutor — when the profile could not be loaded (no
  /// internet, the phone's VPN reconnecting) a blank placeholder with the account name, and the dashboard says
  /// so (phone test 26 Nov 2026: the sample "م. سامر الحلبي" with 612 students showed instead).
  Tutor get me => _me ?? (live ? Backend.stubTutor(_b.uid ?? 'me', name) : MockData.tutors.first);

  /// 20 Dec (7): my account id (the tutor's id in a shared profile link).
  String get myId => live ? (_b.uid ?? '') : me.id;

  /// Live tutor whose own profile did not load: the dashboard shows "couldn't load" with Try again.
  bool get tutorProfileMissing => live && loggedIn && role == UserRole.tutor && _me == null && !_bootLoading;

  Future<void> retryProfile() async {
    try {
      if (await _loadProfile()) await _saveProfileCache();
    } catch (e) {
      _error(e);
    }
    await refresh();
  }

  double get tutorGross => tutorLessons.where((l) => l.status == LessonStatus.delivered).fold(0.0, (s, l) => s + l.price);
  double get tutorCommission => live
      ? tutorLessons.where((l) => l.status == LessonStatus.delivered).fold(0.0, (s, l) => s + l.commission)
      : tutorGross * 0.15;

  // =====================================================================
  // helpers
  // =====================================================================
  String _t(String ar, String en) => locale.languageCode == 'ar' ? ar : en;

  void say(String text, {bool bad = false}) {
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, style: const TextStyle()),
        backgroundColor: bad ? const Color(0xFFE5484D) : null,
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// Build 83: a call that never reached the server says so plainly ("nothing was saved").
  void _error(Object e) => say(isConnectionError(e) ? netFailText(ar: locale.languageCode == 'ar') : Backend.errorText(e), bad: true);

  // ---- Build 83 (lost actions): what is being saved right now, so screens can show a spinner ----
  final Set<String> _busy = {};

  /// A server call started with [key] (e.g. 'available', 'dnd', 'startStep', 'booking:<id>', 'live:<id>')
  /// has not answered yet.
  bool isBusy(String key) => _busy.contains(key);

  /// Any such call is still waiting for the server.
  bool get anyBusy => _busy.isNotEmpty;

  /// Runs a backend call (time limit, one more try only when the connection was dead), reloads data, and shows
  /// the error if it fails. "Saved" ([ok]) shows only after the server answered. [busy] marks the call for
  /// [isBusy] while it runs.
  Future<bool> _run(Future<dynamic> Function() call, {bool reload = true, String? ok, String? busy}) async {
    if (busy != null) {
      _busy.add(busy);
      notifyListeners();
    }
    try {
      await withNetRetry(call);
      if (ok != null) say(ok);
      if (reload) await refresh();
      return true;
    } catch (e) {
      _error(e);
      if (reload) unawaited(refresh());
      return false;
    } finally {
      if (busy != null && _busy.remove(busy)) notifyListeners();
    }
  }

  static L _name(String? n, L fallback) => (n == null || n.trim().isEmpty) ? fallback : L(n, n);

  // =====================================================================
  // live mode: loading
  // =====================================================================
  LiveChannel? _channel;
  Timer? _poll;

  /// Live updates (realtime channel) are connected right now.
  bool _realtimeUp = false;
  bool _realtimeDropped = false;

  /// Newest chat time (server clock) loaded so far; the fallback reload asks only for chats after it.
  String? _chatsSyncedAt;
  final Map<String, String> _chatStamps = {}; // chat id → its last_message_at as loaded
  Conversation? activeConversation;

  Future<void> _boot() async {
    try {
      // Build 83 (test 6.5): waking a saved sign-in up may need the network; the start never waits long on it
      // (the sign-in keeps waking up in the background and _scheduleRestore takes over).
      await _b.init().timeout(bootNetLimit);
    } on TimeoutException {
      debugPrint('[dars-boot] sign-in still waking up (offline?)');
    } catch (e) {
      _error(e);
    }
    _b.onSessionPutBack = () => unawaited(_onSessionPutBack());
    await _loadChatPrefs();
    if (live) {
      CrashReport.build = DarsConfig.build;
      CrashReport.send = _b.reportError;
    }
    checkAppVersion();
    unawaited(_loadLook()); // Batch 3: font and curricula chosen in Admin → Settings
    await _takeRecoveryLink(); // Batch 3 (3.2): the web app was opened from a password-reset link
    // Build 83 (test 6.5: Wi-Fi off, a green loading screen for 90+ s): the start never waits on the network.
    // The profile and chats saved on this device show first; tutors, the profile and everything else load in
    // the background, each with a time limit.
    unawaited(_loadTutorsLimited().then((_) => notifyListeners()));
    if (_b.hasSavedSession) {
      final cached = await _readProfileCache();
      var ok = cached;
      if (_b.uid != null && !cached) {
        // no copy on this device yet (first start of this build): the profile is needed before anything shows
        try {
          ok = await _loadProfile().timeout(bootNetLimit);
          if (ok) await _saveProfileCache();
        } catch (_) {
          ok = false;
        }
      } else if (_b.uid == null && ok) {
        _scheduleRestore(); // saved sign-in could not be refreshed yet (offline)
      }
      if (ok) {
        loggedIn = true;
        await _loadChatCache(); // offline start: the chats saved on the phone (replaced once they load)
        await _loadListsCache(); // tester 18 Dec: the lessons and notifications too
        if (_b.uid != null) unawaited(_bootOnline(profileFresh: !cached));
      }
    }
    booting = false;
    notifyListeners();
    _syncPushAccount();
    if (loggedIn) {
      Ringer.askPermission();
      Future.delayed(const Duration(seconds: 4), () => checkFullScreen(prompt: true));
      Future.delayed(const Duration(seconds: 2), _handleLaunchAction);
      Future.delayed(const Duration(seconds: 2), _handlePushOpen);
      _setupPush();
    }
    Future.delayed(const Duration(milliseconds: 1500), checkLaunchLink);
    if (_recovery != RecoveryLink.none) Future.delayed(const Duration(milliseconds: 600), _showRecovery);
    if (loggedIn) unawaited(loadAgeChanges());
  }

  /// Build 83: the longest the start waits on the network for anything (then it goes on without it).
  static const bootNetLimit = Duration(seconds: 6);

  /// Build 83: the profile is loading in the background after a start from the copy on this device.
  bool _bootLoading = false;

  /// Build 83: the network part of the start, after the screens already show the saved profile and chats.
  Future<void> _bootOnline({required bool profileFresh}) async {
    _bootLoading = !profileFresh;
    try {
      if (!profileFresh) {
        try {
          if (await _loadProfile().timeout(const Duration(seconds: 20))) await _saveProfileCache();
        } catch (_) {/* offline: refresh() tries again */}
      }
    } finally {
      _bootLoading = false;
    }
    if (!loggedIn) return;
    try {
      await refresh().timeout(const Duration(seconds: 45));
    } catch (_) {/* slow or offline: live updates and the next refresh fill in */}
    if (loggedIn) _startRealtime();
    notifyListeners();
    // the Windows app's "your lesson started at 18:00" needs the lessons, which now load after the start
    if (Caps.desktop && loggedIn) unawaited(_deskMissedReminders());
  }

  /// Build 83: the tutors list with a time limit (offline it must not hold anything up).
  Future<void> _loadTutorsLimited() async {
    try {
      await _loadTutors().timeout(netCallLimit);
    } catch (_) {/* offline — retried on refresh */}
  }

  // ---- Batch 3 (3.4 / 05.3): look chosen in Admin → Settings ----
  Future<void> _loadLook() async {
    try {
      await AppFont.remember(await _b.setting('app_font')); // used from the next opening
    } catch (_) {}
    try {
      final hidden = await _b.setting('hidden_curricula');
      if (hidden is List) {
        MockData.curricula = MockData.curriculaShown([for (final h in hidden) '$h'], keep: [curriculumId]);
        notifyListeners();
      }
    } catch (_) {}
    // Subjects (20 Dec): the list in Admin → Subjects & levels (subjects the admin added, hidden ones only for
    // names). On a failed read the last list stays (the built-in 12 at first).
    try {
      final rows = await _b.subjectRows();
      final r = MockData.subjectsFromRows(rows);
      MockData.allSubjects = r.all;
      MockData.subjects = r.shown;
      notifyListeners();
    } catch (_) {}
  }

  // ---- Batch 3 (3.2): password reset link (web app) ----
  RecoveryLink _recovery = RecoveryLink.none;

  Future<void> _takeRecoveryLink() async {
    if (!kIsWeb || !live) return;
    final link = recoveryLinkOf(Uri.base);
    if (link == RecoveryLink.none) return;
    _recovery = link;
    if (link == RecoveryLink.ok) {
      try {
        await _b.takeRecoveryLink(Uri.base);
      } catch (e) {
        debugPrint('[dars-pw] reset link: $e');
        _recovery = RecoveryLink.failed;
      }
    }
    clearUrlFragment(); // the token must not stay in the address bar / history
  }

  void _showRecovery() {
    final nav = navigatorKey.currentState;
    final ctx = navigatorKey.currentContext;
    if (nav == null || ctx == null) return;
    final link = _recovery;
    _recovery = RecoveryLink.none;
    if (link == RecoveryLink.ok && loggedIn) {
      nav.push(MaterialPageRoute<void>(builder: (_) => const NewPasswordScreen()));
      return;
    }
    showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        key: const Key('reset-link-problem'),
        title: Text(_t('رابط تغيير كلمة المرور', 'Password reset link')),
        content: Text(link == RecoveryLink.expired
            ? _t('انتهت صلاحية هذا الرابط أو استُخدم من قبل. اطلب رابطاً جديداً من «نسيت كلمة المرور؟».',
                'This link has expired or was already used. Ask for a new one from "Forgot password?".')
            : _t('تعذّر فتح هذا الرابط. اطلب رابطاً جديداً من «نسيت كلمة المرور؟».',
                'This link could not be opened. Ask for a new one from "Forgot password?".')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(_t('حسناً', 'OK')))],
      ),
    );
  }

  /// The email this account signs in with (null: phone-only account).
  String? get accountEmail => live ? _b.accountEmail : null;

  /// "Forgot password?": always the same answer, so nobody learns whether an email has an account.
  Future<bool> sendPasswordReset(String email) async {
    try {
      await _b.sendPasswordReset(email);
      return true;
    } on AuthException catch (e) {
      if ((e.statusCode ?? '') == '429' || e.message.toLowerCase().contains('rate')) {
        say(_t('طلبات كثيرة. انتظر دقيقة ثم حاول مرة أخرى.', 'Too many requests. Wait a minute and try again.'), bad: true);
        return false;
      }
      return true; // e.g. unknown email: same answer as success
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<bool> setNewPassword(String password) async {
    try {
      await _b.setNewPassword(password);
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<bool> changePassword(String current, String next) async {
    final email = accountEmail;
    if (email == null) return false;
    try {
      await _b.changePassword(email: email, current: current, next: next);
      return true;
    } on AuthException catch (e) {
      final m = e.message.toLowerCase();
      say(m.contains('invalid') || m.contains('credentials')
          ? _t('كلمة المرور الحالية غير صحيحة.', 'The current password is not correct.')
          : Backend.errorText(e), bad: true);
      return false;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<bool> addEmail(String email) async {
    try {
      await _b.addEmail(email);
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  // ---- Batch 3 (3.3): year of birth changes ----
  /// My own waiting change (null: none).
  Map<String, dynamic>? myAgeChange;

  /// Parents: their linked children's changes waiting for them.
  List<Map<String, dynamic>> ageApprovals = const [];

  Future<void> loadAgeChanges() async {
    if (!live || !loggedIn) return;
    try {
      final rows = await _b.waitingAgeChanges();
      final me = _b.uid;
      myAgeChange = rows.where((r) => r['user_id'] == me).firstOrNull;
      ageApprovals = [for (final r in rows) if (r['user_id'] != me && r['approver'] == 'parent') r];
      notifyListeners();
    } catch (_) {}
  }

  /// Returns 'saved', 'parent' or 'admin' (waiting for them), or null when refused (the reason is shown).
  Future<String?> changeBirthYear(int year) async {
    try {
      final r = await _b.changeBirthYear(year);
      if (r['saved'] == true) {
        birthYear = year;
        await loadAgeChanges();
        return 'saved';
      }
      await loadAgeChanges();
      return '${r['approver'] ?? 'admin'}';
    } catch (e) {
      _error(e);
      return null;
    }
  }

  Future<void> cancelAgeChange() async {
    try {
      await _b.cancelAgeChange();
    } catch (e) {
      _error(e);
    }
    await loadAgeChanges();
  }

  Future<bool> decideAgeChange(int id, bool approve) async {
    try {
      await _b.decideAgeChange(id, approve);
      await loadAgeChanges();
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// A linked child's name for an age change (parents).
  String childName(String userId) {
    for (final c in childAccounts) {
      if ('${c['id'] ?? c['student_id'] ?? ''}' == userId) return '${c['full_name'] ?? c['name'] ?? ''}';
    }
    return '';
  }

  // ---- staying signed in ----
  static const _profileKey = 'dars.profile';
  Timer? _restoreTimer;

  Future<void> _saveProfileCache() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_profileKey, jsonEncode({'uid': _b.uid, 'role': role.name, 'name': name, 'phone': phone, 'avatar': avatarUrl, 'locale': locale.languageCode, 'level': levelId, 'curriculum': curriculumId}));
    } catch (_) {}
  }

  Future<bool> _readProfileCache() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_profileKey);
      if (raw == null) return false;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (m['uid'] != (_b.uid ?? _b.savedUid)) return false;
      role = UserRole.values.firstWhere((r) => r.name == m['role'], orElse: () => UserRole.student);
      name = '${m['name'] ?? ''}';
      phone = '${m['phone'] ?? ''}';
      avatarUrl = '${m['avatar'] ?? ''}';
      if (m['locale'] == 'en' || m['locale'] == 'ar') locale = Locale(m['locale'] as String);
      if (m['level'] is String) levelId = m['level'] as String; // Session 1 (10)
      if (m['curriculum'] is String) curriculumId = m['curriculum'] as String;
      return name.trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Keeps trying to wake the saved sign-in up (e.g. the phone was offline when the app opened).
  /// Round I1c: another tab of the same site pushed its sign-in into this app and the backend put ours back
  /// (or signed out when it could not). Reload everything as the right person; nothing from the other
  /// account stays on screen.
  Future<void> _onSessionPutBack() async {
    if (!loggedIn) return;
    if (!_b.hasSavedSession) {
      await logout();
      say(_t('تم تسجيل خروجك لأن حساباً آخر سجّل الدخول في نفس المتصفح.', 'You were signed out because another account signed in in this browser.'), bad: true);
      return;
    }
    try {
      if (await _loadProfile()) await _saveProfileCache();
    } catch (_) {}
    _startRealtime();
    await refresh();
  }

  void _scheduleRestore() {
    if (_restoreTimer?.isActive ?? false) return;
    _restoreTimer = Timer.periodic(const Duration(seconds: 10), (t) async {
      if (!loggedIn) {
        t.cancel();
        return;
      }
      if (!await _b.restore()) {
        if (!_b.hasSavedSession) {
          t.cancel();
          await logout(); // the account was signed out elsewhere / revoked
        }
        return;
      }
      t.cancel();
      try {
        if (await _loadProfile()) await _saveProfileCache();
      } catch (_) {}
      _startRealtime();
      await refresh();
    });
  }

  /// Reloads everything for the signed-in user (pull-to-refresh, after actions).
  Future<void> refresh() async {
    if (!live || _b.uid == null) return;
    // Session 1 (10): the app started offline on cached or default profile values; load the real ones now.
    if (!profileLoaded) {
      try {
        if (await _loadProfile()) await _saveProfileCache();
      } catch (_) {}
    }
    try {
      // Tester 18 Dec: each list loads on its own, so one that fails (no internet, a VPN) neither stops the
      // others nor turns into "nothing here": its screen says it could not load, keeping the list it had.
      await Future.wait([_loadPart('tutors', _loadTutors), _loadPart('wallet', _loadWallet), _loadPart('notifications', _loadNotifications)]);
      unawaited(loadAgeChanges()); // Batch 3 (3.3)
      if (role != UserRole.tutor) unawaited(loadInvite()); // Feature 4 (20 Dec)
      unawaited(loadGroupLessonsOn()); // Feature 6 (21 Dec)
      unawaited(loadRecordingOn()); // Feature 7 (21 Dec)
      unawaited(loadPremium()); // Feature 9 (22 Dec)
      await _loadPart('lessons', _loadLessons);
      if (_lastLoadError != null) {
        final e = _lastLoadError!;
        _lastLoadError = null;
        throw e;
      }
      // Batch 4 (6.2): the alarms before each lesson, planned again with the newest lessons.
      LocalAlarms.onStart = offerLessonStart; // Session 1 (6)
      LocalAlarms.inLesson = (id) => !shouldOfferLessonStart(lessonId: id, callRoom: _inCall ? _callRoomNow : ''); // Build 83
      // Feature 6: one alarm per group lesson for the tutor (each paid seat is a lesson of its own).
      unawaited(LocalAlarms.plan(role == UserRole.tutor ? oneAlarmPerGroup(tutorLessons, (l) => l.groupId) : lessons, ar: locale.languageCode == 'ar'));
      await _loadConversations();
      if (role == UserRole.tutor) {
        await _loadLiveRequests();
      } else {
        await _loadPackages();
      }
    } catch (e) {
      _error(e);
    }
    notifyListeners();
  }

  Future<bool> _loadProfile() async {
    final p = await _b.myProfile();
    if (p == null) return false;
    final r = '${p['role']}';
    role = r == 'tutor' ? UserRole.tutor : (r == 'parent' ? UserRole.parent : UserRole.student);
    name = (p['full_name'] as String?) ?? '';
    avatarUrl = (p['avatar_url'] as String?) ?? '';
    phone = (p['phone'] as String?) ?? (p['email'] as String?) ?? '';
    levelId = (p['level_id'] as String?) ?? levelId;
    curriculumId = (p['curriculum_id'] as String?) ?? curriculumId;
    profileLoaded = true; // Session 1 (10)
    birthYear = (p['birth_year'] as num?)?.toInt();
    if (p['locale'] == 'en' || p['locale'] == 'ar') locale = Locale(p['locale'] as String);
    unawaited(loadTermsStatus());
    if (role != UserRole.tutor) {
      unawaited(refreshFamily());
      return name.trim().isNotEmpty;
    }

    final tp = await _b.myTutorProfile();
    if (tp == null) return false;
    tutorVerification = '${tp['verification']}';
    rejectionReason = tp['rejection_reason'] as String?;
    try {
      tutorDocs = await _b.myTutorDocuments();
      pendingTutorChanges = await _b.myPendingTutorChanges();
    } catch (_) {}
    final dnd = tp['dnd_until'] == null ? null : Backend.time(tp['dnd_until']);
    // Session 2 (O.3): "I'm available now" is the tutor's own switch; do-not-disturb only pauses it.
    tutorAvailable = tp['available_now'] == true;
    dndUntil = dnd != null && dnd.isAfter(DateTime.now()) ? dnd : null;
    instantBooking = tp['instant_booking'] != false;
    packagesEnabled = ((tp['max_package_discount'] as num?) ?? 0) > 0;
    final pd = tp['package_discounts'];
    if (pd is Map) {
      for (final h in const [4, 8, 12, 20]) {
        packageDiscounts[h] = ((pd['$h'] as num?) ?? 0).toInt();
      }
    } else if (packagesEnabled) {
      // saved before Round F: the server charged a share of the largest discount
      final mx = ((tp['max_package_discount'] as num?) ?? 0).toInt();
      packageDiscounts..[4] = (mx * .25).round().clamp(1, 50).toInt()..[8] = (mx * .5).round()..[12] = (mx * .75).round()..[20] = mx;
    }
    realtimeMode = tp['realtime_any_time'] == false ? 'working' : 'any';
    try {
      workHours = [
        for (final x in await _b.myWorkHours())
          WorkPeriod((x['weekday'] as num).toInt(), WorkPeriod.parse('${x['start_time']}'), WorkPeriod.parse('${x['end_time']}')),
      ];
    } catch (_) {}
    try {
      dutyHours = [
        for (final x in await _b.myDutyHours())
          WorkPeriod((x['weekday'] as num).toInt(), WorkPeriod.parse('${x['start_time']}'), WorkPeriod.parse('${x['end_time']}')),
      ];
    } catch (_) {/* a server without batch 10: no duty hours */}
    final subjects = await _b.mySubjects();
    _me = Backend.tutorFromRow({...tp, 'id': _b.uid, 'full_name': name, 'subject_ids': subjects, 'avatar_url': avatarUrl});
    myTrialPrice = tp['trial_price'] == null ? null : (tp['trial_price'] as num).toDouble();
    myStartStep = scheduleStep(tp['start_step']); // Batch 6 (12.2)
    return name.trim().isNotEmpty && '${tp['headline'] ?? ''}'.trim().isNotEmpty;
  }

  /// Tutors who switched "available" on right now (all of them, not only the first page).
  int onlineTutors = 0;

  /// App start: only the first 30 tutors (best match for this student) — no reviews (Stage 3 B3).
  /// Before, all tutors (up to 500, ~400 KB) and 500 reviews were downloaded at every start.
  Future<void> _loadTutors() async {
    final res = await Future.wait([
      _b.searchTutors(interests: interests.toList()),
      _b.searchTutors(available: true, limit: 1).catchError((_) => <Map<String, dynamic>>[]),
    ]);
    final list = [for (final r in res[0]) Backend.tutorFromRow(r, interests: interests)];
    onlineTutors = res[1].isEmpty ? 0 : ((res[1].first['total_count'] as num?)?.toInt() ?? 0);
    // Keep tutors seen elsewhere (search pages, chats) so they can still be opened by id.
    final ids = {for (final t in list) t.id};
    final kept = tutors.where((t) => !ids.contains(t.id)).toList();
    tutors
      ..clear()
      ..addAll(list)
      ..addAll(kept);
    unawaited(loadTutorExtras(ids)); // Batch 5: badges and stats for the cards
    unawaited(_loadReviewBadges());
  }

  // ── Batch 5 (6.3, 9.1, 9.2): one-tap rating, profile stats, quality badges ─────────────────────────────────
  /// Stats and badges by tutor id, filled in after a list or a profile loads.
  final Map<String, TutorExtras> tutorExtras = {};

  /// The badges a student can give (the owner's list once loaded).
  List<ReviewBadge> reviewBadges = defaultBadges;

  Future<void> _loadReviewBadges() async {
    try {
      final list = await _b.reviewBadges();
      if (list.isNotEmpty) reviewBadges = list;
    } catch (_) {/* an older server: the suggested list */}
  }

  Future<void> loadTutorExtras(Iterable<String> ids) async {
    if (!live) return;
    final list = ids.toSet().toList();
    try {
      for (var i = 0; i < list.length; i += 100) {
        tutorExtras.addAll(await _b.tutorExtras(list.sublist(i, i + 100 < list.length ? i + 100 : list.length)));
      }
      notifyListeners();
    } catch (_) {/* an older server or offline: no badges or stats shown */}
  }

  /// One tap on a star sends the rating at once; badges and a comment can follow ([badges] / [comment] null = keep).
  /// Returns false when it could not be sent (the message is shown).
  Future<bool> rateLesson(Lesson l, int stars, {List<String>? badges, String? comment}) async {
    void rated() {
      l.reviewed = true; // Build 83: only once the server has the rating
      notifyListeners();
    }
    if (!live) {
      rated();
      return true;
    }
    try {
      await withNetRetry(() => _b.rateLesson(l.id, stars, badges: badges, comment: comment));
      rated();
      return true;
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202') {
        // a server without batch 5: the older call (no badges)
        try {
          await withNetRetry(() => _b.rpc('leave_review', {'p_lesson': l.id, 'p_stars': stars, 'p_comment': (comment ?? '').trim().isEmpty ? null : comment!.trim()}));
          rated();
          return true;
        } catch (e2) {
          _error(e2);
          return false;
        }
      }
      _error(e);
      return false;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// What the student gave before (to add a comment later).
  Future<Map<String, dynamic>?> myLessonReview(Lesson l) async {
    if (!live) return null;
    try {
      return await _b.myLessonReview(l.id);
    } catch (_) {
      return null;
    }
  }

  /// Loads the tutors of my own lessons, packages and chats that are not known yet (the app start
  /// only loads the first 30 of the list), so they show their real name, photo, price and subjects.
  /// Tutors no longer in the public list stay placeholders ([Tutor.stub]) — never priced or booked from.
  Future<void> _ensureTutors(Iterable<String> ids) async {
    final missing = missingTutorIds(ids, tutorById);
    for (var i = 0; i < missing.length; i += 100) {
      try {
        final part = missing.sublist(i, i + 100 < missing.length ? i + 100 : missing.length);
        rememberTutors([for (final r in await _b.tutorsByIds(part)) Backend.tutorFromRow(r, interests: interests)]);
      } catch (_) {/* offline: placeholders for now, filled in on the next load */}
    }
  }

  /// Adds tutors from a search page to the known list (so tutorById finds them).
  void rememberTutors(Iterable<Tutor> list) {
    for (final t in list) {
      final i = tutors.indexWhere((x) => x.id == t.id);
      if (i >= 0) {
        tutors[i] = t;
      } else {
        tutors.add(t);
      }
    }
  }

  /// One page of the tutor list from the server. Returns the tutors and how many match in all.
  Future<({List<Tutor> items, int total})> searchTutors({
    String query = '',
    String? subject,
    String gender = 'all',
    num? priceMin,
    num? priceMax,
    String sort = 'best',
    int offset = 0,
    bool available = false,
    bool instant = false,
    bool packages = false,
    bool inPerson = false,
    String? level,
    String? curriculum,
  }) async {
    final rows = await _b.searchTutors(
      level: level,
      curriculum: curriculum,
      query: query,
      subject: subject,
      gender: gender,
      priceMin: priceMin,
      priceMax: priceMax,
      sort: sort,
      offset: offset,
      available: available,
      instant: instant,
      packages: packages,
      inPerson: inPerson,
      interests: interests.toList(),
    );
    final items = [for (final r in rows) Backend.tutorFromRow(r, interests: interests)];
    rememberTutors(items);
    unawaited(loadTutorExtras(items.map((t) => t.id))); // Batch 5
    final total = rows.isEmpty ? offset : ((rows.first['total_count'] as num?)?.toInt() ?? offset + rows.length);
    return (items: items, total: total);
  }

  /// The tutor with the full "about" text, for the profile screen (null if not found / offline).
  Future<Tutor?> tutorDetails(String id) async {
    if (!live) return null;
    try {
      final r = await _b.tutorRow(id);
      if (r == null) return null;
      final t = Backend.tutorFromRow(r, interests: interests);
      rememberTutors([t]);
      unawaited(loadTutorExtras([t.id])); // Batch 5
      return t;
    } catch (_) {
      return null;
    }
  }

  /// A tutor's reviews, 20 at a time, loaded when the profile opens.
  Future<List<Review>> tutorReviews(String tutorId, {int offset = 0}) async {
    if (!live) return const [];
    final rows = await _b.tutorReviews(tutorId, offset: offset);
    return rows.map((r) {
      final c = (r['comment'] as String?) ?? '';
      final d = Backend.time(r['created_at']);
      return Review(const L('طالب في درس', 'Dars student'), (r['stars'] as num?)?.toInt() ?? 5, L(c, c),
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
          id: '${r['id'] ?? ''}', reply: '${r['reply'] ?? ''}', lessons: (r['student_lessons'] as num?)?.toInt() ?? 0);
    }).toList();
  }

  Future<void> _loadWallet() async {
    final bal = await _b.walletBalance();
    final tx = await _b.walletTx();
    walletBalance = bal;
    if (role == UserRole.tutor) {
      tutorConfirmed = bal;
      tutorHeld = 0;
      try {
        final w = await _b.myWallet(); // server with Round F: only the available part can be paid out
        if (w != null) {
          tutorConfirmed = ((w['available'] as num?) ?? bal).toDouble();
          tutorHeld = ((w['held'] as num?) ?? 0).toDouble();
          earningsHoldHours = ((w['hold_hours'] as num?) ?? 48).toInt();
        }
      } catch (_) {/* older server */}
    }
    transactions
      ..clear()
      ..addAll(tx.map(Backend.txFromRow));
    if (role == UserRole.tutor) return;
    try {
      payTo = await _b.payToAccounts();
      final h = await _b.setting('unpaid_hold_hours');
      unpaidHoldHours = h is num && h > 0 ? h.toInt() : 6;
      final rows = await _b.myTopUps();
      topUps
        ..clear()
        ..addAll(rows.map(Backend.paymentFromRow));
    } catch (_) {/* payments by transfer not set up on this server yet */}
  }

  // ---------- "please update" switch ----------
  /// True when the admin requires a newer app build than this one (min_app_build setting).
  bool updateRequired = false;

  /// Checks min_app_build (on start and whenever the app comes back to the front).
  /// Builds without a build number (older versions, local builds) are never blocked.
  /// Round E5: phone sign-in is offered only when the owner switched it on (admin setting "phone_signin").
  bool get phoneSignIn => !live || Backend.phoneChannel != 'off';

  Future<void> loadPhoneSetting() async {
    if (!live) return;
    try {
      final v = '${await _b.setting('phone_signin') ?? 'off'}';
      final c = v == 'sms' || v == 'whatsapp' ? v : 'off';
      if (c != Backend.phoneChannel) {
        Backend.phoneChannel = c;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<bool> linkPhone(String phoneNumber) async {
    try {
      await _b.linkPhone(phoneNumber);
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<bool> verifyLinkedPhone(String phoneNumber, String code) async {
    try {
      await _b.verifyLinkedPhone(phoneNumber, code);
      phone = Backend.e164(phoneNumber);
      notifyListeners();
      say(_t('تم ربط رقم الهاتف بحسابك', 'Phone number added to your account'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// Build 107 (8): the support WhatsApp number from Admin → Settings ('' = none set, or the old placeholder).
  String supportWhatsApp = '';

  /// Round F: Syrian pounds for display (rate and display currency from admin Settings).
  Future<void> loadCurrency() async {
    if (!live) return;
    try {
      supportWhatsApp = supportWhatsAppDigits(await _b.setting('support_whatsapp'));
    } catch (_) {}
    try {
      final r = await _b.setting('usd_to_syp');
      final c = await _b.setting('display_currency');
      final rate = r is num ? r.toDouble() : double.tryParse('${r ?? 0}') ?? 0;
      final show = '${c ?? 'SYP'}' != 'USD';
      if (rate != Money.sypPerUsd || show != Money.showSyp) {
        Money.sypPerUsd = rate > 0 ? rate : 0;
        Money.showSyp = show;
        notifyListeners();
      }
    } catch (_) {/* older server or offline: dollars */}
  }

  @override
  void notifyListeners() {
    Money.arabic = locale.languageCode == 'ar';
    ServerText.arabic = Money.arabic;
    super.notifyListeners();
  }

  /// Round H1: the Arabic for the server's English texts (kept for offline starts).
  Future<void> loadServerTexts() async {
    if (!live) return;
    try {
      await ServerText.save(await _b.serverTexts());
      notifyListeners();
    } catch (_) {/* older server or offline: the saved copy, or English */}
  }

  Future<void> checkAppVersion() async {
    unawaited(loadPhoneSetting());
    unawaited(loadCurrency());
    unawaited(loadServerTexts());
    if (!live || DarsConfig.build <= 0) return;
    try {
      final v = await _b.setting('min_app_build');
      final min = v is num ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
      final need = DarsConfig.build < min;
      if (need != updateRequired) {
        updateRequired = need;
        notifyListeners();
      }
    } catch (_) {/* offline: check again next time */}
  }

  // ---------- paying by transfer (wallet top-up, or a booking) ----------
  /// Payment method value for a pay-to key ('bank' → 'bank_transfer').
  static String methodValue(String key) => key == 'bank' ? 'bank_transfer' : key;

  /// Batch 3-fix (B.3): the balance and history again (wallet screen opened or pulled, a wallet change came in).
  /// For every account type: students' balance, tutors' earnings.
  Future<void> reloadWallet() async {
    if (!live || _b.uid == null) return;
    try {
      await _loadWallet();
      notifyListeners();
    } catch (_) {}
  }

  /// A wallet change arrived live: one reload for a burst of rows (a booking writes several).
  late final _walletChanged = Debounced(walletReloadDelay, () => unawaited(reloadWallet()));
  LiveChannel? _walletChannel;

  /// Reloads the balance (the booking screen calls it so a credit added a moment ago shows at once).
  Future<void> refreshWallet() async {
    if (!live || role == UserRole.tutor) return;
    try {
      await _loadWallet();
      notifyListeners();
    } catch (_) {}
  }

  /// Starts a wallet top-up; returns where to send the money (null if refused — the reason is shown).
  Future<TransferInfo?> requestTopUp(double amount, String methodKey) async {
    if (!live) {
      say(_t('الشحن متاح في النسخة الحقيقية فقط.', 'Top-up works in the live app only.'));
      return null;
    }
    try {
      final r = await _b.rpc('request_top_up', {'p_amount': amount, 'p_method': methodValue(methodKey)}) as Map;
      _loadWallet().then((_) => notifyListeners()).catchError((_) {});
      return Backend.transferFromJson(r);
    } catch (e) {
      _error(e);
      return null;
    }
  }

  /// Transfer details for a payment that is waiting (a booking, or a top-up started earlier).
  Future<TransferInfo?> transferFor(String paymentId, String methodKey) async {
    try {
      final r = await _b.rpc('transfer_instructions', {'p_payment': paymentId, 'p_method': methodValue(methodKey)}) as Map;
      return Backend.transferFromJson(r);
    } catch (e) {
      _error(e);
      return null;
    }
  }

  /// Uploads the transfer screenshot and sends it for checking. True when it was received.
  Future<bool> submitReceipt(TransferInfo info, Uint8List bytes, String fileName, String? mime) async {
    if (bytes.length > 5 * 1024 * 1024) {
      say(_t('الصورة كبيرة جداً (الحد 5 ميغابايت).', 'The picture is too big (5 MB max).'), bad: true);
      return false;
    }
    final e0 = _ext(fileName, 'jpg');
    final ext = const {'jpg', 'jpeg', 'png', 'webp', 'pdf'}.contains(e0) ? e0 : 'jpg';
    final type = mime ?? (ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg')));
    try {
      final stored = await _b.uploadReceipt(bytes, ext, type);
      await _b.rpc('submit_bank_receipt', {'p_payment': info.paymentId, 'p_receipt_url': stored, 'p_method': info.method});
      await refresh();
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  // ---- Tester 18 Dec: a list that could not load is never shown as empty ----
  /// The lists ('lessons', 'notifications', 'wallet', 'tutors') whose last load failed.
  final Set<String> loadFailed = {};

  /// The lists that loaded (from the server or from this device) at least once since sign-in.
  final Set<String> loadedOnce = {};
  Object? _lastLoadError;

  /// The last lessons and notifications, kept on this device so they still show when Dars opens offline.
  final Map<String, dynamic> _listsCache = {};
  bool listsFromCache = false;

  /// The list could not load: its screen shows "could not load, try again", never "nothing here".
  bool listFailed(String part) => loadFailed.contains(part);

  /// Nothing to show yet and the list has not loaded: a spinner, not an empty state.
  bool listWaiting(String part) => live && loggedIn && !loadedOnce.contains(part) && !loadFailed.contains(part);

  Future<void> _loadPart(String part, Future<void> Function() load) async {
    try {
      await load();
      loadFailed.remove(part);
      loadedOnce.add(part);
    } catch (e) {
      loadFailed.add(part);
      _lastLoadError ??= e;
    }
  }

  /// "Try again" on a list that could not load.
  Future<void> retryLoad() => refresh();

  Future<void> _loadNotifications() async {
    final rows = await _b.notifications();
    _applyNotifications(rows);
    loadedOnce.add('notifications');
    loadFailed.remove('notifications');
    _listsCache['notifications'] = rows;
    unawaited(_saveListsCache());
  }

  void _applyNotifications(List<Map<String, dynamic>> rows) {
    notifications
      ..clear()
      ..addAll(rows.map(Backend.notificationFromRow));
  }

  Future<void> _saveListsCache() async {
    final uid = _b.uid;
    if (!live || uid == null) return;
    await ChatCache.save(uid, {'role': role.name, ..._listsCache}, kind: 'lists');
  }

  /// Shows the lessons and notifications saved on this device (only when none are shown yet).
  Future<void> _loadListsCache() async {
    final uid = _b.uid ?? _b.savedUid;
    if (!live || uid == null) return;
    final m = await ChatCache.read(uid, kind: 'lists');
    if (m == null || m['role'] != role.name) return;
    try {
      if (notifications.isEmpty && m['notifications'] is List) {
        final rows = [for (final r in (m['notifications'] as List)) Map<String, dynamic>.from(r as Map)];
        _applyNotifications(rows);
        _listsCache['notifications'] = rows;
        loadedOnce.add('notifications');
      }
      final l = m['lessons'];
      if (l is Map && (role == UserRole.tutor ? tutorLessons : lessons).isEmpty) {
        final rows = [for (final r in (l['rows'] as List)) Map<String, dynamic>.from(r as Map)];
        final names = {for (final e in (l['names'] as Map).entries) '${e.key}': '${e.value}'};
        final reviewed = {for (final x in (l['reviewed'] as List)) '$x'};
        _applyLessons(rows, names, reviewed);
        _listsCache['lessons'] = l;
        loadedOnce.add('lessons');
      }
      listsFromCache = true;
    } catch (_) {}
  }

  Future<void> _loadLessons() async {
    final asTutor = role == UserRole.tutor;
    final rows = await _b.myLessons(asTutor: asTutor);
    final reviewed = <String>{};
    if (!asTutor) {
      for (final r in await _b.myReviews()) {
        reviewed.add('${r['lesson_id']}');
      }
    }
    final names = await _b.names(rows.map((r) => '${asTutor ? r['student_id'] : r['tutor_id']}'));
    if (!asTutor) await _ensureTutors(rows.map((r) => '${r['tutor_id']}'));
    _applyLessons(rows, names, reviewed);
    loadedOnce.add('lessons');
    loadFailed.remove('lessons');
    _listsCache['lessons'] = {'rows': rows, 'names': names, 'reviewed': reviewed.toList()};
    listsFromCache = false;
    unawaited(_saveListsCache());
  }

  void _applyLessons(List<Map<String, dynamic>> rows, Map<String, String> names, Set<String> reviewed) {
    final asTutor = role == UserRole.tutor;
    final list = <Lesson>[];
    for (final r in rows) {
      if (asTutor) {
        final sid = '${r['student_id']}';
        list.add(Backend.lessonFromRow(r, tutor: me, studentName: _name(names[sid], const L('طالب', 'Student'))));
      } else {
        final tid = '${r['tutor_id']}';
        final t = tutorById(tid) ?? Backend.stubTutor(tid, names[tid] ?? '');
        list.add(Backend.lessonFromRow(r, tutor: t, studentName: const L('أنت', 'You'), reviewed: reviewed.contains('${r['id']}')));
      }
    }
    if (asTutor) {
      tutorLessons
        ..clear()
        ..addAll(list);
      tutorPending = pendingEarnings(list); // Session 2 (9): not the bookings still waiting for my answer
    } else {
      lessons
        ..clear()
        ..addAll(list);
    }
  }

  Future<void> _loadPackages() async {
    final rows = await _b.myPackages();
    final names = await _b.names(rows.map((r) => '${r['tutor_id']}'));
    await _ensureTutors(rows.map((r) => '${r['tutor_id']}'));
    packages
      ..clear()
      ..addAll(rows.map((r) {
        final id = '${r['id']}';
        final tid = '${r['tutor_id']}';
        return HoursPackage(
          id: id.substring(0, 6).toUpperCase(),
          remoteId: id,
          tutor: tutorById(tid) ?? Backend.stubTutor(tid, names[tid] ?? ''),
          totalHours: (r['total_hours'] as num).toInt(),
          usedHours: ((r['used_minutes'] as num?) ?? 0) / 60.0,
          discount: (r['discount_pct'] as num?)?.toInt() ?? 0,
          active: r['status'] == 'active',
          price: ((r['price'] as num?) ?? 0).toDouble(),
          subjectId: '${r['subject_id'] ?? ''}', // Build 83: the subject chosen when buying (older rows: none)
        );
      }));
  }

  String _photoFor(String id, Tutor? tutor) {
    final t = tutor?.photoUrl ?? '';
    return t.isNotEmpty ? t : (_b.photos[id] ?? '');
  }

  /// Profile photo of someone I have a chat or lesson with ('' = show initials).
  String photoOf(String userId) => userId.isEmpty ? '' : (_b.photos[userId] ?? '');

  /// [changedOnly]: fetch only chats with a message after the last load (and their newest messages);
  /// the other chats stay as they are. Returns false when nothing changed.
  Future<bool> _loadConversations({bool changedOnly = false}) async {
    final uid = _b.uid!;
    if (changedOnly && _chatsSyncedAt == null) changedOnly = false;
    // Ask from a little before the last load (a message saved at that same moment is not missed),
    // then keep only chats whose time differs from what is already shown.
    final since = changedOnly ? DateTime.parse(_chatsSyncedAt!).subtract(const Duration(seconds: 10)).toUtc().toIso8601String() : null;
    // Hide any old chat someone opened with themselves.
    var rows = (await _b.conversations(since: since)).where((r) => r['student_id'] != r['tutor_id']).toList();
    if (changedOnly) rows = rows.where((r) => _chatStamps['${r['id']}'] != '${r['last_message_at']}').toList();
    if (!changedOnly) _chatStamps.clear();
    String? newest = changedOnly ? _chatsSyncedAt : null;
    for (final r in rows) {
      newest = laterServerTime(newest, r['last_message_at'] as String?);
      _chatStamps['${r['id']}'] = '${r['last_message_at']}';
    }
    _chatsSyncedAt = changedOnly ? (newest ?? _chatsSyncedAt) : newest;
    if (changedOnly && rows.isEmpty) return false;
    final others = {for (final r in rows) '${r['id']}': '${r['student_id'] == uid ? r['tutor_id'] : r['student_id']}'};
    final names = await _b.names(others.values);
    await _ensureTutors([for (final r in rows) if (r['student_id'] == uid) '${r['tutor_id']}']);
    final msgs = await _b.messagesFor(rows.map((r) => '${r['id']}').toList());
    if (!changedOnly) unawaited(ChatCache.save(uid, {'rows': rows, 'names': names, 'msgs': msgs}));
    chatsFromCache = false;
    _applyConversations(uid, rows, names, msgs, changedOnly: changedOnly);
    return true;
  }

  // ---- Round G3: mute, pin and drafts (kept on this phone) ----
  /// Muted chats: no notification on this phone for their messages (calls still ring). The phone's own
  /// notification code reads the same list ("dars_muted", ids joined by commas).
  final Set<String> mutedChats = {};
  final List<String> pinnedChats = []; // newest pin first
  final Map<String, String> drafts = {};
  static const maxPinned = 3;
  static const _mutedKey = 'dars_muted';
  static const _pinnedKey = 'dars_pinned';
  static const _draftsKey = 'dars.drafts';
  Timer? _draftSave;

  Future<void> _loadChatPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      List<String> ids(String? v) => (v ?? '').split(',').where((x) => x.isNotEmpty).toList();
      mutedChats
        ..clear()
        ..addAll(ids(p.getString(_mutedKey)));
      pinnedChats
        ..clear()
        ..addAll(ids(p.getString(_pinnedKey)));
      final d = jsonDecode(p.getString(_draftsKey) ?? '{}');
      drafts.clear();
      if (d is Map) {
        for (final e in d.entries) {
          if ('${e.value}'.trim().isNotEmpty) drafts['${e.key}'] = '${e.value}';
        }
      }
    } catch (_) {}
  }

  Future<void> _saveChatPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_mutedKey, mutedChats.join(','));
      await p.setString(_pinnedKey, pinnedChats.join(','));
      await p.setString(_draftsKey, jsonEncode(drafts));
    } catch (_) {}
  }

  bool isMuted(Conversation c) => c.id.isNotEmpty && mutedChats.contains(c.id);
  bool isPinned(Conversation c) => c.id.isNotEmpty && pinnedChats.contains(c.id);

  void toggleMute(Conversation c) {
    if (c.id.isEmpty) return;
    if (!mutedChats.remove(c.id)) mutedChats.add(c.id);
    unawaited(_saveChatPrefs());
    notifyListeners();
  }

  /// False when [maxPinned] chats are already pinned.
  bool togglePin(Conversation c) {
    if (c.id.isEmpty) return false;
    if (!pinnedChats.remove(c.id)) {
      if (pinnedChats.length >= maxPinned) return false;
      pinnedChats.insert(0, c.id);
    }
    unawaited(_saveChatPrefs());
    notifyListeners();
    return true;
  }

  /// The chat list: pinned chats first (newest pin first), then the others in their usual order.
  List<Conversation> get sortedConversations => orderChats(conversations, pinnedChats);

  String draftOf(Conversation c) => c.id.isEmpty ? '' : (drafts[c.id] ?? '');

  /// Keeps what I typed but did not send (saved shortly after I stop typing).
  void setDraft(Conversation c, String text, {bool now = false}) {
    if (c.id.isEmpty) return;
    final t = text.trim().isEmpty ? '' : text;
    if ((drafts[c.id] ?? '') == t) {
      // typed changes were already kept without refreshing the list: closing the chat refreshes it now
      if (now) Future(notifyListeners);
      return;
    }
    if (t.isEmpty) {
      drafts.remove(c.id);
    } else {
      drafts[c.id] = t.length > 4000 ? t.substring(0, 4000) : t;
    }
    _draftSave?.cancel();
    if (now) {
      unawaited(_saveChatPrefs());
      Future(notifyListeners); // called while a chat screen closes: the list shows the draft after that
    } else {
      _draftSave = Timer(const Duration(milliseconds: 800), () => unawaited(_saveChatPrefs()));
    }
  }

  // ---- Round G3: the chats are kept on the phone, so they still show when Dars starts offline ----
  bool chatsFromCache = false;

  /// Shows the chats saved on the phone (only when nothing is shown yet). True when some were shown.
  Future<bool> _loadChatCache() async {
    final uid = _b.uid ?? _b.savedUid;
    if (!live || uid == null || conversations.isNotEmpty) return false;
    final m = await ChatCache.read(uid);
    if (m == null) return false;
    try {
      final rows = [for (final r in (m['rows'] as List)) Map<String, dynamic>.from(r as Map)];
      final names = {for (final e in (m['names'] as Map).entries) '${e.key}': '${e.value}'};
      final msgs = [for (final r in (m['msgs'] as List)) Map<String, dynamic>.from(r as Map)];
      if (rows.isEmpty) return false;
      _applyConversations(uid, rows, names, msgs, changedOnly: false, fromCache: true);
      chatsFromCache = true;
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _applyConversations(String uid, List<Map<String, dynamic>> rows, Map<String, String> names, List<Map<String, dynamic>> msgs,
      {required bool changedOnly, bool fromCache = false}) {
    final others = {for (final r in rows) '${r['id']}': '${r['student_id'] == uid ? r['tutor_id'] : r['student_id']}'};
    final byConv = <String, List<Map<String, dynamic>>>{};
    for (final m in msgs) {
      byConv.putIfAbsent('${m['conversation_id']}', () => []).add(m);
    }
    final next = <Conversation>[];
    final pendingAnnounce = <(String, Message)>[];
    for (final r in rows) {
      final id = '${r['id']}';
      final other = others[id]!;
      final iAmStudent = r['student_id'] == uid;
      final tutor = iAmStudent ? (tutorById(other) ?? Backend.stubTutor(other, names[other] ?? '')) : null;
      final mrows = byConv[id] ?? const [];
      final messages = [for (final m in mrows) Backend.messageFromRow(m, uid)]..removeWhere((m) => m.hiddenFromMe);
      final unread = mrows.where((m) => m['sender_id'] != null && m['sender_id'] != uid && m['read_at'] == null && m['blocked'] != true).length;
      // Re-use the object an open chat screen is holding, so new messages appear there.
      Conversation? c;
      for (final x in conversations) {
        if (x.id == id) c = x;
      }
      if (_seenReady) {
        final known = c?.messages.map((x) => x.remoteId).toSet() ?? const <int>{};
        for (final m in messages) {
          if (!m.mine && m.remoteId != 0 && !known.contains(m.remoteId)) pendingAnnounce.add((id, m));
        }
      }
      if (c != null) {
        // Messages still on their way to the server stay at the end, in the order they were sent.
        final unsent = <Message>[];
        final used = <int>{};
        for (final x in c.messages) {
          if (!x.mine || x.remoteId != 0 || !(x.sending || x.failed)) continue;
          final j = messages.indexWhere((s) =>
              s.mine && !used.contains(s.remoteId) && _sameMessage(x, s) && s.time.isAfter(x.time.subtract(const Duration(minutes: 2))));
          if (j >= 0) {
            used.add(messages[j].remoteId);
          } else {
            unsent.add(x);
          }
        }
        // Older messages already loaded by scrolling up stay in front of the newest page.
        final newIds = {for (final m in messages) m.remoteId};
        final first = messages.isEmpty ? null : messages.first;
        final older = first == null
            ? const <Message>[]
            : c.messages
                .where((x) =>
                    x.remoteId != 0 &&
                    !newIds.contains(x.remoteId) &&
                    (x.time.isBefore(first.time) || (x.time == first.time && x.remoteId < first.remoteId)))
                .toList();
        if (older.isEmpty) c.hasOlder = mrows.length >= Backend.pageSize;
        final merged = placeFailedByTime([...older, ...messages, ...unsent]); // Launch fixes: failed ones by time
        c.messages
          ..clear()
          ..addAll(merged);
        c.unread = identical(c, activeConversation) ? 0 : unread;
        c.online = tutor?.available ?? false;
        c.photo = _photoFor(other, tutor);
      } else {
        c = Conversation(
          id: id,
          name: tutor?.name ?? _name(names[other], const L('طالب', 'Student')),
          color: tutor?.color ?? Backend.colorFor(other),
          tutor: tutor,
          counterpartId: other,
          messages: messages,
          unread: unread,
          online: tutor?.available ?? false,
          photo: _photoFor(other, tutor),
        )..hasOlder = mrows.length >= Backend.pageSize;
      }
      next.add(c);
    }
    // Keep chats that are still being created on the server.
    final pending = conversations.where((c) => c.id.isEmpty).toList();
    // Changed-only reload: the chats that did not change keep their place after the changed ones.
    final nextIds = {for (final c in next) c.id};
    final unchanged = changedOnly ? conversations.where((c) => c.id.isNotEmpty && !nextIds.contains(c.id)).toList() : const <Conversation>[];
    conversations
      ..clear()
      ..addAll(pending)
      ..addAll(next)
      ..addAll(unchanged);
    // Messages that arrived while realtime was asleep (app in background, poll fallback).
    for (final (id, m) in pendingAnnounce) {
      for (final c in next) {
        if (c.id == id) _announce(c, m);
      }
    }
    if (!fromCache) _seenReady = true;
  }

  Future<void> _loadLiveRequests() async {
    if (tutorVerification != 'approved') {
      liveRequests.clear();
      return;
    }
    final rows = await _b.openLiveRequests();
    liveRequests
      ..clear()
      ..addAll(rows.map(_liveFromRow));
  }

  LiveRequest _liveFromRow(Map<String, dynamic> r) {
    final lvl = MockData.levels.firstWhere((l) => l.id == r['level_id'], orElse: () => MockData.levels[3]);
    return LiveRequest(
      id: '${r['id']}',
      studentName: const L('طالب', 'Student'),
      subject: MockData.subject((r['subject_id'] as String?) ?? 'math').name,
      level: lvl.name,
      text: (r['body'] as String?) ?? '',
      voiceSeconds: (r['voice_sec'] as num?)?.toInt() ?? 0,
      // The request card counts down from created + 120 s; align it with the server's expiry.
      created: Backend.time(r['expires_at']).subtract(const Duration(seconds: 120)),
      color: Backend.colorFor('${r['id']}'),
    );
  }

  // ---- Round G2: "last seen" ----
  Timer? _presence;
  void _presenceTick() {
    _presence?.cancel();
    _presence = null;
    if (!live || !_foreground || _b.uid == null) return;
    unawaited(_b.touchPresence().catchError((_) {}));
    _presence = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_foreground && _b.uid != null) unawaited(_b.touchPresence().catchError((_) {}));
    });
  }

  /// When the other person of this chat was last seen (null = unknown or an older server).
  Future<DateTime?> lastSeen(Conversation c) async {
    final other = c.counterpartId ?? '';
    if (!live || other.isEmpty) return null;
    try {
      return await _b.lastSeen(other);
    } catch (_) {
      return null;
    }
  }

  /// "typing…" for one chat: [onTyping] runs when the other person types; returns a sender for my typing
  /// and a closer. Nothing when the chat is not on the server yet.
  ({void Function() typing, Future<void> Function() close})? typingLink(Conversation c, void Function() onTyping) {
    if (!live || c.id.isEmpty || _b.uid == null) return null;
    final me = _b.uid!;
    final ch = _b.typingChannel(c.id);
    try {
      ch.onBroadcast(event: 'typing', callback: (p) {
        final inner = p['payload'];
        final body = inner is Map ? inner : p;
        if ('${body['u'] ?? ''}' != me) onTyping();
      }).subscribe();
    } catch (_) {
      return null;
    }
    var last = DateTime.fromMillisecondsSinceEpoch(0);
    return (
      typing: () {
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds < 2500) return; // a few signals, not one per key
        last = now;
        unawaited(_sendTyping(ch, me));
      },
      close: () => _b.closeChannel(ch),
    );
  }

  Future<void> _sendTyping(LiveChannel ch, String me) async {
    try {
      await ch.sendBroadcastMessage(event: 'typing', payload: {'u': me});
    } catch (_) {}
  }

  /// Chat broadcast (19 Dec): bumped by [_stopRealtime], so a start whose settings read finishes after a stop
  /// (sign-out, account switch, a newer start) opens nothing.
  int _realtimeGen = 0;

  void _startRealtime() {
    _stopRealtime();
    _presenceTick();
    // Batch 8: whether the public channels stay open beside the private ones (until batch L).
    // Chat broadcast (19 Dec): and whether chat comes by private broadcast. Read first (at most 5 s), so the
    // channel opens the right way; on a failed read the last values stay.
    final gen = _realtimeGen;
    unawaited(_b.refreshRealtimeMode().catchError((_) {}).whenComplete(() {
      if (gen == _realtimeGen && _channel == null) _openRealtime();
    }));
    _schedulePoll();
  }

  void _openRealtime() {
    // Round I1 (1.1): every live event is checked against the account that opened this channel, so a late event
    // of a signed-out / switched account never shows here.
    final me = _b.uid;
    bool current() => liveEventCurrent(subscribedFor: me, signedIn: _b.uid, loggedIn: loggedIn);
    try {
      _channel = _b.listen(
        onMessage: (r) {
          if (current()) _onRemoteMessage(r);
        },
        onNotification: (r) {
          if (!current() || !notificationIsMine(r, me)) return; // never someone else's notification
          final n = Backend.notificationFromRow(r);
          notifications.insert(0, n);
          final data = r['data'];
          if (data is Map && data['type'] == 'missed_call') _ringCancelled('${data['room'] ?? ''}');
          // Batch 4 (12.1, 6.2): a nudge, or a lesson that starts now, rings here too (push skips an open app).
          if (data is Map && (data['type'] == 'nudge' || data['type'] == 'lesson_start') && (data['urgent'] == true || data['urgent'] == 'true')) {
            final lessonId = '${data['lesson_id'] ?? ''}';
            // Build 83: already inside that lesson (its room or call is open here): no ring and no box.
            final inThatLesson = data['type'] == 'lesson_start' && !shouldOfferLessonStart(lessonId: lessonId, callRoom: _inCall ? _callRoomNow : '');
            // Session 1 (6): the phone already rings for the start by itself (a planned alarm): don't ring twice.
            if (!inThatLesson && !(data['type'] == 'lesson_start' && LocalAlarms.plannedHere(lessonId, 'start'))) {
              // Night session 24 Dec (5): "starts now" only when it does, by this device's clock
              final startsAt = data['type'] == 'lesson_start' ? DateTime.tryParse('${data['starts_at'] ?? ''}')?.toLocal() : null;
              final early = startsAt == null ? null : lessonStartText(startsAt, DateTime.now(), ar: locale.languageCode == 'ar');
              unawaited(LocalAlarms.alert(
                title: early?.title ?? _t(n.title.ar, n.title.en),
                body: early == null || startsAt!.difference(DateTime.now()).inSeconds <= 60 ? _t(n.body.ar, n.body.en) : early.body,
                key: '$lessonId${data['type']}${data['by_user'] ?? ''}',
                open: data['type'] == 'nudge' ? 'notifications' : 'lessons',
              ));
            }
            // Session 1 (6): a lesson that starts now gets a box with Join, not only a line at the bottom.
            if (data['type'] == 'lesson_start') offerLessonStart(lessonId);
          }
          // With push on, the phone shows it itself (also when the app is closed): don't show it twice.
          if ((!_onScreen || kIsWeb) && !_pushReady && _deskAllows(data is Map && data['type'] == 'reminder' ? DeskEvent.reminder : DeskEvent.notification)) {
            Ringer.notify(title: _t(n.title.ar, n.title.en), body: _t(n.body.ar, n.body.en), data: n.data);
          }
          final title = '${r['title']}';
          if (title.isNotEmpty) say(_t(n.title.ar, n.title.en));
          // Session 2 leftovers (11): open screens (the workspace) reload when a notice arrives.
          noticeTick++;
          switch (noticeReload(title, data)) {
            case NoticeReload.everything:
              _loadProfile().then((_) => refresh());
            case NoticeReload.lessons:
              notifyListeners();
              _loadLessons().then((_) => notifyListeners()).catchError((_) {});
            case NoticeReload.nothing:
              notifyListeners();
          }
        },
        onLiveRequest: role == UserRole.tutor
            ? (_) {
                if (current()) _loadLiveRequests().then((_) => notifyListeners()).catchError((_) {});
              }
            : null,
        onMessageUpdate: (r) {
          if (current()) _onRemoteMessageUpdate(r);
        },
        // (Re)connected: send anything that could not go out while offline, pick up what was missed.
        onConnected: () {
          _realtimeUp = true;
          retryFailedMessages();
          if (_realtimeDropped) {
            _realtimeDropped = false;
            _fallbackReload();
          }
          _schedulePoll();
        },
        onDisconnected: () {
          if (_realtimeUp) _realtimeDropped = true;
          _realtimeUp = false;
          _schedulePoll();
        },
      );
    } catch (_) {}
    try {
      _walletChannel = _b.listenWallet(() {
        if (current()) _walletChanged();
      });
    } catch (_) {}
    _schedulePoll();
  }

  /// Safety-net reload: every 90 s while live updates are connected, every 20 s while they are down,
  /// never in the background (see [fallbackReloadEvery]).
  void _schedulePoll() {
    _poll?.cancel();
    _poll = null;
    final every = fallbackReloadEvery(foreground: _foreground || Caps.desktop, realtimeConnected: _realtimeUp);
    if (every == null || _b.uid == null) return;
    _poll = Timer(every, () async {
      await _fallbackReload();
      if (_b.uid != null) _schedulePoll();
    });
  }

  bool _reloading = false;
  int _downTicks = 0;

  /// Session 2 leftovers (11): goes up by one with each new notification; open screens watch it to reload.
  int noticeTick = 0;

  /// Only the chats that changed since the last load, plus open live-help requests for tutors.
  /// While live updates are down, every 5th reload is a full one, so "read" ticks (which do not
  /// change a chat's last-message time) still arrive.
  Future<void> _fallbackReload() async {
    if (_reloading || _b.uid == null) return;
    _reloading = true;
    try {
      if (role == UserRole.tutor) await _loadLiveRequests();
      final full = fullReloadDue(realtimeConnected: _realtimeUp, tick: _realtimeUp ? 0 : ++_downTicks);
      await _loadConversations(changedOnly: !full);
      // Session 2 leftovers (11): lessons too, so the lists change without a restart.
      if (lessonsReloadDue(realtimeConnected: _realtimeUp, fullReload: full)) {
        try {
          await _loadLessons();
        } catch (_) {}
      }
      // Test round 1 (Y.5, 23 Dec): «Group lessons» on the home screen showed only after pulling down to refresh
      // when Dars switched them on while the app was open. Checked again with this reload (every 90 s at most).
      await loadGroupLessonsOn();
      notifyListeners();
    } catch (_) {
    } finally {
      _reloading = false;
    }
  }

  Timer? _unknownChatReload;

  void _stopRealtime() {
    _realtimeGen++;
    _poll?.cancel();
    _poll = null;
    _unknownChatReload?.cancel();
    _unknownChatReload = null;
    _realtimeUp = false;
    _realtimeDropped = false;
    final ch = _channel;
    _channel = null;
    if (ch != null) _b.unlisten(ch).catchError((_) {});
    _walletChanged.cancel();
    final w = _walletChannel;
    _walletChannel = null;
    if (w != null) _b.unlisten(w).catchError((_) {});
  }

  /// Same message, local copy vs. the server's row (files by their stored path, others by text + kind).
  static bool _sameMessage(Message local, Message server) {
    if (server.url.isNotEmpty || local.url.isNotEmpty) return local.url == server.url;
    final kindOk = local.type == server.type ||
        (local.type == MsgType.video && server.type == MsgType.file) ||
        (local.type == MsgType.file && server.type == MsgType.video);
    final text = local.type == MsgType.voice ? '🎤' : local.text;
    return kindOk && text == server.text;
  }

  void _onRemoteMessage(Map<String, dynamic> r) {
    final cid = '${r['conversation_id']}';
    Conversation? c;
    for (final x in conversations) {
      if (x.id == cid) c = x;
    }
    if (c == null) {
      // A new chat of mine (or, for an admin account, someone else's chat: the reload only ever lists my own).
      // Bursts are merged into one reload.
      _unknownChatReload ??= Timer(const Duration(seconds: 2), () {
        _unknownChatReload = null;
        if (loggedIn) _loadConversations().then((_) => notifyListeners()).catchError((_) {});
      });
      return;
    }
    final m = Backend.messageFromRow(r, _b.uid);
    if (m.hiddenFromMe) return; // hidden by the contact filter: never shown to the other person
    if (c.messages.any((x) => x.remoteId == m.remoteId)) return;
    if (m.mine) {
      // My own message coming back from the server: swap it in for the local copy, keeping its place.
      // (Oldest unconfirmed match first: messages are posted in order, so they come back in order.)
      final i = c.messages.indexWhere((x) => x.mine && x.remoteId == 0 && _sameMessage(x, m));
      if (i >= 0) {
        c.messages[i] = m.withPreviewOf(c.messages[i]);
        notifyListeners();
        return;
      }
    }
    c.messages.add(m);
    if (c.messages.any((x) => x.failed && x.remoteId == 0)) {
      final sorted = placeFailedByTime(c.messages); // Launch fixes: a newer message goes after an older failed one
      c.messages
        ..clear()
        ..addAll(sorted);
    }
    _announce(c, m, live: true);
    if (!m.mine) {
      if (identical(c, activeConversation)) {
        _b.markRead(c.id).catchError((_) {});
      } else {
        c.unread++;
      }
    }
    if (conversations.remove(c)) conversations.insert(0, c);
    notifyListeners();
  }

  /// A message changed on the server — the other person read it (double tick).
  void _onRemoteMessageUpdate(Map<String, dynamic> r) {
    final id = (r['id'] as num?)?.toInt() ?? 0;
    if (id == 0) return;
    for (final c in conversations) {
      if (c.id != '${r['conversation_id']}') continue;
      final i = c.messages.indexWhere((x) => x.remoteId == id);
      if (i < 0) return;
      final m = Backend.messageFromRow(r, _b.uid);
      if (m.hiddenFromMe) {
        c.messages.removeAt(i); // a piece of a split number, hidden after it was shown
      } else {
        c.messages[i] = m.withPreviewOf(c.messages[i]);
      }
      notifyListeners();
      return;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _restoreTimer?.cancel();
    _stopRealtime();
    super.dispose();
  }

  // =====================================================================
  // session actions
  // =====================================================================
  void toggleLocale() {
    locale = locale.languageCode == 'ar' ? const Locale('en') : const Locale('ar');
    notifyListeners();
    if (live && _b.uid != null) _b.updateProfile({'locale': locale.languageCode}).catchError((_) {});
    _setupPush(); // notification texts in the new language
  }

  /// Live mode: send the sign-in code by SMS/WhatsApp. Throws with a readable message on failure.
  Future<void> sendCode(String phoneNumber, UserRole asRole) => _b.sendPhoneCode(phoneNumber, asRole, birthYear: signUpBirthYear);

  /// 24 Dec: the year chosen on the age step, sent when a new account is created (null = signing in only).
  int? signUpBirthYear;

  /// 24 Dec: an under-age sign-up the age step refused, for Admin → Today (no personal data). Never blocks the screen.
  void noteSignUpRefusal(UserRole asRole, AgeRefusal why) {
    if (!live || why == AgeRefusal.none) return;
    unawaited(_b.noteSignUpRefusal(asRole.name, why == AgeRefusal.under13 ? 'under_13' : 'adult_only').catchError((Object _) {}));
  }

  /// 24 Dec: an account made before the age step has no year yet: saved before anything else (the server checks it).
  Future<void> saveBirthYear(int year) async {
    if (live && birthYear == null) {
      await _b.updateProfile({'birth_year': year});
      await refreshFamily();
    }
    birthYear = year;
    notifyListeners();
  }

  /// Live mode: check the code. Returns true when the account is already set up (go straight in).
  Future<bool> verifyCode(String phoneNumber, String code) async {
    await _b.verifyPhoneCode(phoneNumber, code);
    return _afterSignIn();
  }

  /// Live mode: email + password sign-in / sign-up. Returns true when the account is already set up.
  Future<bool> emailAuth(String email, String password, UserRole asRole, {required bool create}) async {
    await _b.emailSignIn(email, password, asRole, create: create, birthYear: create ? signUpBirthYear : null);
    return _afterSignIn();
  }

  Future<bool> _afterSignIn() async {
    final ready = await _loadProfile();
    if (ready) {
      await _saveProfileCache();
      Ringer.askPermission();
      loggedIn = true;
      Future.delayed(const Duration(seconds: 4), () => checkFullScreen(prompt: true));
      Future.delayed(const Duration(seconds: 1), _offerPendingJoin);
      await refresh();
      _startRealtime();
      _setupPush();
      notifyListeners();
    }
    return ready;
  }

  void login({required UserRole asRole, required String phoneNumber}) {
    if (live) {
      _saveProfileCache();
      Ringer.askPermission();
      loggedIn = true;
      notifyListeners();
      refresh();
      _startRealtime();
      _setupPush();
      return;
    }
    role = asRole;
    phone = phoneNumber;
    loggedIn = true;
    notifyListeners();
  }

  void switchRole() {
    if (live) {
      say(_t('نوع الحساب يُحدد عند التسجيل — سجّل الخروج وادخل بحساب آخر', 'The account type is set at sign-up — sign out and use another account'));
      return;
    }
    role = role == UserRole.tutor ? UserRole.student : UserRole.tutor;
    notifyListeners();
  }

  Future<void> logout() async {
    loggedIn = false;
    tutorTab = 0;
    studentTab = 0;
    notifyListeners();
    if (!live) return;
    _restoreTimer?.cancel();
    _stopRealtime();
    try {
      (await SharedPreferences.getInstance()).remove(_profileKey);
    } catch (_) {}
    unawaited(ChatCache.clear()); // Round G3: the chats saved on this phone go too
    chatsFromCache = false;
    listsFromCache = false;
    loadFailed.clear();
    loadedOnce.clear();
    _listsCache.clear();
    mutedChats.clear();
    pinnedChats.clear();
    drafts.clear();
    unawaited(_saveChatPrefs());
    // The phone itself drops this account's pushes from now on, even if the server cannot be told below
    // (phone test, 22 Nov 2026: a signed-out dual app still rang).
    await Push.setAccount('');
    // A sign-in left unused for hours is refreshed first, or the server refuses the token removal below.
    try {
      await _b.restore().timeout(const Duration(seconds: 6));
    } catch (_) {}
    // This phone stops getting this account's notifications. Also when this session never saved the token
    // (it started offline, e.g.): ask the phone for it, or the old account keeps ringing here (phone test,
    // 19 Nov 2026: a signed-out dual app still rang).
    String? token = _pushToken;
    if (token == null && !kIsWeb) {
      try {
        token = await Push.token().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    _pushToken = null;
    _pushReady = false;
    if (token != null) {
      try {
        await _b.removeDeviceToken(token);
      } catch (_) {}
    }
    try {
      await _b.signOut();
    } catch (_) {}
    unawaited(LocalAlarms.cancel()); // Batch 4: no alarms for the old account on this phone
    for (final l in [lessons, packages, conversations, notifications, transactions, tutorLessons, liveRequests]) {
      l.clear();
    }
    // Round I1 (1.1): nothing of the old account stays on screen (pop-ups, ringing).
    messengerKey.currentState?.clearSnackBars();
    unawaited(Ringer.stop());
    _me = null;
    tutorVerification = null;
    walletBalance = 0;
    tutorConfirmed = 0;
    tutorPending = 0;
    name = '';
    profileLoaded = false; // Session 1 (10)
    notifyListeners();
  }

  /// Saves the student/parent profile (name, level, curriculum, interests).
  Future<void> setProfile({String? fullName, String? level, String? curriculum, Set<String>? subjects, int? birthYear}) async {
    if (fullName != null && fullName.trim().isNotEmpty) name = fullName.trim();
    if (level != null) levelId = level;
    if (curriculum != null) curriculumId = curriculum;
    if (subjects != null) {
      interests
        ..clear()
        ..addAll(subjects);
    }
    notifyListeners();
    if (live) {
      // Round E3: the year of birth is saved once (the server refuses under 13 and later changes).
      // 24 Dec: saved first, so a refused year no longer leaves a finished profile behind.
      if (birthYear != null && this.birthYear == null) {
        await _b.updateProfile({'birth_year': birthYear});
        this.birthYear = birthYear;
        await refreshFamily();
      }
      await _b.updateProfile({
        if (name.isNotEmpty) 'full_name': name,
        'level_id': levelId,
        'curriculum_id': curriculumId,
        'locale': locale.languageCode,
      });
    }
  }

  // =====================================================================
  // Round E3: age, parent approval, children, blocking, lesson attendance
  // =====================================================================
  int? birthYear;
  // Round E4: consent to the Terms & Privacy, and a deletion waiting.
  int termsVersion = 0;
  bool termsAccepted = true;
  /// Ticked on the sign-in screen: recorded on the server right after sign-in (no second question).
  bool consentTicked = false;
  DateTime? deletionAfter;
  bool get needsConsent => live && loggedIn && !termsAccepted;

  Future<void> loadTermsStatus() async {
    if (!live) return;
    try {
      final r = await _b.termsStatus();
      if (r == null) return;
      termsVersion = ((r['version'] as num?) ?? 1).toInt();
      termsAccepted = r['accepted'] == true;
      final d = r['deletion'];
      deletionAfter = d is Map && d['delete_after'] != null ? Backend.time(d['delete_after']) : null;
      if (!termsAccepted && consentTicked) await acceptTerms();
    } catch (_) {
      // an older backend without Round E: nothing to ask
    }
    notifyListeners();
  }

  Future<bool> acceptTerms() async {
    try {
      await _b.acceptTerms(termsVersion < 1 ? 1 : termsVersion);
      termsAccepted = true;
      notifyListeners();
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// "Delete my account": the server keeps it 14 days (signing in again can cancel), then removes it. Signs out.
  Future<bool> requestAccountDeletion() async {
    if (!live) return false;
    try {
      await _b.requestAccountDeletion();
      await logout();
      say(_t('سيُحذف حسابك بعد 14 يوماً. لإلغاء الحذف سجّل الدخول قبل ذلك.', 'Your account will be deleted in 14 days. Sign in before then to keep it.'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<void> cancelAccountDeletion() async {
    try {
      await _b.cancelAccountDeletion();
      deletionAfter = null;
      notifyListeners();
      say(_t('تم إلغاء حذف الحساب', 'Your account will be kept'));
    } catch (e) {
      _error(e);
    }
  }

  /// A student under 18 whose parent has not approved yet: {needed: true, code: 'ABCD2345'}.
  Map<String, dynamic>? parentCode;
  bool get waitingForParent => parentCode?['needed'] == true;
  /// Parent: linked child accounts and child profiles.
  List<Map<String, dynamic>> childAccounts = const [];
  List<Map<String, dynamic>> childProfiles = const [];
  Set<String> blockedUsers = {};

  static bool minorYear(int? y) => y != null && DateTime.now().year - y <= 18;

  Future<void> refreshFamily() async {
    if (!live) return;
    try {
      if (role == UserRole.student && minorYear(birthYear)) {
        parentCode = await _b.myParentCode();
      } else {
        parentCode = null;
      }
      if (role == UserRole.parent) {
        final r = await _b.myChildren();
        childAccounts = [for (final x in (r['accounts'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        childProfiles = [for (final x in (r['profiles'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
      }
      blockedUsers = (await _b.myBlockedUsers()).toSet();
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> linkChildAccount(String code) async {
    try {
      final r = await _b.linkChildAccount(code.trim());
      await refreshFamily();
      say(_t('تمت الموافقة على حساب ${r['name'] ?? ''}', 'Approved ${r['name'] ?? ''}\'s account'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<void> unlinkChildAccount(String studentId) async {
    try {
      await _b.unlinkChildAccount(studentId);
      await refreshFamily();
    } catch (e) {
      _error(e);
    }
  }

  Future<bool> saveChildProfile({String? id, required String name, String? level, int? birthYear}) async {
    if (!live) return true;
    try {
      await _b.saveChildProfile(id: id, name: name.trim(), level: level, birthYear: birthYear);
      await refreshFamily();
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<void> removeChildProfile(String id) async {
    try {
      await _b.removeChildProfile(id);
      await refreshFamily();
    } catch (e) {
      _error(e);
    }
  }

  Future<Map<String, dynamic>?> childActivity(String id) async {
    try {
      return await _b.childActivity(id);
    } catch (e) {
      _error(e);
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> childChatMessages(String conversationId, {DateTime? before}) async {
    try {
      return await _b.childChatMessages(conversationId, before: before);
    } catch (e) {
      _error(e);
      return const [];
    }
  }

  bool isBlocked(String userId) => blockedUsers.contains(userId);

  /// Block / unblock the other person of a chat: no messages or calls either way while blocked.
  Future<bool> setBlocked(String userId, bool blocked) async {
    if (!live || userId.isEmpty) return false;
    try {
      if (blocked) {
        await _b.blockUser(userId);
        blockedUsers = {...blockedUsers, userId};
      } else {
        await _b.unblockUser(userId);
        blockedUsers = {...blockedUsers}..remove(userId);
      }
      notifyListeners();
      say(blocked ? _t('تم الحظر. لا رسائل ولا مكالمات بينكما.', 'Blocked. No messages or calls between you.') : _t('تم إلغاء الحظر', 'Unblocked'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// Tutor application → shows up as "pending" in the admin dashboard.
  Future<void> registerTutor({
    required String fullName,
    required String gender,
    required String city,
    required Set<String> subjects,
    required Set<String> curricula,
    required bool online,
    required bool inPerson,
    required Map<String, double> fees,
    required String headline,
    required String about,
    String linkedin = '',
  }) async {
    if (fullName.trim().isNotEmpty) name = fullName.trim();
    if (!live) return;
    final h = headline.trim();
    await _b.saveTutorApplication(
      profile: {'full_name': name, 'gender': gender, if (city.trim().isNotEmpty) 'city': city.trim(), 'locale': locale.languageCode},
      tutor: {
        'headline': h.length > 80 ? h.substring(0, 80) : h,
        'about': about.trim().length > 1000 ? about.trim().substring(0, 1000) : about.trim(),
        'teaches_online': online,
        'teaches_in_person': inPerson,
        'hourly_price': double.parse((fees['high'] ?? fees.values.first).toStringAsFixed(2)),
        'max_package_discount': 0, // Round F: no package discount until the tutor sets one
        if (linkedin.trim().isNotEmpty) 'linkedin_url': linkedin.trim(),
      },
      subjects: subjects,
      curricula: curricula,
      levelPrices: fees,
    );
    await _b.submitTutorApplication();
    await _loadProfile();
  }

  /// Round E2: a verification document (kind 'id' | 'certificate' | 'cv') uploaded to the private tutor-docs bucket.
  /// 1.6: like [addTutorDocument], but returns the real reason when it fails (null = uploaded), so the
  /// documents screen can show it in a box instead of a pop-up that disappears.
  Future<String?> addTutorDocumentWhy(String kind, Uint8List bytes, String name, String mime) async {
    if (!live) return null;
    try {
      await _b.addTutorDocument(kind, bytes, mime.isEmpty ? _ext(name, 'jpg') : extForMime(mime), mime.isEmpty ? 'image/jpeg' : mime);
      tutorDocs = await _b.myTutorDocuments();
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('[dars-doc] upload failed: kind=$kind mime=$mime bytes=${bytes.length} error=$e');
      return '${Backend.errorText(e)}\n\n(${e.runtimeType}: $e)';
    }
  }

  Future<bool> addTutorDocument(String kind, Uint8List bytes, String name, String mime) async {
    if (!live) return true;
    if (bytes.length > 10 * 1024 * 1024) {
      say(_t('الملف كبير جداً (الحد 10 ميغابايت).', 'The file is too big (10 MB max).'), bad: true);
      return false;
    }
    try {
      await _b.addTutorDocument(kind, bytes, _ext(name, mime == 'application/pdf' ? 'pdf' : 'jpg'), mime);
      tutorDocs = await _b.myTutorDocuments();
      notifyListeners();
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  Future<void> removeTutorDocument(String id) async {
    if (!live) return;
    try {
      await _b.removeTutorDocument(id);
      tutorDocs = await _b.myTutorDocuments();
      notifyListeners();
    } catch (e) {
      _error(e);
    }
  }

  bool hasTutorDoc(String kind) => tutorDocs.any((d) => d['kind'] == kind);

  /// Sends my application again (e.g. after the Dars team asked for a clearer document).
  Future<bool> resubmitTutorApplication() async {
    if (!live) return true;
    try {
      await _b.submitTutorApplication();
      await _loadProfile();
      notifyListeners();
      say(_t('تم إرسال طلبك للمراجعة', 'Sent for review'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  // =====================================================================
  // media: chat photos / videos / voice notes, profile photo, intro video
  // =====================================================================
  final Map<String, ({String url, DateTime until})> _urlCache = {};

  /// A link that can be opened/played for a stored file ("<bucket>/<path>").
  Future<String> mediaUrl(String stored) async {
    if (stored.isEmpty) return '';
    final hit = _urlCache[stored];
    if (hit != null && hit.until.isAfter(DateTime.now())) return hit.url;
    try {
      final u = await _b.fileUrl(stored);
      _urlCache[stored] = (url: u, until: DateTime.now().add(const Duration(minutes: 50)));
      return u;
    } catch (_) {
      return '';
    }
  }

  static const maxUploadBytes = 45 * 1024 * 1024;

  static String _ext(String name, String fallback) {
    final i = name.lastIndexOf('.');
    final e = i < 0 ? '' : name.substring(i + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(e) ? e : fallback;
  }

  /// 18 Dec (review 1): the extension a chat file is stored with, or null when it may not be sent (not a known
  /// kind of file for [type], or its bytes are a program). A picture with an odd name keeps what its bytes say.
  static String? sendExt(MsgType type, String name, Uint8List bytes, String fallback) {
    final kind = switch (type) {
      MsgType.voice => ChatFileKind.voice,
      MsgType.image => ChatFileKind.image,
      MsgType.video => ChatFileKind.video,
      _ => ChatFileKind.doc,
    };
    if (looksLikeProgram(bytes)) return null;
    var ext = _ext(name, fallback);
    if (!fileTypeAllowed(ext, kind) && kind == ChatFileKind.image) {
      final sniffed = sniffMime(bytes);
      if (sniffed.startsWith('image/')) ext = extForMime(sniffed);
    }
    return fileTypeAllowed(ext, kind) ? ext : null;
  }

  /// Sends a photo / video / voice note in a chat: shows it right away, uploads, then posts the message.
  Future<bool> sendMedia(Conversation c, {required MsgType type, required Uint8List bytes, required String name, required String mime, int seconds = 0}) async {
    if (bytes.length > maxUploadBytes) {
      say(_t('الملف كبير جداً (الحد 45 ميغابايت).', 'The file is too big (45 MB max).'), bad: true);
      return false;
    }
    final draft = Message(mine: true, text: name, time: DateTime.now(), type: type, seconds: seconds, bytes: type == MsgType.image ? bytes : null, sending: live);
    c.messages.add(draft);
    if (conversations.remove(c)) conversations.insert(0, c);
    notifyListeners();
    if (!live) {
      final i = c.messages.indexOf(draft);
      if (i >= 0) c.messages[i] = Message(mine: true, text: name, time: draft.time, type: type, seconds: seconds, bytes: draft.bytes);
      notifyListeners();
      return true;
    }
    // Uploads run in the chat's send queue, so a text typed while a video uploads still lands after it.
    return _inOrder(c, () async {
      try {
        final id = await _ensure(c);
        final bucket = type == MsgType.voice ? 'voice-notes' : 'chat-files';
        final fallback = switch (type) { MsgType.voice => 'm4a', MsgType.image => 'jpg', MsgType.video => 'mp4', _ => 'bin' };
        final ext = sendExt(type, name, bytes, fallback);
        if (ext == null) {
          // 18 Dec (review 1): only known kinds of file go into a chat (the server refuses the rest too)
          c.messages.remove(draft);
          notifyListeners();
          say(fileTypeRefused(locale.languageCode == 'ar'), bad: true);
          return false;
        }
        final stored = await _b.upload(bucket, '$id/${DateTime.now().millisecondsSinceEpoch}.$ext', bytes, mime);
        final sent = draft.copyWith(text: type == MsgType.voice ? '🎤' : name, url: stored);
        final i = c.messages.indexOf(draft);
        if (i >= 0) c.messages[i] = sent;
        notifyListeners();
        await _pushNow(c, sent);
        return true;
      } catch (e) {
        c.messages.remove(draft);
        notifyListeners();
        _error(e);
        return false;
      }
    });
  }

  /// Loads the next page of older messages of a chat (when the user scrolls to the top).
  Future<void> loadOlder(Conversation c) async {
    if (!live || c.id.isEmpty || !c.hasOlder || c.loadingOlder) return;
    Message? oldest;
    for (final m in c.messages) {
      if (m.remoteId != 0) {
        oldest = m;
        break;
      }
    }
    if (oldest == null) {
      c.hasOlder = false;
      return;
    }
    c.loadingOlder = true;
    notifyListeners();
    try {
      final rows = await _b.olderMessages(c.id, oldest.time, oldest.remoteId);
      final have = {for (final m in c.messages) m.remoteId};
      final uid = _b.uid;
      final more = [
        for (final r in rows)
          if (!have.contains(Backend.messageFromRow(r, uid).remoteId)) Backend.messageFromRow(r, uid),
      ]..removeWhere((m) => m.hiddenFromMe);
      c.messages.insertAll(0, more);
      c.hasOlder = rows.length >= Backend.pageSize;
    } catch (e) {
      _error(e);
    } finally {
      c.loadingOlder = false;
      notifyListeners();
    }
  }

  /// Sends a "report this chat" to the Dars team. Returns true when it reached the server.
  Future<bool> reportConversation(Conversation c, String reason) async {
    final r = reason.trim();
    if (!live) return true;
    if (c.id.isEmpty || r.isEmpty) return false;
    try {
      await _b.reportConversation(c.id, r.length > 500 ? r.substring(0, 500) : r);
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  final Map<String, ({double hourly, Map<int, int> discounts})> _quotes = {};
  final Map<String, Map<String, double>> _levelPrices = {};

  /// Batch 3-fix2: the tutor's price for each study level he teaches (null in demo mode, offline or on an older
  /// server). The profile uses it to explain why levels cost differently.
  Future<Map<String, double>?> tutorPrices(Tutor t) async {
    if (!live || t.id.length < 20) return null;
    final hit = _levelPrices[t.id];
    if (hit != null) return hit;
    try {
      final r = await _b.tutorPrices(t.id);
      if (r.isEmpty) return null;
      return _levelPrices[t.id] = r;
    } catch (_) {
      return null;
    }
  }

  /// The price the server will charge for this tutor at my level (null in demo mode or offline).
  Future<({double hourly, Map<int, int> discounts})?> priceQuote(Tutor t) async {
    if (!live || t.id.length < 20) return null;
    final key = '${t.id}|$levelId';
    final hit = _quotes[key];
    if (hit != null) return hit;
    try {
      final r = await _b.priceQuote(t.id, levelId);
      if (r == null) return null;
      final d = Map<String, dynamic>.from((r['discounts'] as Map?) ?? const {});
      final q = (
        hourly: ((r['hourly'] as num?) ?? t.pricePerHour).toDouble(),
        discounts: {for (final e in d.entries) int.parse(e.key): ((e.value as num?) ?? 0).toInt()},
      );
      _quotes[key] = q;
      return q;
    } catch (_) {
      return null;
    }
  }

  // ---- sending in order ----
  // Each chat sends one message at a time, in the order they were written, so the server keeps
  // the same order the sender sees (voice notes / photos / videos upload first, then post).
  final Map<int, Future<void>> _sendQueue = {};

  Future<T> _inOrder<T>(Conversation c, Future<T> Function() job) {
    final key = identityHashCode(c);
    final prev = _sendQueue[key] ?? Future<void>.value();
    final next = prev.then((_) => job());
    _sendQueue[key] = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  /// Changes my name (and, for tutors, any part of the public profile).
  Future<bool> saveMyProfile({
    String? fullName,
    String? headline,
    String? about,
    int? years,
    bool? online,
    bool? inPerson,
    int? hourlyPrice,
    Set<String>? subjects,
    String? firstLesson,
  }) async {
    final n = fullName?.trim() ?? name;
    if (n.isEmpty) {
      say(_t('اكتب اسمك', 'Please enter your name'), bad: true);
      return false;
    }
    name = n;
    notifyListeners();
    if (!live) return true;
    try {
      await _b.updateProfile({'full_name': n});
      if (role == UserRole.tutor) {
        final h = headline?.trim();
        final a = about?.trim();
        final f = firstLesson?.trim(); // Batch 6 (9.5)
        await _b.updateTutor({
          if (h != null) 'headline': h.length > 80 ? h.substring(0, 80) : h,
          if (a != null) 'about': a.length > 1000 ? a.substring(0, 1000) : a,
          if (f != null && f != me.firstLessonText) 'first_lesson_text': f.length > 1000 ? f.substring(0, 1000) : f,
          if (years != null) 'years_experience': years.clamp(0, 60),
          if (online != null) 'teaches_online': online,
          if (inPerson != null) 'teaches_in_person': inPerson,
        });
        if (hourlyPrice != null && hourlyPrice > 0 && hourlyPrice != me.pricePerHour) await _b.updateTutorPrice(hourlyPrice.toDouble(), me.pricePerHour.toDouble());
        if (subjects != null && subjects.isNotEmpty) await _b.setMySubjects(subjects);
      }
      await _loadProfile();
      await _saveProfileCache();
      try {
        await _loadTutors();
      } catch (_) {}
      notifyListeners();
      say(role == UserRole.tutor && tutorVerification == 'approved' && pendingTutorChanges != null
          ? _t('تم الحفظ. التغييرات على الاسم والنبذة والسعر والفيديو تظهر للطلاب بعد مراجعة فريق درس.',
              'Saved. Changes to your name, about, prices and video go public after the Dars team reviews them.')
          : _t('تم حفظ الملف الشخصي', 'Profile saved'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// New profile photo (shown to students on the tutor card and in chats).
  Future<bool> setProfilePhoto(Uint8List bytes, String name, String mime) async {
    if (!live) return false;
    try {
      final stored = await _b.upload('avatars', 'avatar-${DateTime.now().millisecondsSinceEpoch}.${_ext(name, 'jpg')}', bytes, mime);
      avatarUrl = _b.publicUrl(stored);
      await _b.updateProfile({'avatar_url': avatarUrl});
      await _loadProfile();
      await _saveProfileCache();
      try {
        await _loadTutors();
      } catch (_) {}
      notifyListeners();
      say(_t('تم تحديث الصورة', 'Photo updated'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// Tutor intro video on the public profile ('' removes it).
  Future<bool> setIntroVideo(Uint8List? bytes, {String name = 'intro.mp4', String mime = 'video/mp4'}) async {
    if (!live) return false;
    if (bytes != null && bytes.length > maxUploadBytes) {
      say(_t('الفيديو كبير جداً (الحد 45 ميغابايت). اختر فيديو أقصر.', 'The video is too big (45 MB max). Choose a shorter one.'), bad: true);
      return false;
    }
    try {
      var url = '';
      if (bytes != null) {
        final stored = await _b.upload('tutor-media', 'intro-${DateTime.now().millisecondsSinceEpoch}.${_ext(name, 'mp4')}', bytes, mime);
        url = _b.publicUrl(stored);
      }
      await _b.updateTutor({'video_url': url.isEmpty ? null : url});
      await _loadProfile();
      try {
        await _loadTutors();
      } catch (_) {}
      notifyListeners();
      say(url.isEmpty ? _t('تم حذف الفيديو', 'Video removed') : _t('تم رفع فيديو التعريف', 'Intro video uploaded'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  bool isMe(Tutor t) => role == UserRole.tutor && (t.id == me.id || (live && t.id == _b.uid));

  // =====================================================================
  // tutor: my students
  // =====================================================================
  List<StudentSummary> get myStudents =>
      studentSummaries(tutorLessons, DateTime.now(), (l) => l.studentId.isNotEmpty ? l.studentId : _nameOf(l.studentName));

  /// Opens (or starts) the chat with one of my students.
  Future<Conversation?> chatWithStudent(String studentId, L name) async {
    for (final c in conversations) {
      if (c.counterpartId == studentId) return c;
    }
    if (!live) return null;
    try {
      final id = '${await _b.rpc('tutor_start_conversation', {'p_student': studentId})}';
      await _loadConversations();
      for (final c in conversations) {
        if (c.id == id || c.counterpartId == studentId) return c;
      }
    } catch (e) {
      _error(e);
    }
    return null;
  }

  // =====================================================================
  // notifications → open what they are about
  // =====================================================================
  Future<void> openNotification(AppNotification n) async {
    if (!n.read) {
      n.read = true;
      notifyListeners();
      if (live && n.remoteId != 0) _b.markNotificationRead(n.remoteId).catchError((_) {});
    }
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.popUntil((r) => r.isFirst);
    final d = n.data;
    final tutor = role == UserRole.tutor;
    // Batch 3 (3.3): a year-of-birth change — parents decide it, the child sees the result in Edit profile.
    if (d['type'] == 'age_change') {
      await openAgeApprovals();
      return;
    }
    final convId = '${d['conversation_id'] ?? ''}';
    if (convId.isNotEmpty) {
      Conversation? c;
      for (final x in conversations) {
        if (x.id == convId) c = x;
      }
      if (c == null) {
        try {
          await _loadConversations();
        } catch (_) {}
        for (final x in conversations) {
          if (x.id == convId) c = x;
        }
      }
      if (c != null) {
        tutor ? goTutorTab(3) : goTab(4);
        openChatRoute?.call(c);
        return;
      }
    }
    // Session 2 (P.3): a library answer opens the teaching tools, where the item and the reason are.
    final opens = noticeOpens(d, tutor: tutor);
    // Feature 5 (20 Dec): the weekly parent report.
    if (opens == NoticeOpen.weeklyReport) {
      nav.push(MaterialPageRoute(builder: (_) => WeeklyReportScreen(reportId: '${d['report_id']}')));
      return;
    }
    if (opens == NoticeOpen.teachingTools) {
      nav.push(MaterialPageRoute(builder: (_) => const TeachingToolsScreen()));
      return;
    }
    // Session 2 leftovers (13): a homework notice opens that homework in the student's workspace.
    if (opens == NoticeOpen.homework && live) {
      Homework? h;
      try {
        h = await _b.homeworkById('${d['homework_id']}');
      } catch (_) {}
      if (h != null) {
        final mode = switch (role) {
          UserRole.tutor => WorkspaceMode.tutor,
          UserRole.parent => WorkspaceMode.parent,
          UserRole.student => WorkspaceMode.student,
        };
        final hw = h;
        final name = tutor ? _studentNameOf(hw.studentId) : '';
        nav.push(MaterialPageRoute(
            builder: (_) => WorkspaceScreen(studentId: hw.studentId, studentName: name, mode: mode, openHomeworkId: hw.id)));
        return;
      }
    }
    // Session 2 (Q.4): a notice about one lesson (its summary, a request, a change) opens that lesson.
    if (opens == NoticeOpen.lesson && !d.containsKey('live_request_id')) {
      final id = '${d['lesson_id']}';
      Lesson? l = _lessonById(id);
      if (l == null) {
        try {
          await refresh();
        } catch (_) {}
        l = _lessonById(id);
      }
      if (l != null) {
        tutor ? goTutorTab(2) : goTab(3);
        final one = l;
        nav.push(MaterialPageRoute(builder: (_) => OneLessonScreen(lessonId: one.id, tutorView: tutor)));
        return;
      }
    }
    if (d.containsKey('live_request_id')) {
      tutor ? goTutorTab(1) : goTab(2);
    } else if (d.containsKey('lesson_id') || d.containsKey('package_id') || d.containsKey('payment_id')) {
      tutor ? goTutorTab(2) : goTab(3);
    } else if (d.containsKey('payout_id') || d.containsKey('review_id')) {
      tutor ? goTutorTab(0) : goTab(0);
    } else if (d['call'] == true) {
      tutor ? goTutorTab(3) : goTab(4);
    }
  }

  /// A student's name from my lessons (the workspace title), or '' when unknown.
  String _studentNameOf(String studentId) {
    for (final l in tutorLessons) {
      if (l.studentId == studentId) return _t(l.studentName.ar, l.studentName.en);
    }
    return '';
  }

  Lesson? _lessonById(String id) {
    for (final l in [...lessons, ...tutorLessons]) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// The type saved with one of my notifications (by its server id), null when it is not in the list.
  String? _notificationType(String id) {
    for (final n in notifications) {
      if ('${n.remoteId}' == id) return '${n.data['type'] ?? ''}';
    }
    return null;
  }

  /// Batch 3 (3.3) / 3-fix (E.6): a parent's "age change to approve" — from the bell or the phone's notification.
  Future<void> openAgeApprovals() async {
    await loadAgeChanges();
    final ctx = navigatorKey.currentContext;
    if (ctx != null && role == UserRole.parent && ctx.mounted) {
      showModalBottomSheet<void>(context: ctx, showDragHandle: true, isScrollControlled: true, builder: (_) => const AgeApprovalsSheet());
    }
  }

  /// Session 1 (6): "your lesson starts now" as a box with Join (web, Windows and an open phone app), once per
  /// lesson. Nothing when the lesson is not one of mine, has ended, or waits for the tutor's answer.
  final Set<String> _startOffered = {};
  Lesson? lessonToRing(String lessonId) {
    if (lessonId.isEmpty || _startOffered.contains(lessonId)) return null;
    final now = DateTime.now();
    for (final l in [...lessons, ...tutorLessons]) {
      if (l.id != lessonId) continue;
      if (l.status != LessonStatus.upcoming || l.awaitingTutor || !l.online) return null;
      if (!l.start.add(Duration(minutes: l.minutes)).isAfter(now)) return null;
      return l;
    }
    return null;
  }

  void offerLessonStart(String lessonId) {
    // Build 83: never over the lesson the person is already in (its room or its call is open here).
    if (!shouldOfferLessonStart(lessonId: lessonId, callRoom: _inCall ? _callRoomNow : '')) return;
    final l = lessonToRing(lessonId);
    final ctx = navigatorKey.currentContext;
    if (l == null || ctx == null || !ctx.mounted) return;
    _startOffered.add(lessonId);
    final who = role == UserRole.tutor ? l.studentName : l.tutor.name;
    showDialog<void>(
      context: ctx,
      builder: (d) => AlertDialog(
        key: const Key('lesson-start-ring'),
        icon: const Icon(Icons.notifications_active_rounded, color: Color(0xFF0E8F7E), size: 44),
        title: Text(lessonStartText(l.start, DateTime.now(), ar: locale.languageCode == 'ar').title, textAlign: TextAlign.center), // night 24 Dec (5)
        content: Text(_t('الدرس مع ${who.ar}', 'Lesson with ${who.en}'), textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(_t('ليس الآن', 'Not now'))),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(d);
              joinLesson(l);
            },
            icon: const Icon(Icons.videocam_rounded),
            label: Text(_t('دخول الدرس', 'Join')),
          ),
        ],
      ),
    );
  }

  /// Set by the shells: pushes the chat screen for a conversation.
  void Function(Conversation c)? openChatRoute;

  void _addLocalNotification(L title, L body, IconData icon, Color color, Map<String, dynamic> data) {
    notifications.insert(0, AppNotification(title, body, DateTime.now(), icon, color, data: data));
    notifyListeners();
  }

  // =====================================================================
  // meeting links opened from outside the app
  // =====================================================================
  Uri? _pendingJoin;
  String _joinAskedFor = '';

  Future<void> _openTutorFromLink(String id) async {
    final t = tutorById(id) ?? await tutorDetails(id);
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    if (t == null) {
      unawaited(showNotice(ctx, title: _t('الملف غير متاح', 'Profile not available'), text: _t('هذا المدرّس غير متاح الآن.', 'This tutor is not available right now.')));
      return;
    }
    await Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => TutorProfileScreen(tutor: t)));
  }

  // =====================================================================
  // 20 Dec batch: tutor start checklist (8) and "Report a problem" (10)
  // =====================================================================
  /// The tutor's start checklist from the server (null until loaded or on an older server).
  Map<String, dynamic>? tutorChecklist;

  Future<void> loadTutorChecklist() async {
    if (!live || role != UserRole.tutor) return;
    try {
      tutorChecklist = await _b.myTutorChecklist();
      notifyListeners();
    } catch (_) {/* an older server: no card */}
  }

  /// Opening the practice room ticks the checklist's "try the room".
  Future<void> markRoomTried() async {
    if (!live || role != UserRole.tutor) return;
    try {
      await _b.markRoomTried();
      if (tutorChecklist != null) unawaited(loadTutorChecklist());
    } catch (_) {}
  }

  /// Sends a problem report: the user's line, the screenshot (optional), build, device, network type and the last
  /// error. Never a password or a token (blanked here and again on the server). Throws when it could not be sent.
  Future<void> reportProblem({required String body, required String place, Uint8List? screenshot, String? lessonId}) async {
    if (!live) return;
    String? shot;
    if (screenshot != null) {
      try {
        shot = await _b.uploadProblemShot(screenshot);
      } catch (_) {/* the report goes without the picture */}
    }
    final info = await MediaBridge.deviceInfo();
    await withNetRetry(() => _b.reportProblem(problemParams(
          body: body,
          place: place,
          shotPath: shot,
          build: DarsConfig.build,
          platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
          device: info.device,
          network: info.network,
          lastError: CrashReport.lastError,
          lessonId: lessonId,
        )));
  }
  DateTime _joinAskedAt = DateTime(2000);

  Future<void> checkLaunchLink() async {
    final u = await MediaBridge.takeLaunchLink();
    if (u != null) _pendingJoin = u;
    _offerPendingJoin();
  }

  void _offerPendingJoin() {
    final u = _pendingJoin;
    if (u == null || !loggedIn) return;
    // 20 Dec (7): a tutor's shared profile link opens that tutor's page in the app.
    final tutorId = tutorIdFromLink(u);
    if (tutorId != null) {
      if (navigatorKey.currentContext == null) return;
      _pendingJoin = null;
      unawaited(_openTutorFromLink(tutorId));
      return;
    }
    final room = u.queryParameters['room'] ?? '';
    if (!RegExp(r'^[a-zA-Z0-9-]{8,64}$').hasMatch(room)) {
      _pendingJoin = null;
      return;
    }
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    _pendingJoin = null;
    final key = '$room|${u.queryParameters['video']}';
    final now = DateTime.now();
    if (_joinAskedFor == key && now.difference(_joinAskedAt).inSeconds < 60) return; // just asked about this link
    _joinAskedFor = key;
    _joinAskedAt = now;
    final video = u.queryParameters['video'] != '0';
    showDialog<void>(
      context: ctx,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.video_call_rounded, color: Color(0xFF0E8F7E), size: 44),
        title: Text(_t('الانضمام للجلسة؟', 'Join the session?'), textAlign: TextAlign.center),
        content: Text(
          _t('فتحت رابط جلسة على درس. هل تريد الانضمام الآن؟', 'You opened a Dars session link. Do you want to join now?'),
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(_t('ليس الآن', 'Not now'))),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(d);
              joinCall(room: room, video: video);
            },
            icon: const Icon(Icons.login_rounded),
            label: Text(_t('انضم', 'Join')),
          ),
        ],
      ),
    );
  }

  // =====================================================================
  // student actions
  // =====================================================================
  void toggleFavorite(String tutorId) {
    favorites.contains(tutorId) ? favorites.remove(tutorId) : favorites.add(tutorId);
    notifyListeners();
  }

  int get unreadMessages => conversations.fold(0, (s, c) => s + c.unread);
  int get unreadNotifications => notifications.where((n) => !n.read).length;

  Lesson? get nextLesson => nextUpcomingLesson(lessons, DateTime.now()); // Session 1 (11)

  /// Books a single lesson or buys a package. Returns the new lesson (single) or null (package).
  /// Live mode throws a readable error if the server refuses (slot taken, tutor unavailable…).
  Future<Lesson?> book({
    required Tutor tutor,
    required bool isPackage,
    required int hours,
    required int minutes,
    required DateTime start,
    required bool online,
    required double total,
    required double balanceUsed,
    required L subject,
    String? subjectId,
    String method = 'bank', // pay-to key of the transfer method (used when credit does not cover it)
    String notes = '',
    String? childId, // Round E3: a parent books for a child profile
    bool trial = false, // Round H4: the 20-minute trial lesson at the tutor's trial price
    bool? useBalance, // Round I1b: the "Use my balance" switch; the server decides how much (not a stale local balance)
  }) async {
    if (live) {
      // Session 1 (10): never book on a default study level; reload the profile, or let the server use its own.
      if (!profileLoaded) {
        try {
          await _loadProfile();
        } catch (_) {}
      }
      final pm = methodValue(method);
      final useWallet = useBalance ?? balanceUsed > 0;
      final Map res;
      if (trial && !isPackage) {
        res = await _b.bookTrialLesson(
            tutorId: tutor.id, start: start, subject: subjectId ?? tutor.subjectIds.first, online: online, useWallet: useWallet, method: pm);
      } else if (isPackage) {
        // Build 83: the package is for the subject the student chose (it was always the tutor's first one).
        final args = {'p_tutor': tutor.id, 'p_hours': hours, 'p_level': bookingLevel, 'p_use_wallet': useWallet, 'p_method': pm};
        final subj = subjectId ?? (tutor.subjectIds.isEmpty ? null : tutor.subjectIds.first);
        Future<Map> buy(Map<String, dynamic> a) async => await _b.rpc('buy_package', a) as Map;
        res = await buy({...args, if (subj != null) 'p_subject': subj}).catchError((Object e) {
          if (e is! PostgrestException || e.code != 'PGRST202' || subj == null) throw e;
          return buy(args); // an older server without p_subject
        });
      } else {
        res = await _b.rpc(childId == null ? 'book_lesson' : 'book_lesson_for_child', {
          if (childId != null) 'p_child': childId,
          'p_tutor': tutor.id,
          'p_starts_at': start.toUtc().toIso8601String(),
          'p_duration': minutes,
          'p_subject': subjectId ?? tutor.subjectIds.first,
          'p_level': bookingLevel,
          'p_mode': online ? 'online' : 'in_person',
          'p_use_wallet': useWallet,
          'p_method': pm,
          if (notes.trim().isNotEmpty) 'p_notes': notes.trim(),
        }) as Map;
      }
      lastAmountDue = ((res['amount_due'] as num?) ?? 0).toDouble();
      lastPaymentId = res['payment_id'] == null ? null : '${res['payment_id']}';
      await refresh();
      final id = res['lesson_id'];
      for (final l in lessons) {
        if (l.id == id) return l;
      }
      return null;
    }

    lastAmountDue = 0;
    lastPaymentId = null;
    walletBalance -= balanceUsed;
    transactions.insert(
      0,
      WalletTx(
        isPackage ? L('باقة $hours ساعات - ${tutor.name.ar}', '$hours-hour package - ${tutor.name.en}') : L('حجز درس - ${tutor.name.ar}', 'Lesson booking - ${tutor.name.en}'),
        -total - balanceUsed,
        DateTime.now(),
        const L('مدفوع', 'Paid'),
      ),
    );
    Lesson? created;
    if (isPackage) {
      packages.insert(
        0,
        HoursPackage(id: 'P${400 + packages.length}', tutor: tutor, totalHours: hours, usedHours: 0, discount: discountFor(tutor, hours), active: true, price: total + balanceUsed),
      );
    } else {
      created = Lesson(
        id: 'L${1100 + lessons.length}',
        tutor: tutor,
        studentName: const L('أنت', 'You'),
        subject: subject,
        start: start,
        minutes: minutes,
        online: online,
        status: LessonStatus.upcoming,
        price: total + balanceUsed,
      );
      lessons.add(created);
    }
    notifications.insert(
      0,
      AppNotification(const L('تم تأكيد الدفع والحجز', 'Payment & booking confirmed'), L('مع ${tutor.name.ar}', 'With ${tutor.name.en}'), DateTime.now(), Icons.verified_rounded, const Color(0xFF22B573)),
    );
    conversationFor(tutor);
    notifyListeners();
    return created;
  }

  // ── Round H part 2 ──────────────────────────────────────────────────────────────────────────────────────
  /// The tutor answers a review once (contact details are hidden by the server).
  Future<bool> replyToReview(Review r, String text) =>
      _run(() => _b.replyToReview(r.id, text.trim()), ok: _t('تم نشر ردّك', 'Your reply is published'));

  /// The tutor's 20-minute trial price; null turns the trial off.
  double? myTrialPrice;

  /// Batch 6 (12.2): the start times the tutor offers — every 60, 30 or 15 minutes.
  int myStartStep = 60;
  Future<bool> setTrialPrice(double? price) async {
    final ok = await _run(() => _b.setTrialPrice(price), ok: _t('تم الحفظ', 'Saved'));
    if (ok) {
      myTrialPrice = price;
      notifyListeners();
    }
    return ok;
  }

  /// "First lesson not right": within 24 h after the first lesson with a tutor, once per tutor.
  bool canAskFirstRefund(Lesson l) {
    if (!live || l.firstRefunded || l.childName.isNotEmpty) return false;
    final end = l.start.add(Duration(minutes: l.minutes));
    final now = DateTime.now();
    if (now.isBefore(end) || now.isAfter(end.add(const Duration(hours: 24)))) return false;
    if (l.status == LessonStatus.cancelled || l.state.isNotEmpty) return false;
    final same = lessons.where((o) => o.tutor.id == l.tutor.id && o.id != l.id);
    if (same.any((o) => o.firstRefunded)) return false;
    return !same.any((o) => o.status != LessonStatus.cancelled && o.start.isBefore(l.start));
  }

  Future<bool> firstLessonRefund(Lesson l) async {
    final ok = await _run(() => _b.firstLessonRefund(l.id),
        ok: _t('أُعيد مبلغ الدرس إلى رصيدك', 'The lesson amount is back in your balance'));
    if (ok) await refresh();
    return ok;
  }

  /// The tutor's short summary of a lesson, for the student (and the parent).
  /// Build 107 (F.2): a group lesson gets one summary, saved on every seat, so the tutor is asked once per group.
  Future<bool> saveLessonSummary(Lesson l, String text) async {
    final group = l.groupId;
    final ok = await _run(() => group.isEmpty ? _b.saveLessonSummary(l.id, text.trim()) : _b.saveGroupSummary(group, text.trim()),
        ok: _t('تم إرسال الملخص', 'Summary sent'));
    if (ok) {
      l.summary = text.trim();
      if (group.isNotEmpty) {
        for (final s in tutorLessons) {
          if (s.groupId == group) s.summary = text.trim();
        }
      }
      notifyListeners();
    }
    return ok;
  }

  /// Tutor-defined package discount for a number of hours (capped by the tutor's max).
  int discountFor(Tutor t, int hours) {
    if (!t.hasPackages || hours < 4) return 0;
    final tiers = {4: 0.25, 8: 0.5, 12: 0.75, 20: 1.0};
    double f = 0.25;
    tiers.forEach((h, v) {
      if (hours >= h) f = v;
    });
    return (t.maxDiscount * f).round().clamp(1, t.maxDiscount).toInt();
  }

  /// Launch fixes (test 1c): what cancelling this lesson will do (refund / no refund and why), from the server,
  /// before the student confirms. Null in demo mode, offline or on an older server.
  Future<Map<String, dynamic>?> cancelPreview(Lesson l) async {
    if (!live) return null;
    try {
      final r = await _b.rpc('cancel_preview', {'p_lesson': l.id});
      return r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (_) {
      return null;
    }
  }

  void cancelLesson(Lesson l) {
    if (live) {
      Map<String, dynamic>? got;
      _run(() async {
        final r = await _b.rpc('cancel_lesson', {'p_lesson': l.id});
        got = r is Map ? Map<String, dynamic>.from(r) : null;
      }).then((ok) {
        if (ok) say(cancelDoneText(got, ar: Money.arabic, money: money)); // Launch fixes: the real result
      });
      return;
    }
    l.status = LessonStatus.cancelled;
    walletBalance += l.price;
    transactions.insert(0, WalletTx(L('استرداد ${l.id}', 'Refund ${l.id}'), l.price, DateTime.now(), const L('مسترد', 'Refunded')));
    notifyListeners();
  }

  /// Session 1 (2): the tutor answers a booking request. Accept confirms it; decline gives the student
  /// all their money back (the server does both, and tells the student).
  Future<bool> answerBookingRequest(Lesson l, {required bool accept, String reason = ''}) async {
    if (!live) {
      l.awaitingTutor = false;
      if (!accept) l.status = LessonStatus.cancelled;
      notifyListeners();
      return true;
    }
    return _run(
      () => _b.rpc('answer_booking_request', {'p_lesson': l.id, 'p_accept': accept, 'p_reason': reason.trim()}),
      busy: 'booking:${l.id}',
      ok: accept
          ? (Money.arabic ? 'قبلت الحجز، وأُبلغ الطالب.' : 'Booking accepted. The student has been told.')
          : (Money.arabic ? 'رفضت الحجز، وأُعيد المبلغ كاملاً إلى الطالب.' : 'Booking declined. The student gets all their money back.'),
    );
  }

  /// "Complete payment" on a booking that waits for payment: opens the transfer + receipt screens.
  Future<void> payPending(Lesson l) async {
    if (!live) {
      l.status = LessonStatus.upcoming;
      notifyListeners();
      return;
    }
    try {
      final r = await _b.latestPaymentFor(l.id);
      final p = r == null ? null : Backend.paymentFromRow(r);
      if (p == null || p.status == 'paid') {
        await refresh();
        return;
      }
      if (p.status == 'under_review') {
        say(_t('وصلنا إيصالك وهو قيد المراجعة. سيصلك إشعار عند التأكيد.', 'We have your receipt and are checking it. You will be notified once it is confirmed.'));
        return;
      }
      if (p.status != 'pending') {
        say(_t('انتهت مهلة الدفع لهذا الحجز. احجز موعداً جديداً.', 'The time to pay for this booking has passed. Please book again.'), bad: true);
        await refresh();
        return;
      }
      navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => PayByTransferScreen(paymentId: p.id, amount: p.amount, lessonId: l.id)));
    } catch (e) {
      _error(e);
    }
  }

  /// "Pay from my balance" on a booking waiting for payment (Round I1b). Returns what the server
  /// did — {paid, wallet_used, amount_due} — or null when it refused (the reason is shown).
  Future<Map<String, dynamic>?> payPendingFromBalance(String paymentId, double amount) async {
    if (!live) {
      final s = splitWithBalance(walletBalance, amount);
      if (s.none) return null;
      walletBalance -= s.fromBalance;
      notifyListeners();
      return {'paid': s.full, 'wallet_used': s.fromBalance, 'amount_due': s.byTransfer};
    }
    try {
      final r = await _b.rpc('pay_pending_from_wallet', {'p_payment': paymentId});
      await refresh();
      return r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (e) {
      _error(e);
      await refresh();
      return null;
    }
  }

  /// Moves a lesson to another day and time (Round I1, 1.4). True when the server accepted it.
  Future<bool> reschedule(Lesson l, DateTime when) async {
    if (live) {
      return _run(() => _b.rpc('reschedule_lesson', {'p_lesson': l.id, 'p_starts_at': when.toUtc().toIso8601String()}), ok: _t('تم تغيير الموعد', 'Lesson rescheduled'));
    }
    l.start = when;
    notifyListeners();
    return true;
  }

  /// Round I1 (1.4): how many times a lesson may be moved (owner's setting `max_reschedules`, default 2).
  int maxReschedules = 2;
  Future<int> loadMaxReschedules() async {
    if (!live) return maxReschedules;
    try {
      final v = await _b.setting('max_reschedules');
      final n = v is num ? v.toInt() : int.tryParse('$v');
      if (n != null && n >= 0) maxReschedules = n;
    } catch (_) {}
    return maxReschedules;
  }

  void markReviewed(Lesson l, {int stars = 5, String? comment}) {
    l.reviewed = true;
    notifyListeners();
    if (live) {
      _run(() => _b.rpc('leave_review', {'p_lesson': l.id, 'p_stars': stars, 'p_comment': (comment ?? '').trim().isEmpty ? null : comment!.trim()}));
    }
  }

  /// "Not satisfied" / "Tutor didn't show" → a report the admin team handles (refund or release).
  void disputeLesson(Lesson l, String reason) {
    if (live) _run(() => _b.rpc('dispute_lesson', {'p_lesson': l.id, 'p_reason': reason}));
  }

  void usePackageHour(HoursPackage p, double hours, {DateTime? start}) {
    if (live && p.remoteId != null) {
      final when = start ?? DateTime.now().add(const Duration(days: 1));
      _run(
        () => _b.rpc('book_from_package', {
          'p_package': p.remoteId,
          'p_starts_at': when.toUtc().toIso8601String(),
          'p_duration': (hours * 60).round(),
          // Build 83: the package's own subject; an older package without one keeps the tutor's first subject.
          // A placeholder tutor's subjects are unknown: the server then keeps the lesson without one.
          if (packageSubject(p) != null) 'p_subject': packageSubject(p),
        }),
        ok: _t('تم حجز الدرس من الباقة', 'Lesson booked from your package'),
      );
      return;
    }
    p.usedHours = (p.usedHours + hours).clamp(0.0, p.totalHours.toDouble()).toDouble();
    notifyListeners();
  }

  void requestRefund() {
    if (live) {
      final amount = walletBalance;
      _run(
        () => _b.db.from('reports').insert({
          'reporter_id': _b.uid,
          'target_type': 'user',
          'target_id': _b.uid,
          'reason': 'Wallet refund request: \$${amount.toStringAsFixed(2)}',
        }),
        reload: false,
        ok: _t('تم إرسال طلب الاسترداد لفريق درس', 'Refund request sent to the Dars team'),
      );
      return;
    }
    transactions.insert(0, WalletTx(const L('طلب استرداد الرصيد', 'Balance refund request'), -walletBalance, DateTime.now(), const L('قيد المعالجة', 'In process')));
    walletBalance = 0;
    notifyListeners();
  }

  void markAllNotificationsRead() {
    for (final n in notifications) {
      n.read = true;
    }
    notifyListeners();
    if (live) _b.markNotificationsRead().catchError((_) {});
  }

  void setCallPermission(String v) {
    callPermission = v;
    notifyListeners();
  }

  /// "Help me find a tutor" → appears in the dashboard's Help requests.
  Future<void> submitLead({
    required String fullName,
    required String whatsapp,
    String city = '',
    required String who,
    required String levelId,
    required String subjectId,
    required String reason,
    required String mode,
    String notes = '',
  }) async {
    if (!live) return;
    await _b.submitLead({
      'full_name': fullName.trim(),
      'whatsapp': whatsapp.trim(),
      if (city.trim().isNotEmpty) 'city': city.trim(),
      'who': who,
      'level_id': levelId,
      'subject_id': subjectId,
      'reason': reason,
      'mode': mode,
      if (notes.trim().isNotEmpty) 'notes': notes.trim(),
    });
  }

  // ---------- live help (student) ----------
  Future<String> createLiveRequest({required String subject, String text = '', int voiceSeconds = 0}) async {
    final body = text.trim().isEmpty ? '🎤 ${voiceSeconds}s' : text.trim();
    final id = await _b.rpc('create_live_request', {
      'p_subject': subject,
      'p_level': levelId,
      'p_body': body,
      'p_voice_sec': voiceSeconds > 0 ? voiceSeconds : null,
    });
    return '$id';
  }

  Future<List<Tutor>> liveAccepted(String requestId) async {
    final ids = await _b.liveAcceptedTutors(requestId);
    await _ensureTutors(ids);
    return [for (final id in ids) tutorById(id) ?? Backend.stubTutor(id, '')];
  }

  void cancelLiveRequest(String requestId) {
    if (live) _b.rpc('cancel_live_request', {'p_request': requestId}).catchError((_) => null);
  }

  // =====================================================================
  // chat
  // =====================================================================
  final Map<Conversation, Future<String>> _creating = {};

  Conversation conversationFor(Tutor t) {
    for (final c in conversations) {
      if (c.tutor?.id == t.id || c.counterpartId == t.id) return c;
    }
    final c = Conversation(id: live ? '' : 'c${conversations.length + 1}', name: t.name, color: t.color, tutor: t, counterpartId: t.id, messages: [], online: t.available);
    conversations.insert(0, c);
    if (live) {
      _ensure(c).catchError((Object e) {
        _error(e);
        return '';
      });
    }
    return c;
  }

  Future<String> _ensure(Conversation c) {
    if (c.id.isNotEmpty) return Future.value(c.id);
    return _creating[c] ??= () async {
      final id = '${await _b.rpc('start_conversation', {'p_tutor': c.counterpartId})}';
      _adopt(c, id);
      return id;
    }();
  }

  /// Gives a locally created chat its server id (and drops any duplicate already loaded).
  void _adopt(Conversation c, String id) {
    conversations.removeWhere((x) => !identical(x, c) && x.id == id);
    c.id = id;
    _creating.remove(c);
    notifyListeners();
  }

  void openConversation(Conversation c) {
    c.unread = 0;
    activeConversation = c;
    Push.clearChat(c.id);
    notifyListeners();
    if (live && c.id.isNotEmpty) _b.markRead(c.id).catchError((_) {});
  }

  void closeConversation(Conversation c) {
    if (identical(activeConversation, c)) activeConversation = null;
  }

  /// Sends a message. (Phone numbers / contact details are not blocked here: the server flags them
  /// silently for the admin's security monitor.)
  bool sendMessage(Conversation c, Message m) {
    final local = live && m.mine ? m.copyWith(sending: true) : m;
    c.messages.add(local);
    if (conversations.remove(c)) conversations.insert(0, c);
    notifyListeners();
    if (live && m.mine) _push(c, local);
    return true;
  }

  /// Students I have taught (delivered lessons), counted like the public profile does (build 46 test: the
  /// dashboard showed 0 from the profile row while the profile said 2).
  int get taughtStudents => studentsTaught(tutorLessons);

  /// Round G1: delete my own message for both people (the admins keep a copy).
  Future<bool> deleteMessage(Conversation c, Message m) async {
    if (!m.mine || m.deleted) return false;
    if (live) {
      if (m.remoteId == 0) return false;
      final ok = await _run(() => _b.deleteMessage(m.remoteId), reload: false);
      if (!ok) return false;
    }
    final i = c.messages.indexOf(m);
    if (i >= 0) c.messages[i] = m.asDeleted();
    notifyListeners();
    return true;
  }

  /// Posts a message to the server after everything sent before it in this chat.
  /// Sends a message; true when the server saved it.
  Future<bool> _push(Conversation c, Message m) => _inOrder(c, () => _pushNow(c, m));

  Future<bool> _pushNow(Conversation c, Message m) async {
    // Batch 3-fix2: a call invite older than a minute (it waited for the internet, or behind other messages)
    // is not sent at all — it would ring the other person late.
    if (m.type == MsgType.call && !(Calls.parse(m.text)?.meet ?? false) && !callInviteSendable(m.time, DateTime.now())) {
      final i = c.messages.indexOf(m);
      if (i >= 0) c.messages[i] = m.copyWith(sending: false, failed: true);
      notifyListeners();
      return false;
    }
    // One id per message, kept on every retry, so the server never stores it twice.
    if (m.clientId == null) {
      final i = c.messages.indexOf(m);
      m = m.copyWith(clientId: Backend.newId());
      if (i >= 0) c.messages[i] = m;
    }
    try {
      final id = await _ensure(c);
      final kind = switch (m.type) {
        MsgType.voice => 'voice',
        MsgType.file || MsgType.video => 'file',
        MsgType.image => 'image',
        MsgType.call => 'call',
        _ => 'text',
      };
      final text = m.type == MsgType.voice ? '🎤' : m.text;
      final row = await _b.sendMessage(id, text, kind: kind, seconds: m.seconds > 0 ? m.seconds : null, fileUrl: m.url, clientId: m.clientId,
          replyTo: m.replyTo > 0 ? m.replyTo : null);
      // Swap in the server's copy (id for read ticks, and whether the contact filter hid it).
      final server = Backend.messageFromRow(row, _b.uid);
      final i = c.messages.indexOf(m);
      if (c.messages.any((x) => x.remoteId == server.remoteId)) {
        if (i >= 0) c.messages.removeAt(i); // realtime already delivered it
      } else if (i >= 0) {
        c.messages[i] = server.withPreviewOf(m);
      }
      notifyListeners();
      return true;
    } catch (e) {
      // Kept in the chat with a red "!" — tap to retry (also retried when the connection is back).
      final i = c.messages.indexOf(m);
      final failed = m.copyWith(sending: false, failed: true);
      if (i >= 0) c.messages[i] = failed;
      notifyListeners();
      if (_permanentSendError(e)) {
        _refused.add(failed); // retried only when the user taps it
        _error(e);
      }
      return false;
    }
  }

  /// Failed messages the server refused (not a connection problem): no automatic retry.
  final Set<Message> _refused = Set.identity();

  /// Errors that a retry cannot fix (the server refused the message itself).
  static bool _permanentSendError(Object e) => e is PostgrestException && !(e.code ?? '').startsWith('PGRST3');

  /// Tap on a failed message: send it again, in order with the rest of the chat.
  void retryMessage(Conversation c, Message m) {
    final i = c.messages.indexOf(m);
    if (i < 0 || !m.failed) return;
    if (!messageRetryable(m)) return; // Batch 3-fix2: a call that did not go out is never sent later
    _refused.remove(m);
    final again = m.copyWith(sending: true, failed: false);
    c.messages[i] = again;
    notifyListeners();
    _push(c, again);
  }

  bool _retrying = false;

  /// Re-sends every failed message (app back in front, or realtime reconnected).
  void retryFailedMessages() {
    if (!live || _retrying) return;
    _retrying = true;
    try {
      for (final c in conversations) {
        for (final m in c.messages.where((x) => x.mine && x.failed && x.remoteId == 0 && !_refused.contains(x) && messageRetryable(x)).toList()) {
          retryMessage(c, m);
        }
      }
    } finally {
      _retrying = false;
    }
  }

  // =====================================================================
  // calls (voice & video)
  // =====================================================================
  String _nameOf(L n) => locale.languageCode == 'ar' ? n.ar : n.en;

  bool _inCall = false;
  Route<Object?>? _callRoute; // 1.3: the open call screen, to tell a real call from a stale flag

  /// Build 83: the room of the call / lesson open now ('' when none).
  String _callRoomNow = '';

  /// Build 83: a call or lesson room is open on this device right now (no "How was the lesson?" over it).
  bool get inCallNow => _inCall && (_callRoute?.isActive ?? false);

  /// Build 83: the room of the open call or lesson ('lesson-<id>' for a lesson), '' when none.
  String get callRoomNow => inCallNow ? _callRoomNow : '';

  /// Launch fixes (test 1c): the Windows window's X during a call or lesson — "Leave the lesson?".
  Future<CallCloseChoice> _askLeaveCall() async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return CallCloseChoice.keepInBackground;
    final r = await showDialog<CallCloseChoice>(context: ctx, builder: (_) => const LeaveCallDialog());
    return r ?? CallCloseChoice.cancel;
  }

  /// Launch fixes: ends the running call as the red button does (the other side is told).
  void _leaveCallNow() {
    final r = _callRoute;
    final nav = navigatorKey.currentState;
    if (r == null || !r.isActive || nav == null) return;
    nav.popUntil((x) => x == r);
    nav.maybePop();
  }

  /// Round I1b (1.2): when this chat's call buttons work — only during a booked lesson between the two
  /// people, unless the admin chose "Any time". Old servers without the rule → [CallWindow.unknown].
  Future<CallWindow> chatCallWindow(String conversationId) async {
    if (!live || conversationId.isEmpty) return CallWindow.unknown;
    try {
      final r = await _b.rpc('chat_call_allowed', {'p_conversation': conversationId});
      return r is Map ? CallWindow.fromJson(Map<String, dynamic>.from(r)) : CallWindow.unknown;
    } catch (_) {
      return CallWindow.unknown;
    }
  }

  /// Checked again just before a call starts (the screen may have been open for a while).
  Future<bool> _callsOpen(Conversation c) async {
    if (!live) return true;
    final w = await chatCallWindow(c.id);
    if (!w.allowed) {
      final ctx = navigatorKey.currentContext;
      final text = callsClosedText(w, ar: locale.languageCode == 'ar');
      if (ctx != null && ctx.mounted) {
        await showNotice(ctx, title: _t('المكالمات مغلقة الآن', 'Calls are closed now'), text: text, icon: Icons.phone_disabled_rounded);
      } else {
        say(text, bad: true);
      }
    }
    return w.allowed;
  }

  /// The lesson window of a chat call room (null for lessons, meetings with no chat, or demo mode).
  Future<CallWindow?> _roomWindow(String room) async {
    if (!live || room.startsWith('lesson-')) return null;
    final c = await conversationForRoom(room);
    if (c == null) return null;
    final w = await chatCallWindow(c.id);
    return w.anytime ? null : w;
  }

  /// Opens the call screen inside the app. Both people open the same room to talk.
  Future<void> joinCall({required String room, required bool video, String peer = '', bool outgoing = false, bool direct = false}) async {
    final nav = navigatorKey.currentState;
    // 1.3: "Join lesson" must never do nothing. A call flag left on by a call screen that is no longer open
    // is cleared; a real call in progress says so.
    if (_inCall && !(_callRoute?.isActive ?? false)) {
      debugPrint('[dars-call] cleared a stale in-call flag');
      _inCall = false;
    }
    if (nav == null || _inCall) {
      say(_inCall ? _t('أنت في مكالمة الآن. أنهِها أولاً.', 'You are already in a call. End it first.') : _t('تعذّر فتح شاشة المكالمة. أعد فتح التطبيق.', 'Could not open the call screen. Reopen the app.'), bad: true);
      return;
    }
    _inCall = true;
    _callRoomNow = room;
    // Tester 18 Dec: inside a lesson the phone no longer rings that lesson's alarms (Android rang them anyway).
    final joinedLesson = lessonIdOfRoom(room);
    if (joinedLesson.isNotEmpty) {
      Lesson? l;
      for (final x in [...lessons, ...tutorLessons]) {
        if (x.id == joinedLesson) {
          l = x;
          break;
        }
      }
      unawaited(LocalAlarms.enteredLesson(joinedLesson, inLessonUntil(l, DateTime.now())));
    }
    try {
      // fetched while the call opens (no wait): the call is told when the lesson time is over
      final window = _roomWindow(room).catchError((_) => null);
      // Batch 7 (file 13): a booked lesson opens the lesson room (today's call inside it, with the board,
      // files, video and timer around it). The Dars team can switch it off with the 'lesson_room' setting;
      // «فتح المكالمة العادية» in the room comes back here and opens the normal call of the same lesson.
      if (await _lessonRoomOn(room)) {
        final roomRoute = MaterialPageRoute<Object?>(
          fullscreenDialog: true,
          builder: (_) => LessonRoomScreen(
            room: room,
            video: video,
            iAmTutor: role == UserRole.tutor,
            peerName: peer,
            myName: name,
            callWindow: window,
          ),
        );
        _callRoute = roomRoute;
        if (await nav.push(roomRoute) != RoomExit.normalCall) return;
        await LiveCallScreen.waitMediaFree(); // Session 1 (1): the room's call has let go of the camera
      }
      final route = MaterialPageRoute<Object?>(
        fullscreenDialog: true,
        builder: (_) => LiveCallScreen(room: room, video: video, peerName: peer, myName: name, outgoing: outgoing, direct: direct, callWindow: window),
      );
      _callRoute = route;
      await nav.push(route);
    } catch (e) {
      debugPrint('[dars-call] could not open the call: $e');
      _error(e);
    } finally {
      _callRoute = null;
      _inCall = false;
      _callRoomNow = '';
      if (joinedLesson.isNotEmpty) unawaited(LocalAlarms.leftLesson()); // Tester 18 Dec
      if (Caps.desktop) unawaited(DesktopShell.I.setCallInTray(false)); // Launch fixes: the green tray dot goes
      // Batch 3-fix2: this call is over here — its chat message stops offering "Join call" (meeting rooms and
      // lessons are not chat calls and are not marked).
      if (!room.startsWith('lesson-')) {
        _endedRooms.add(room);
        notifyListeners();
      }
      Ringer.callEnded(); // the app stops showing over the lock screen
    }
  }

  /// Batch 7: lesson rooms open the new room unless the Dars team switched it off (asked each time; a slow or
  /// failed answer keeps the room on, and the room itself has «فتح المكالمة العادية»).
  Future<bool> _lessonRoomOn(String room) async {
    if (!live || !room.startsWith('lesson-')) return false;
    Object? setting;
    try {
      setting = await _b.setting('lesson_room').timeout(const Duration(seconds: 3));
    } catch (_) {}
    return useLessonRoom(room, setting: setting);
  }

  /// Calls the other person in a chat: sends them a "join call" message (and a pop-up if their app is open),
  /// then opens the call for me.
  Future<void> startCall(Conversation c, {required bool video}) async {
    if (!await _callsOpen(c)) return;
    final room = Calls.newRoom();
    final m = Message(mine: true, text: Calls.invite(room, video: video), time: DateTime.now(), type: MsgType.call);
    c.messages.add(m);
    if (conversations.remove(c)) conversations.insert(0, c);
    notifyListeners();
    // Batch 2-fix: the call screen opens only once the call message is saved; otherwise the other person was
    // never called and the screen waited for nobody ("preparing" for an hour on 6 Dec).
    if (live && !await _push(c, m)) {
      final ctx = navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        await showNotice(ctx,
            title: _t('لم يتم الاتصال', 'The call was not made'),
            text: _t('لم تصل دعوة المكالمة إلى الطرف الآخر. تأكد من الإنترنت ثم حاول مرة أخرى.',
                'The call did not reach the other person. Check the internet and try again.'),
            icon: Icons.phone_disabled_rounded);
      }
      return;
    }
    _roomConv[room] = c;
    await joinCall(room: room, video: video, peer: _nameOf(c.name), outgoing: true, direct: true);
  }

  // ---- Round G2: the call board saved into the chat as a picture ----
  final Map<String, Conversation> _roomConv = {}; // calls I started from a chat
  final Map<String, String> _roomConvId = {}; // calls that rang me (the chat id came with the ring)

  /// The chat with the person in a call room (null when it cannot be found).
  Future<Conversation?> conversationForRoom(String room) async {
    if (room.startsWith('lesson-')) {
      final id = room.substring(7);
      Lesson? l;
      for (final x in [...lessons, ...tutorLessons]) {
        if (x.id == id) l = x;
      }
      if (l == null) return null;
      return role == UserRole.tutor ? await chatWithStudent(l.studentId, l.studentName) : conversationFor(l.tutor);
    }
    final known = _roomConv[room];
    if (known != null) return known;
    final id = _roomConvId[room] ?? '';
    for (final c in conversations) {
      if (id.isNotEmpty && c.id == id) return c;
      for (final m in c.messages.reversed) {
        if (m.type == MsgType.call && Calls.parse(m.text)?.room == room) return c;
      }
    }
    return null;
  }

  /// Sends a picture of the call board to the chat with the other person.
  Future<bool> sendBoardImage(String room, Uint8List png) async {
    final c = await conversationForRoom(room);
    if (c == null) return false;
    return sendMedia(c, type: MsgType.image, bytes: png, name: 'board.png', mime: 'image/png');
  }

  /// Video room for a booked lesson — the student and the tutor both join from "Join lesson".
  /// Batch 2 (11.0): the device this app runs on, for the teaching rule and the attendance log.
  TeachDevice get teachDevice => teachDeviceOf(Caps.kind, Caps.kind == AppKind.web ? browserSignals() : const {});

  /// Batch 2 (11.0): may this tutor join a lesson here? Asked from the server each time (the admin can
  /// change the rule or add an exception at any moment).
  Future<bool> mayTeachHere() async {
    if (!live || role != UserRole.tutor) return true;
    return mayTeachFrom(teachDevice, computerOnly: await _b.tutorComputerOnly());
  }

  Future<void> joinLesson(Lesson l) async {
    // Feature 6 (21 Dec): a seat in a group lesson opens the group room (attendance is kept there, per seat).
    if (l.groupId.isNotEmpty) return openGroupRoom(l.groupId);
    if (role == UserRole.tutor && !await mayTeachHere()) {
      _teachFromComputerNotice();
      return;
    }
    final other = role == UserRole.tutor ? _nameOf(l.studentName) : _nameOf(l.tutor.name);
    final device = teachDeviceName(teachDevice);
    // Round E3: join / leave times of both sides are kept for the Dars team (no-show disputes); Batch 2: + device.
    if (live) unawaited(_b.logAttendance(l.id, 'join', device: device).catchError((_) {}));
    // 18 Dec (review 2): while in the room the app says "still here" every minute, so the server can tell a real
    // stay from a join that was closed at once (only a real stay blocks a "no-show" report).
    final beat = live
        ? Timer.periodic(attendanceBeat, (_) => unawaited(_b.logAttendance(l.id, 'here', device: device).catchError((_) {})))
        : null;
    try {
      await joinCall(room: 'lesson-${l.id}', video: true, peer: other);
    } finally {
      beat?.cancel();
    }
    if (live) unawaited(_b.logAttendance(l.id, 'leave', device: device).catchError((_) {}));
    // Session 2 (K.1): the student left the lesson room, so the rating can be asked now (not at the next start).
    leftLessons.add(l.id);
    notifyListeners();
  }

  /// 18 Dec (review 2): how often the lesson room says "still here" to the server.
  static const attendanceBeat = Duration(minutes: 1);

  /// Session 2 (K.1): lessons the user left the room of since the app started.
  final Set<String> leftLessons = {};

  void _teachFromComputerNotice() {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) {
      say(_t('تُقدَّم الدروس من تطبيق درس على الكمبيوتر.', 'Lessons are taught from the Dars app on your computer.'), bad: true);
      return;
    }
    showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        key: const Key('teachFromComputer'),
        title: Text(_t('الدرس من الكمبيوتر', 'Teach from your computer')),
        content: Text(_t(
            'لتكون جودة الدرس الأفضل للطالب، تُقدَّم الدروس من تطبيق درس لويندوز على الكمبيوتر (أو من موقع درس على متصفح الكمبيوتر). باقي الأمور — الرسائل والحجوزات والمحفظة — تعمل من الهاتف كالمعتاد.',
            'So the lesson is the best it can be for the student, lessons are taught from the Dars app for Windows on your computer (or the Dars web app in a computer browser). Everything else — messages, bookings, wallet — works from your phone as usual.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(_t('حسناً', 'OK'))),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(c);
              unawaited(launchUrl(Uri.parse(DarsConfig.windowsSetupUrl), mode: LaunchMode.externalApplication));
            },
            child: Text(_t('تحميل تطبيق ويندوز', 'Download the Windows app')),
          ),
        ],
      ),
    );
  }

  // ---- ringing & notifications ----
  bool _seenReady = false;
  final Set<int> _announced = {};
  Route<void>? _ringRoute;
  ({String room, bool video, String who})? _ringing;

  /// Something new arrived from the other person: ring for calls, notify for messages.
  /// [live]: it came through live updates just now (the phone's clock is not consulted, D4).
  void _announce(Conversation c, Message m, {bool live = false}) {
    if (m.mine) return;
    if (m.remoteId != 0 && !_announced.add(m.remoteId)) return;
    final who = _nameOf(c.name);
    if (m.type == MsgType.call) {
      final inv = Calls.parse(m.text);
      if (inv == null) return;
      if (inv.meet) {
        if ((!_pushReady || kIsWeb) && _deskAllows(DeskEvent.message, chat: c)) {
          Ringer.notify(title: who, body: _t('أرسل رابط اجتماع', 'sent a meeting link'), data: {'conversation_id': c.id});
        }
        return;
      }
      if (live) {
        _incomingCall(who, inv.room, inv.video, conversationId: c.id);
        return;
      }
      // Found by a reload: ring only if the call is still fresh by the SERVER's clock.
      _b.serverNow().then((now) {
        if (callStillRinging(arrivedLive: false, sentAt: m.time.toUtc(), serverNow: now)) {
          _incomingCall(who, inv.room, inv.video, conversationId: c.id);
        }
      });
      return;
    }
    if (isMuted(c)) return; // Round G3: a muted chat makes no notification (calls above still ring)
    if ((!_onScreen || kIsWeb) && !_pushReady && _deskAllows(DeskEvent.message, chat: c)) {
      final body = switch (m.type) {
        MsgType.voice => _t('🎤 رسالة صوتية', '🎤 Voice message'),
        MsgType.file => _t('📎 ملف', '📎 File'),
        MsgType.image => _t('📷 صورة', '📷 Photo'),
        MsgType.video => _t('🎬 فيديو', '🎬 Video'),
        _ => m.text,
      };
      Ringer.notify(title: who, body: body, data: {'conversation_id': c.id});
    }
  }

  /// Batch 2 (11.2): the Windows app follows the same switches as the phone (messages / calls / reminders,
  /// muted chats) and the tray's "Do not disturb". Always true in the phone and web apps.
  bool _deskAllows(DeskEvent e, {Conversation? chat}) =>
      !Caps.desktop ||
      deskToastAllowed(e,
          focused: false, // the callers already checked that Dars is not on screen
          dnd: DesktopShell.I.dnd,
          messagesOn: notifyMessages,
          callsOn: notifyCalls,
          remindersOn: notifyReminders,
          chatMuted: chat != null && isMuted(chat));

  // ---- Windows app (Batch 2, 11.1–11.2) ----
  void _deskBadge() => DesktopShell.I.setUnread(loggedIn ? unreadMessages + unreadNotifications : 0, ar: locale.languageCode == 'ar');

  /// A Windows notification was clicked: open the chat / lesson it is about.
  void _openFromDesktop(Map<String, dynamic> data) {
    if (!loggedIn || data.isEmpty) return;
    unawaited(openNotification(
        AppNotification(const L('', ''), const L('', ''), DateTime.now(), Icons.notifications_rounded, const Color(0xFF0E8F7E), read: true, data: data)));
  }

  /// "Start Dars when the computer starts" (Account → Notification settings in the Windows app).
  bool get startWithWindows => DesktopShell.I.startWithWindowsOn;
  Future<void> setStartWithWindows(bool on) => DesktopShell.I.setStartWithWindowsPref(on);

  /// "Do not disturb" on this computer (also in the tray menu).
  bool get deskDnd => DesktopShell.I.dnd;
  Future<void> setDeskDnd(bool on) => DesktopShell.I.setDnd(on);

  static const _deskRemindedKey = 'dars_desk_reminded';

  Future<void> _deskSetup() async {
    if (!live || !loggedIn) return;
    await DesktopShell.I.applyAutostartDefault(tutor: role == UserRole.tutor);
    _deskBadge();
    await _deskMissedReminders();
  }

  /// Reminders that fell while the computer was off or Dars was closed: shown once when Dars starts
  /// ("Your lesson started at 18:00"). While Dars runs, the server's reminders arrive as notifications.
  Future<void> _deskMissedReminders() async {
    if (!notifyReminders) return;
    final mine = role == UserRole.tutor ? tutorLessons : lessons;
    final list = <DeskLesson>[
      for (final l in mine)
        if (l.status == LessonStatus.upcoming) (id: l.id, start: l.start, minutes: l.minutes),
    ];
    if (list.isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      final shown = (p.getStringList(_deskRemindedKey) ?? const <String>[]).toSet();
      final now = DateTime.now();
      final due = lessonsToRemind(list, now, shown, lead: const Duration(minutes: 10));
      if (due.isEmpty) return;
      final ar = locale.languageCode == 'ar';
      for (final d in due) {
        shown.add(d.id);
        final l = mine.firstWhere((x) => x.id == d.id);
        final t = reminderText(d, now, ar: ar, subject: _t(l.subject.ar, l.subject.en));
        if (DesktopShell.I.focused) {
          say('${t.title}: ${t.body}');
        } else {
          unawaited(DesktopShell.I.toast(t.title, t.body, data: {'lesson_id': d.id}));
        }
      }
      final keep = shown.toList();
      if (keep.length > 200) keep.removeRange(0, keep.length - 200);
      await p.setStringList(_deskRemindedKey, keep);
    } catch (_) {}
  }

  String _ringingConv = '';

  void _incomingCall(String who, String room, bool video, {String conversationId = ''}) {
    // Round I1c: one line per ring (web console / adb logcat), so an unexpected ring shows where it came from.
    debugPrint('[dars-ring] ring: room=$room chat=$conversationId caller="$who" me=${_b.uid}');
    if (_ringing != null || _inCall) return; // already ringing / already in a call
    if (_endedRooms.contains(room)) return; // declined / cancelled / missed already
    if (!mayRingCall(callsOn: notifyCalls, foreground: _onScreen)) return; // "Calls" off, Dars not on screen
    if (dndSilencesCalls(dndUntil: dndUntil, now: DateTime.now())) {
      // Build 83 (owner's decision): "Do not disturb" also stops calls — no ringing, no ringing window
      // (Windows corner window included), only a silent missed-call entry.
      _endedRooms.add(room);
      final t = dndMissedCallText(who, ar: false);
      final a = dndMissedCallText(who, ar: true);
      _addLocalNotification(L(a.title, t.title), L(a.body, t.body), Icons.phone_missed_rounded, const Color(0xFFE5484D),
          {if (conversationId.isNotEmpty) 'conversation_id': conversationId, 'call': true});
      return;
    }
    if (Caps.desktop && !deskRingAllowed(dnd: DesktopShell.I.dnd, callsOn: notifyCalls, focused: _onScreen)) {
      // Batch 2: "Do not disturb" on this computer — no ringing, only a missed-call entry.
      _endedRooms.add(room);
      _addLocalNotification(L('مكالمة فائتة', 'Missed call'), L('من $who', 'From $who'), Icons.phone_missed_rounded, const Color(0xFFE5484D),
          {if (conversationId.isNotEmpty) 'conversation_id': conversationId, 'call': true});
      return;
    }
    _ringing = (room: room, video: video, who: who);
    _ringingConv = conversationId;
    if (conversationId.isNotEmpty) _roomConvId[room] = conversationId;
    Ringer.ring(
      title: who,
      body: video ? _t('مكالمة فيديو واردة', 'Incoming video call') : _t('مكالمة صوتية واردة', 'Incoming voice call'),
      joinLabel: _t('انضم', 'Join'),
      declineLabel: _t('رفض', 'Decline'),
      room: room,
      video: video,
      conversationId: conversationId,
    );
    _watchRinging(room);
    // Batch 2 (11.3): Windows — a small always-on-top window in the corner (also when Dars waits in the tray),
    // plus a Windows notification with "Answer" / "Decline".
    if (Caps.desktop) {
      unawaited(DesktopShell.I.callCorner(
        who: who,
        video: video,
        ar: locale.languageCode == 'ar',
        onAnswer: () {
          if (_ringing?.room == room) _answer(true);
        },
        onDecline: () {
          if (_ringing?.room == room) _answer(false);
        },
      ));
    }
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    _ringRoute = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => IncomingCallScreen(
        name: who,
        video: video,
        onAccept: () => _answerScreen(room, video, who, true),
        onDecline: () => _answerScreen(room, video, who, false),
        onTimeout: () {
          _answer(false, tellCaller: false);
          _missedCallNotice(who);
          say(_t('مكالمة فائتة من $who', 'Missed call from $who'));
          _addLocalNotification(L('مكالمة فائتة', 'Missed call'), L('من $who', 'From $who'), Icons.phone_missed_rounded, const Color(0xFFE5484D),
              {if (_ringingConv.isNotEmpty) 'conversation_id': _ringingConv, 'call': true});
        },
      ),
    );
    nav.push(_ringRoute!);
  }

  /// Batch 3-fix2 (test 1b: the green «رد» did nothing, the «انضم» banner worked): the ringing screen's
  /// buttons act on THEIR call. If the app no longer counts it as ringing (another path ended or replaced it),
  /// "Answer" still opens that call unless it really ended; "Decline" just closes the screen.
  void _answerScreen(String room, bool video, String who, bool accept) {
    debugPrint('[dars-ring] screen ${accept ? 'answer' : 'decline'}: room=$room ringing=${_ringing?.room} inCall=$_inCall');
    if (_ringing?.room == room) {
      _answer(accept);
      return;
    }
    if (accept && answerOrphanedRing(inCall: _inCall, ended: _endedRooms.contains(room))) {
      Ringer.stop();
      joinCall(room: room, video: video, peer: who, direct: true);
    }
  }

  /// Accept or decline the call that is ringing now.
  void _answer(bool accept, {bool tellCaller = true}) {
    final call = _ringing;
    _ringing = null;
    Ringer.stop();
    final r = _ringRoute;
    _ringRoute = null;
    if (r != null && r.isActive) navigatorKey.currentState?.removeRoute(r);
    final ch = _ringWatch;
    _ringWatch = null;
    if (Caps.desktop) unawaited(DesktopShell.I.callCornerEnd(answered: accept && call != null));
    if (accept && call != null) {
      if (ch == null) {
        joinCall(room: call.room, video: call.video, peer: call.who, direct: true);
      } else {
        // Batch 2 (11.3): tell this account's other phone / computer that the call was answered here, so it
        // stops ringing; then leave the ringing channel before the call opens the same room.
        unawaited(() async {
          await _sendPickedUp(ch);
          await _b.closeChannel(ch);
          joinCall(room: call.room, video: call.video, peer: call.who, direct: true);
        }());
      }
    } else {
      if (call != null) _endedRooms.add(call.room);
      if (ch != null) {
        // D4: the caller sees "declined" at once instead of waiting a minute.
        if (tellCaller) _sendDecline(ch);
        Future<void>.delayed(const Duration(seconds: 2), () => _b.closeChannel(ch));
      }
      Ringer.callEnded(); // declined / missed: lock-screen access ends here
    }
  }

  /// This app, for "answered on another device" (a new id each start is enough).
  static final String _deviceId = '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(Object())}';

  Future<void> _sendPickedUp(LiveChannel ch) async {
    try {
      await ch.sendBroadcastMessage(event: 'picked-up', payload: {
        'payload': {'by': _b.uid ?? '', 'device': _deviceId},
      }).timeout(const Duration(milliseconds: 1500));
    } catch (_) {}
  }

  /// The same account answered this call on its other phone / computer: stop ringing here (not a missed call).
  void _pickedUpElsewhere(String room, Map<String, dynamic> payload) {
    if (!pickedUpElsewhere(payload, me: _b.uid, myDevice: _deviceId)) return;
    _endedRooms.add(room);
    if (_ringing?.room != room) return;
    _answer(false, tellCaller: false);
    say(_t('تم الرد على المكالمة من جهاز آخر', 'The call was answered on another device'));
  }

  Future<void> _sendDecline(LiveChannel ch) async {
    try {
      await ch.sendBroadcastMessage(event: 'decline', payload: {
        'payload': {'from': 'decline-${DateTime.now().millisecondsSinceEpoch}'},
      });
    } catch (_) {}
  }

  // D4: while ringing, listen in the call room so the ringing stops the moment the caller hangs up.
  LiveChannel? _ringWatch;
  final Set<String> _endedRooms = {};

  /// Batch 3-fix2: this call ended on this device (declined, missed, cancelled, hung up) — no "Join call".
  bool callEnded(String room) => _endedRooms.contains(room);

  void _watchRinging(String room) {
    if (!live || _b.uid == null) return;
    // Not inside the realtime callback that announced the call: adding a channel while the realtime client
    // walks its channel list threw "Concurrent modification during iteration" (phone tests 25–26 Nov 2026).
    Future<void>(() => _openRingWatch(room));
  }

  void _openRingWatch(String room) {
    final old = _ringWatch;
    if (old != null) _b.closeChannel(old);
    try {
      final ch = _b.callChannel(room);
      _ringWatch = ch;
      ch
          .onBroadcast(event: 'cancel', callback: (_) => _ringCancelled(room))
          .onBroadcast(event: 'bye', callback: (_) => _ringCancelled(room))
          .onBroadcast(event: 'picked-up', callback: (p) => _pickedUpElsewhere(room, p))
          .subscribe();
    } catch (_) {}
  }

  /// Also put "Missed call" in the phone's notification bar, always (the in-app notice can be hidden behind the
  /// lock screen). It is the same notification as the missed-call push, so it never shows twice.
  void _missedCallNotice(String who) {
    Ringer.missedCall(title: _t('مكالمة فائتة', 'Missed call'), body: _t('من $who', 'From $who'), conversationId: _ringingConv);
  }

  /// The caller hung up (or the server said "missed call") while this phone was ringing.
  void _ringCancelled(String room) {
    final call = _ringing;
    if (room.isNotEmpty) _endedRooms.add(room);
    if (call == null || (room.isNotEmpty && call.room != room)) {
      Ringer.stop();
      return;
    }
    _answer(false, tellCaller: false);
    final who = call.who;
    _missedCallNotice(who);
    say(_t('مكالمة فائتة من $who', 'Missed call from $who'));
    _addLocalNotification(L('مكالمة فائتة', 'Missed call'), L('من $who', 'From $who'), Icons.phone_missed_rounded, const Color(0xFFE5484D),
        {if (_ringingConv.isNotEmpty) 'conversation_id': _ringingConv, 'call': true});
  }

  /// Opened from the ringing notification ("Join" button / tap), or a push rang while the app was closed.
  Future<void> _handleLaunchAction() async {
    final call = await Ringer.takeLaunchCall();
    if (call != null) {
      await _openPushedCall(call);
      return;
    }
    final a = await Ringer.takeLaunchAction();
    if (a == 'join' && _ringing != null) _answer(true);
  }

  /// A call that arrived by push: "join" goes straight in; "open" rings in the app if it is still fresh.
  Future<void> _openPushedCall(Map<String, dynamic> call) async {
    final room = '${call['room'] ?? ''}';
    if (!RegExp(r'^[a-zA-Z0-9-]{8,64}$').hasMatch(room) || _inCall) return;
    final video = '${call['video']}' != 'false';
    final who = '${call['name'] ?? ''}';
    final conv = '${call['conversation_id'] ?? ''}';
    // Round I1c: never ring for our own call, or for a call meant for another account on this phone.
    if (!pushedCallIsForMe(call, _b.uid)) {
      debugPrint('[dars-ring] dropped pushed call: sender=${call['sender_id']} for=${call['for_user']} me=${_b.uid}');
      return;
    }
    if (conv.isNotEmpty) _roomConvId[room] = conv;
    if (call['action'] == 'join') {
      if (_ringing?.room == room) {
        _answer(true);
      } else {
        joinCall(room: room, video: video, peer: who, direct: true);
      }
      return;
    }
    if (_ringing != null || _endedRooms.contains(room)) return;
    final sent = DateTime.tryParse('${call['sent_at'] ?? ''}');
    if (sent != null && !callStillRinging(arrivedLive: false, sentAt: sent.toUtc(), serverNow: await _b.serverNow())) return;
    _incomingCall(who, room, video, conversationId: conv);
  }

  // ---- push notifications (Round D, D1) ----
  String? _pushToken;
  bool _pushReady = false; // this phone gets push notifications for this account

  /// Saves this phone's push token for the signed-in account (Android with Firebase set up in the build).
  Future<void> _setupPush() async {
    if (Caps.desktop) unawaited(_deskSetup());
    CallNative.onIncomingCall = (call) => _openPushedCall({...call, 'action': 'open'});
    CallNative.onDeclined = (room) {
      _endedRooms.add(room);
      if (_ringing?.room == room) _answer(false, tellCaller: false);
    };
    CallNative.listen();
    if (live && _b.uid != null) unawaited(_noteDevice()); // Feature 4 (20 Dec): every sign-in, web too
    if (!live || kIsWeb || _b.uid == null) return;
    _syncPushAccount();
    loadNotificationPrefs(); // the "Calls" switch also applies to calls the app hears itself
    await Push.setBackend(url: DarsConfig.supabaseUrl, key: DarsConfig.supabaseAnonKey, lang: locale.languageCode);
    final token = await Push.token();
    if (token == null) return;
    try {
      await _b.saveDeviceToken(token, lang: locale.languageCode);
      _pushToken = token;
      _pushReady = true;
    } catch (_) {/* offline: tried again on the next start / resume */}
  }

  /// Tells the phone's push code which account it is for ('' when signed out: pushes are dropped).
  void _syncPushAccount() {
    if (!live || kIsWeb) return;
    final a = pushAccount(loggedIn: loggedIn, hasSavedSession: _b.hasSavedSession, uid: _b.uid);
    if (a != null) Push.setAccount(a);
  }

  /// Opened by tapping a notification: show that chat (or the notifications list).
  Future<void> _handlePushOpen() async {
    final o = await Push.takeOpen();
    if (o == null || !loggedIn) return;
    final id = o['conversation_id'] ?? '';
    final nid = o['notification_id'] ?? '';
    if (nid.isNotEmpty && _notificationType(nid) == null) {
      try {
        await _loadNotifications(); // opened cold: the list may not be here yet
      } catch (_) {}
    }
    switch (pushOpenTarget(o, _notificationType)) {
      case PushOpenTarget.chat:
        for (final c in conversations) {
          if (c.id == id) {
            openChatRoute?.call(c);
            return;
          }
        }
      case PushOpenTarget.ageApprovals:
        navigatorKey.currentState?.popUntil((r) => r.isFirst);
        if (role == UserRole.parent) {
          await openAgeApprovals();
          return;
        }
      case PushOpenTarget.joinLesson:
        // Session 2 (I.6): the Join button on "your lesson starts now" (Dars was closed): straight into the lesson.
        final lid = o['lesson_id'] ?? '';
        Lesson? find() => [...lessons, ...tutorLessons].where((l) => l.id == lid).firstOrNull;
        var l = find();
        if (l == null) {
          try {
            await refresh(); // opened cold: the lessons may not be here yet
          } catch (_) {}
          l = find();
        }
        if (l != null && loggedIn) {
          navigatorKey.currentState?.popUntil((r) => r.isFirst);
          await joinLesson(l);
          return;
        }
      case PushOpenTarget.notifications:
        // Session 2 leftovers (13): a phone notice about one homework or one lesson opens it, like in the bell.
        for (final n in notifications) {
          if (nid.isNotEmpty && '${n.remoteId}' == nid) {
            final opens = noticeOpens(n.data, tutor: role == UserRole.tutor);
            if (opens == NoticeOpen.homework || opens == NoticeOpen.lesson || opens == NoticeOpen.weeklyReport) {
              await openNotification(n);
              return;
            }
          }
        }
    }
    navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));
  }

  // Android 14+: full-screen call alerts switched off on this phone (then calls only show a small banner and
  // may not show on the lock screen). Shown in Account → Notification settings, and asked about once a week.
  bool fullScreenBlocked = false;
  LockScreenFix lockScreenHow = LockScreenFix.androidSetting;
  static const _fullScreenAskedKey = 'dars.full_screen_asked';

  /// What to switch on, in the person's language (Xiaomi has its own permission, phone test 19 Nov 2026).
  String get lockScreenSteps => lockScreenHow == LockScreenFix.xiaomiPermissions
      ? _t('في "أذونات أخرى" لدرس اسمح بـ "العرض على شاشة القفل" و"عرض النوافذ المنبثقة أثناء التشغيل في الخلفية".',
          'In Dars "Other permissions", allow "Show on lock screen" and "Display pop-up windows while running in the background".')
      : _t('فعّل "الإشعارات بملء الشاشة" لدرس.', 'Turn on "full-screen notifications" for Dars.');

  Future<void> checkFullScreen({bool prompt = false}) async {
    lockScreenHow = lockScreenFix(xiaomi: await Ringer.isXiaomi());
    final ok = await Ringer.fullScreenOk();
    if (fullScreenBlocked == ok) {
      fullScreenBlocked = !ok;
      notifyListeners();
    }
    await checkCallSetup();
    if (callSetup.done || !prompt || !loggedIn) return;
    try {
      final p = await SharedPreferences.getInstance();
      final last = p.getInt(_fullScreenAskedKey) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      // Tutors at every start until it is done (they must not miss calls); students at most once a week.
      if (role != UserRole.tutor && !askFullScreenAgain(lastAskedMs: last, nowMs: now)) return;
      final nav = navigatorKey.currentState;
      if (nav == null) return;
      await p.setInt(_fullScreenAskedKey, now);
      nav.push(MaterialPageRoute(builder: (_) => const CallSetupScreen()));
    } catch (_) {}
  }

  // "Receive calls" setup (26 Nov 2026): what this phone still needs so calls ring while it sleeps.
  CallSetup callSetup = const CallSetup();
  static const _autostartKey = 'dars.autostart_confirmed';

  Future<CallSetup> checkCallSetup() async {
    var next = await Ringer.callSetup() ?? const CallSetup();
    try {
      final p = await SharedPreferences.getInstance();
      next = next.withConfirmed(p.getBool(_autostartKey) ?? false);
    } catch (_) {}
    callSetup = next;
    notifyListeners();
    return next;
  }

  /// "I turned it on" — for phones that can't tell whether Autostart is on.
  Future<void> confirmAutostart() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_autostartKey, true);
    } catch (_) {}
    await checkCallSetup();
  }

  // Notification switches (messages / calls / reminders), shown in Account → Notification settings.
  bool notifyMessages = true;
  bool notifyCalls = true;
  bool notifyReminders = true;

  Future<void> loadNotificationPrefs() async {
    if (!live || _b.uid == null) return;
    try {
      final p = await _b.notificationPrefs();
      notifyMessages = p.messages;
      notifyCalls = p.calls;
      notifyReminders = p.reminders;
      notifyListeners();
    } catch (_) {}
  }

  // ---- Feature 6 (21 Dec 2026): group lessons ----
  /// Admin → Settings → Group lessons (off until the minimum app build has them).
  bool groupLessonsOn = false;

  // ---- Feature 7 (21 Dec 2026): lesson recording (board and voice) ----
  /// Admin's switch; the "Lesson recordings" row shows only while it is on.
  bool recordingOn = false;

  Future<void> loadRecordingOn() async {
    if (!live || _b.uid == null) return;
    // pieces of a recording left from before (the app closed before they went up)
    unawaited(RecordingUploads.I.resume());
    try {
      final on = await _b.recordingEnabled();
      if (on != recordingOn) {
        recordingOn = on;
        notifyListeners();
      }
    } catch (_) {/* offline: keep what we had */}
  }

  // ---- Feature 9 (22 Dec 2026): the premium tutor plan ----
  /// Admin's whole-plan switch; the tutor's "Premium plan" row shows only while it is on.
  bool premiumOn = false;

  /// The switch, and who has the «مميز» badge (PremiumBadges, read by the tutor card and profile).
  Future<void> loadPremium() async {
    if (!live || _b.uid == null) return;
    try {
      final on = await _b.premiumEnabled();
      final ids = on ? await _b.premiumTutorIds() : const <String>[];
      final changed = PremiumBadges.set(ids);
      if (on != premiumOn || changed) {
        premiumOn = on;
        notifyListeners();
      }
    } catch (_) {/* offline: keep what we had */}
  }

  Future<void> loadGroupLessonsOn() async {
    if (!live || _b.uid == null) return;
    try {
      final on = await _b.groupLessonsEnabled();
      if (on != groupLessonsOn) {
        groupLessonsOn = on;
        notifyListeners();
      }
    } catch (_) {/* offline: keep what we had */}
  }

  /// Opens the group room (the tutor's "teach from the computer" rule applies here too).
  Future<void> openGroupRoom(String groupId) async {
    if (role == UserRole.tutor && !await mayTeachHere()) {
      _teachFromComputerNotice();
      return;
    }
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    await nav.push(MaterialPageRoute<void>(builder: (_) => GroupRoomScreen(groupId: groupId)));
    unawaited(refresh().catchError((_) {}));
  }

  // ---- Feature 4 (20 Dec 2026): invite code ----
  /// my_invite(): {enabled, pct, max_syp, cap_usd, monthly_cap, code?, invited?, rewarded_this_month?,
  /// rewards_total?, my_discount?}. Null until loaded (and in demo mode).
  Map<String, dynamic>? invite;
  bool get inviteOn => invite?['enabled'] == true;
  String get inviteCode => '${invite?['code'] ?? ''}';

  /// The discount waiting for this account's first single lesson of [price] (0 when none). The server takes off
  /// the same amount when the lesson is booked.
  double inviteDiscountFor(double price) {
    final d = invite?['my_discount'];
    if (d is! Map) return 0;
    return inviteDiscount(price: price, pct: ((d['pct'] as num?) ?? 0).toDouble(), capUsd: ((d['cap_usd'] as num?) ?? 0).toDouble());
  }

  Future<void> loadInvite() async {
    if (!live || _b.uid == null) return;
    try {
      invite = await _b.myInvite();
      notifyListeners();
    } catch (_) {/* switched off or offline: the box stays hidden */}
  }

  /// Saves this phone's id for the account (a hash on the server), at each sign-in.
  Future<void> _noteDevice() async {
    try {
      final id = await DeviceId.get();
      if (id != null) await _b.noteDevice(id);
    } catch (_) {}
    if (role != UserRole.tutor) unawaited(loadInvite());
  }

  /// The friend's code at sign-up. Returns the server's answer ({discount, …}) or null when it was refused
  /// (the reason is shown).
  Future<Map<String, dynamic>?> redeemInviteCode(String typed) async {
    final code = normalizeInviteCode(typed);
    if (!live) return {'ok': true, 'discount': true, 'pct': 0.2};
    try {
      final r = await _b.redeemInviteCode(code, await DeviceId.get());
      unawaited(loadInvite());
      return r;
    } catch (e) {
      say(Backend.errorText(e), bad: true);
      return null;
    }
  }

  // ---- Feature 5 (20 Dec 2026): weekly parent report ----
  bool notifyWeeklyReport = true;

  Future<void> loadWeeklyReportPref() async {
    if (!live || _b.uid == null || role != UserRole.parent) return;
    try {
      notifyWeeklyReport = await _b.weeklyReportPref();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setWeeklyReportPref(bool on) async {
    notifyWeeklyReport = on;
    notifyListeners();
    if (!live) return;
    try {
      await _b.setWeeklyReportPref(on);
    } catch (e) {
      say(Backend.errorText(e));
      await loadWeeklyReportPref();
    }
  }

  /// The parent's reports, newest first (demo mode: one sample report).
  Future<List<Map<String, dynamic>>> weeklyReports() async {
    if (!live) return [{'id': 'demo', 'week_end': DateTime.now().toIso8601String().substring(0, 10), 'read': false, 'children': ['—']}];
    return _b.myWeeklyReports();
  }

  Future<Map<String, dynamic>> weeklyReport(String id) async {
    if (!live) return {'id': id, 'children': const []};
    return _b.weeklyReport(id);
  }

  Future<void> setNotificationPref({bool? messages, bool? calls, bool? reminders}) async {
    notifyMessages = messages ?? notifyMessages;
    notifyCalls = calls ?? notifyCalls;
    notifyReminders = reminders ?? notifyReminders;
    notifyListeners();
    if (!live) return;
    try {
      await _b.setNotificationPrefs(messages: messages, calls: calls, reminders: reminders);
    } catch (e) {
      say(Backend.errorText(e));
      await loadNotificationPrefs();
    }
  }

  /// Sends a meeting link into the chat (anyone in the chat can join it any time) and returns the link.
  Future<String?> createMeeting(Conversation c) async {
    if (!await _callsOpen(c)) return null;
    final room = Calls.newRoom();
    final m = Message(mine: true, text: Calls.meeting(room), time: DateTime.now(), type: MsgType.call);
    c.messages.add(m);
    if (conversations.remove(c)) conversations.insert(0, c);
    notifyListeners();
    if (live) await _push(c, m);
    return Calls.shareLink(room);
  }

  // =====================================================================
  // tutor actions
  // =====================================================================
  /// Build 83: the switch moves only once the server saved it (isBusy('available') while waiting); false when
  /// it was not saved (the error is shown and the switch stays as it was).
  Future<bool> setAvailable(bool v) async {
    // A tutor whose phone can't ring while asleep would miss students' calls: finish "Receive calls" first.
    if (v && role == UserRole.tutor && !callSetup.done) {
      navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const CallSetupScreen(thenAvailable: true)));
      return false;
    }
    if (live) {
      final args = duty.dndArgs(available: v, minutes: v ? 0 : _dndLeft());
      if (!await _run(() => _b.rpc('set_availability', args), reload: false, busy: 'available')) return false;
    }
    tutorAvailable = v;
    if (v) {
      dndMinutes = 0;
      dndUntil = null;
    }
    notifyListeners();
    return true;
  }

  /// Minutes of do-not-disturb still running (kept when "available" is switched off).
  int _dndLeft() {
    final u = dndUntil;
    if (u == null) return 0;
    final m = u.difference(DateTime.now()).inMinutes;
    return m > 0 ? m : 0;
  }

  /// Session 2 (O.3): do-not-disturb for [minutes] (0 = stop it). "I'm available now" stays as the tutor left it:
  /// turning do-not-disturb off no longer switched it back on by itself.
  /// Build 83: shown only once the server saved it (isBusy('dnd') while waiting).
  Future<bool> setDnd(int minutes) async {
    if (live && !await _run(() => _b.rpc('set_availability', duty.dndArgs(available: tutorAvailable, minutes: minutes)), reload: false, busy: 'dnd')) {
      return false;
    }
    dndMinutes = minutes;
    dndUntil = minutes > 0 ? DateTime.now().add(Duration(minutes: minutes)) : null;
    notifyListeners();
    return true;
  }

  /// Build 83 (test: "start times every half hour" showed while the server kept 60): each setting changes on
  /// screen only after the server saved it. isBusy('instant' | 'packages' | 'rtMode' | 'startStep') meanwhile.
  Future<bool> updateTutorSettings({bool? instant, bool? packages, String? rtMode, int? startStep}) async {
    final busy = startStep != null ? 'startStep' : instant != null ? 'instant' : rtMode != null ? 'rtMode' : 'packages';
    if (live && (instant != null || rtMode != null || startStep != null)) {
      final ok = await _run(
        () => _b.updateTutor({
          if (instant != null) 'instant_booking': instant,
          if (rtMode != null) 'realtime_any_time': rtMode == 'any',
          if (startStep != null) 'start_step': scheduleStep(startStep), // Batch 6 (12.2)
        }),
        reload: false,
        busy: busy,
      );
      if (!ok) return false;
    }
    if (instant != null) instantBooking = instant;
    if (startStep != null) myStartStep = scheduleStep(startStep);
    if (rtMode != null) realtimeMode = rtMode;
    if (packages != null && live) {
      final before = Map<int, int>.from(packageDiscounts);
      final next = Map<int, int>.from(packageDiscounts);
      if (packages && _maxDiscount == 0) next..[4] = 5..[8] = 10..[12] = 15..[20] = 20; // a starting point he can change
      final d = packages ? next : {4: 0, 8: 0, 12: 0, 20: 0};
      if (!await _run(() => _b.setPackageDiscounts(d), reload: false, busy: 'packages')) {
        packageDiscounts
          ..clear()
          ..addAll(before);
        notifyListeners();
        return false;
      }
      packageDiscounts
        ..clear()
        ..addAll(next);
    }
    if (packages != null) packagesEnabled = packages;
    notifyListeners();
    return true;
  }

  void setPackageDiscount(int hours, int value, {bool save = true}) {
    packageDiscounts[hours] = value.clamp(0, 50).toInt();
    notifyListeners();
    if (save && live && packagesEnabled) _savePackageDiscounts();
  }

  /// Saves the four numbers the students are charged (Round F); packages off = all 0.
  void _savePackageDiscounts() {
    final d = packagesEnabled ? Map<int, int>.from(packageDiscounts) : {4: 0, 8: 0, 12: 0, 20: 0};
    _run(() => _b.setPackageDiscounts(d), reload: false);
  }

  int get _maxDiscount => packageDiscounts.values.fold(0, (a, b) => a > b ? a : b);

  /// Saves the tutor's weekly hours (students can only book inside them).
  Future<bool> saveWorkHours(List<WorkPeriod> periods) async {
    final sorted = [...periods]..sort((a, b) => a.weekday != b.weekday ? a.weekday - b.weekday : a.start - b.start);
    if (!live) {
      workHours = sorted;
      notifyListeners();
      say(_t('تم حفظ أوقات العمل', 'Working hours saved'));
      return true;
    }
    try {
      await withNetRetry(() => _b.setWorkingHours(DateTime.now().timeZoneOffset.inMinutes, [
            for (final p in sorted) {'weekday': p.weekday, 'start': WorkPeriod.hm(p.start), 'end': WorkPeriod.hm(p.end)},
          ]));
      workHours = sorted;
      notifyListeners();
      say(_t('تم حفظ أوقات العمل', 'Working hours saved'));
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  /// Batch 10 (14.7): saves the tutor's weekly duty hours for live help (an empty list = none).
  Future<bool> saveDutyHours(List<WorkPeriod> periods) async {
    final sorted = [...periods]..sort((a, b) => a.weekday != b.weekday ? a.weekday - b.weekday : a.start - b.start);
    if (live) {
      try {
        await withNetRetry(() => _b.setDutyHours(DateTime.now().timeZoneOffset.inMinutes, [
              for (final p in sorted) {'weekday': p.weekday, 'start': WorkPeriod.hm(p.start), 'end': WorkPeriod.hm(p.end)},
            ]));
      } catch (e) {
        _error(e);
        return false;
      }
    }
    dutyHours = sorted;
    notifyListeners();
    say(_t('تم حفظ ساعات المناوبة', 'Duty hours saved'));
    return true;
  }

  /// Batch 10: how many tutors are ready for live help in this subject now, and when the next duty starts.
  Future<({int ready, DateTime? nextDuty})?> liveHelpNow(String subject) async {
    if (!live) return null;
    try {
      final r = await _b.liveHelpNow(subject);
      final n = r['next_duty'];
      return (ready: (r['ready'] as num?)?.toInt() ?? 0, nextDuty: n == null ? null : Backend.time(n));
    } catch (_) {
      return null; // a server without batch 10
    }
  }

  /// Batch 10 (14.5): reads whether the AI report is switched on, and my own yes.
  Future<void> loadAiReport() async {
    if (!live) return;
    try {
      aiReportEnabled = (await _b.setting('ai_report_enabled')) == true;
      if (aiReportEnabled) aiReportOk = await _b.myAiReportOk();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setAiReportOk(bool ok) async {
    final before = aiReportOk;
    aiReportOk = ok;
    notifyListeners();
    if (!live) return;
    try {
      await _b.setAiReportOk(ok);
    } catch (e) {
      aiReportOk = before;
      notifyListeners();
      _error(e);
    }
  }

  /// Batch 10: the tutor's report screen for one lesson (participation totals, the AI draft when on).
  Future<Map<String, dynamic>?> lessonReportInfo(String lessonId) async {
    if (!live) return null;
    try {
      return await _b.lessonReportInfo(lessonId);
    } catch (_) {
      return null; // a server without batch 10: the report screen shows only the summary
    }
  }

  /// The AI lesson report draft (Gemini): written on the server from the lesson's content only, never sent by itself.
  Future<AiDraftResult> makeAiDraft(String lessonId, String points) async {
    if (!live) return const AiDraftResult(error: 'not_configured');
    return _b.aiLessonDraft(lessonId, points, ar: locale.languageCode == 'ar');
  }

  /// A tutor's working hours and already-booked times, for choosing a lesson time.
  Future<TutorSchedule> scheduleFor(Tutor t) async {
    if (!live || t.id.length < 20) {
      return TutorSchedule(tzOffset: DateTime.now().timeZoneOffset.inMinutes, periods: const [], busy: const []);
    }
    try {
      final r = await _b.tutorSchedule(t.id);
      return TutorSchedule(
        tzOffset: (r['tz_offset'] as num?)?.toInt() ?? 180,
        startStep: scheduleStep(r['start_step']), // Batch 6 (12.2)
        periods: [
          for (final x in (r['slots'] as List? ?? const []))
            WorkPeriod((x['weekday'] as num).toInt(), WorkPeriod.parse('${x['start']}'), WorkPeriod.parse('${x['end']}')),
        ],
        busy: [
          for (final x in (r['busy'] as List? ?? const [])) (start: Backend.time(x['start']), end: Backend.time(x['end'])),
        ],
      );
    } catch (_) {
      return TutorSchedule(tzOffset: DateTime.now().timeZoneOffset.inMinutes, periods: const [], busy: const []);
    }
  }

  Conversation acceptRequest(LiveRequest r, String greeting) {
    liveRequests.remove(r);
    final c = Conversation(
      id: live ? '' : 'cr${r.id}',
      name: r.studentName,
      color: r.color,
      online: true,
      messages: [
        if (r.text.isNotEmpty) Message(mine: false, text: r.text, time: r.created),
        if (r.voiceSeconds > 0) Message(mine: false, text: '', time: r.created, type: MsgType.voice, seconds: r.voiceSeconds),
        Message(mine: true, text: greeting, time: DateTime.now()),
      ],
    );
    conversations.insert(0, c);
    notifyListeners();
    if (live) {
      _creating[c] = () async {
        try {
          final id = '${await withNetRetry(() => _b.rpc('respond_live_request', {'p_request': r.id, 'p_accept': true, 'p_greeting': greeting}), retries: 0)}';
          _adopt(c, id);
          await _loadConversations();
          notifyListeners();
          return id;
        } catch (e) {
          conversations.remove(c);
          _creating.remove(c);
          _error(e);
          notifyListeners();
          rethrow;
        }
      }();
      _creating[c]!.catchError((_) => '');
    }
    return c;
  }

  /// Build 83: the request leaves the list only once the server took the "no" (isBusy('live:<id>') meanwhile).
  Future<bool> declineRequest(LiveRequest r) async {
    if (live && !await _run(() => _b.rpc('respond_live_request', {'p_request': r.id, 'p_accept': false}), reload: false, busy: 'live:${r.id}')) {
      return false;
    }
    liveRequests.remove(r);
    notifyListeners();
    return true;
  }

  Future<bool> setLessonLink(Lesson l, String link) async {
    if (live && !await _run(() => _b.rpc('set_lesson_link', {'p_lesson': l.id, 'p_meeting_url': link}), reload: false, busy: 'link:${l.id}')) {
      return false;
    }
    l.link = link;
    notifyListeners();
    return true;
  }

  /// Build 107 (17): returns null when the server took it, or why it refused (too early, the student did not
  /// join), which the screen shows in a box. isBusy('delivered:<id>').
  Future<String?> markDelivered(Lesson l) async {
    if (live) {
      final key = 'delivered:${l.id}';
      _busy.add(key);
      notifyListeners();
      try {
        await withNetRetry(() => _b.rpc('mark_lesson_delivered', {'p_lesson': l.id}), retries: 0);
        say(_t('تم تسجيل الدرس كمكتمل', 'Lesson marked as delivered'));
        unawaited(refresh());
        return null;
      } catch (e) {
        return isConnectionError(e) ? netFailText(ar: locale.languageCode == 'ar') : Backend.errorText(e);
      } finally {
        if (_busy.remove(key)) notifyListeners();
      }
    }
    l.status = LessonStatus.delivered;
    tutorPending += l.price * 0.85;
    notifyListeners();
    return null;
  }

  /// Build 83: reports that the student did not come. Returns null when the server took it, or the reason it
  /// refused (e.g. "The student joined this lesson"), which the screen shows in a box. isBusy('noshow:<id>').
  Future<String?> reportStudentNoShow(Lesson l) async {
    if (!live) return null;
    final key = 'noshow:${l.id}';
    _busy.add(key);
    notifyListeners();
    try {
      await withNetRetry(() => _b.rpc('report_student_no_show', {'p_lesson': l.id}), retries: 0);
      say(_t('تم تسجيل غياب الطالب', 'Student no-show reported'));
      unawaited(refresh());
      return null;
    } catch (e) {
      return isConnectionError(e) ? netFailText(ar: locale.languageCode == 'ar') : Backend.errorText(e);
    } finally {
      if (_busy.remove(key)) notifyListeners();
    }
  }

  /// Build 83: the tutor cancels a confirmed lesson with a reason. The server refunds the student in full,
  /// tells them the reason and counts it in the tutor's record. isBusy('tcancel:<id>').
  Future<bool> tutorCancelLesson(Lesson l, String reason) async {
    if (!live) {
      l.status = LessonStatus.cancelled;
      notifyListeners();
      return true;
    }
    return _run(() => _b.rpc('cancel_lesson', {'p_lesson': l.id, 'p_reason': reason.trim()}),
        busy: 'tcancel:${l.id}', ok: _t('أُلغي الدرس وأُعيد المبلغ كاملاً للطالب.', 'Lesson cancelled. The student gets a full refund.'));
  }

  static const _payoutMethods = {
    'sham_cash': 'sham_cash',
    'syriatel_cash': 'syriatel_cash',
    'mtn_cash': 'mtn_cash',
    'bank': 'bank_transfer',
    'paypal': 'paypal',
    'wu': 'western_union',
  };

  /// Asks Dars to send my earnings to the given account. True only when the server accepted it
  /// (the server's reason is shown otherwise). Nothing changes on screen before the server answers.
  Future<bool> requestPayout({required String method, required double amount, required String holderName, required String account}) async {
    if (!live) {
      tutorConfirmed = 0;
      notifyListeners();
      return true;
    }
    try {
      // Build 83: a time limit, but never sent twice (money).
      await withNetRetry(
          () => _b.rpc('request_payout', {
                'p_amount': double.parse(amount.toStringAsFixed(2)),
                'p_method': _payoutMethods[method] ?? 'bank_transfer',
                'p_details': {'holder_name': holderName.trim(), 'account': account.trim()},
              }),
          retries: 0);
      await refresh();
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }
}

/// Build 107 (8): the digits of a WhatsApp number for wa.me, or '' when it is missing or the old placeholder
/// (+963 000 000 000).
String supportWhatsAppDigits(Object? v) {
  var d = '${v ?? ''}'.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.length < 8 || d.length > 15) return '';
  if (RegExp(r'^0+$').hasMatch(d.substring(3))) return '';
  return d;
}
