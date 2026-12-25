import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart';

import '../config.dart';
import '../l10n.dart';
import '../services/live_channel.dart';
export '../services/live_channel.dart' show LiveChannel, LiveMode;
import '../services/server_text.dart';
import '../services/session_guard.dart';
import 'mock_data.dart';
import 'models.dart';

/// Thin wrapper around the Supabase backend (database rules live in my_tutor_backend/).
/// Every money / booking change goes through a server function, so the app can never
/// give itself credit or skip a rule.
class Backend {
  Backend._();
  static final Backend I = Backend._();

  static const _sessionKey = 'dars.session';
  late final SupabaseClient db;
  bool _ready = false;
  StreamSubscription<AuthState>? _authSub;

  bool get ready => _ready;
  String? get uid => _ready ? db.auth.currentUser?.id : null;

  /// A saved sign-in exists on this device, even if it could not be refreshed yet (no internet).
  bool hasSavedSession = false;

  /// The user id stored with the saved sign-in (known even while offline).
  String? savedUid;

  Future<void>? _initOnce;

  /// Safe to call many times / at the same time.
  Future<void> init() => _initOnce ??= _init();

  Future<void> _init() async {
    if (_ready || !DarsConfig.live) return;
    db = SupabaseClient(
      DarsConfig.supabaseUrl,
      DarsConfig.supabaseAnonKey,
      authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
    _ready = true;
    _authSub = db.auth.onAuthStateChange.listen((s) async {
      final p = await SharedPreferences.getInstance();
      // Round I1c: on the web, another tab of the same site (the admin dashboard of older builds) could push its
      // sign-in into this app. A sign-in or sign-out this app did not ask for puts our own sign-in back.
      if (isForeignAuthEvent(
          savedUid: savedUid,
          newUid: s.session?.user.id,
          signedOut: s.event == AuthChangeEvent.signedOut,
          ownCalls: _ownCalls,
          restoring: _restoring)) {
        unawaited(_putBackOwnSession());
        return;
      }
      if (s.session != null) {
        hasSavedSession = true;
        savedUid = s.session!.user.id;
        await p.setString(_sessionKey, jsonEncode(s.session!.toJson()));
      } else if (s.event == AuthChangeEvent.signedOut && !_restoring) {
        hasSavedSession = false;
        savedUid = null;
        await p.remove(_sessionKey);
      }
    });
    // Keep the user signed in between app launches — only "Sign out" (or a revoked account) ends it.
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_sessionKey);
    if (saved != null) {
      hasSavedSession = true;
      try {
        savedUid = ((jsonDecode(saved) as Map)['user'] as Map?)?['id'] as String?;
      } catch (_) {}
      await restore();
    }
  }

  bool _restoring = false;

  /// Auth calls this app is making right now (sign-in, sign-up, codes, sign-out, restore).
  int _ownCalls = 0;

  /// Called after our own sign-in was put back, so the app reloads everything as the right person.
  void Function()? onSessionPutBack;

  Future<T> _own<T>(Future<T> Function() call) async {
    _ownCalls++;
    try {
      return await call();
    } finally {
      // the auth event of this call arrives just after it returns
      Future<void>.delayed(const Duration(seconds: 2), () => _ownCalls--);
    }
  }

  Future<void> _putBackOwnSession() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_sessionKey);
    _restoring = true;
    try {
      if (saved == null) throw StateError('no own sign-in');
      await db.auth.recoverSession(saved);
    } catch (_) {
      // nothing to put back (or it was refused): sign out here rather than act as someone else
      hasSavedSession = false;
      savedUid = null;
      await prefs.remove(_sessionKey);
      try {
        await db.auth.signOut(scope: SignOutScope.local);
      } catch (_) {}
    } finally {
      _restoring = false;
    }
    onSessionPutBack?.call();
  }

  /// Re-activates the saved sign-in. Returns true when signed in. A network problem keeps the
  /// saved sign-in (we simply try again later); only a rejected/expired-for-good token removes it.
  Future<bool> restore() async {
    if (!_ready) return false;
    if (db.auth.currentSession != null && !db.auth.currentSession!.isExpired) return true;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_sessionKey);
    if (saved == null) return db.auth.currentUser != null;
    _restoring = true;
    try {
      await db.auth.recoverSession(saved);
      return db.auth.currentUser != null;
    } on AuthException catch (e) {
      final code = int.tryParse(e.statusCode ?? '') ?? 0;
      final msg = e.message.toLowerCase();
      final rejected = (code >= 400 && code < 500) || msg.contains('refresh token') || msg.contains('invalid');
      if (rejected) {
        hasSavedSession = false;
        savedUid = null;
        await prefs.remove(_sessionKey);
      }
      return false;
    } catch (_) {
      return false; // offline / server unreachable — keep the saved sign-in
    } finally {
      _restoring = false;
    }
  }

  Future<void> dispose() async {
    await _authSub?.cancel();
  }

  // ------------------------------------------------------------------ auth
  static String e164(String phone) => phone.replaceAll(RegExp(r'[^0-9+]'), '');

  /// Round E5: how phone sign-in codes are sent, from the admin setting "phone_signin":
  /// 'off' (email + password only — the default until the owner picks a provider), 'sms' or 'whatsapp'.
  static String phoneChannel = 'off';

  OtpChannel get _otpChannel => (phoneChannel == 'whatsapp' || (phoneChannel == 'off' && DarsConfig.otpChannel == 'whatsapp'))
      ? OtpChannel.whatsapp
      : OtpChannel.sms;

  /// 24 Dec: a new number needs [birthYear] (the age step); without it the code is only sent to an existing account.
  Future<void> sendPhoneCode(String phone, UserRole role, {int? birthYear}) => _own(() => db.auth.signInWithOtp(
        phone: e164(phone),
        channel: _otpChannel,
        shouldCreateUser: birthYear != null,
        data: {'role': role.name, if (birthYear != null) 'birth_year': birthYear},
      ));

  /// Round E5: add a phone number to the signed-in account (a code is sent to it; then [verifyLinkedPhone]).
  Future<void> linkPhone(String phone) => db.auth.updateUser(UserAttributes(phone: e164(phone)));

  Future<void> verifyLinkedPhone(String phone, String code) async {
    await _own(() => db.auth.verifyOTP(phone: e164(phone), token: code, type: OtpType.phoneChange));
  }

  Future<void> verifyPhoneCode(String phone, String code) async {
    await _own(() => db.auth.verifyOTP(phone: e164(phone), token: code, type: OtpType.sms));
  }

  /// Email + password (handy for testers before WhatsApp/SMS is connected).
  /// 24 Dec: a new account sends its year of birth; the server refuses the account without an allowed one.
  Future<void> emailSignIn(String email, String password, UserRole role, {required bool create, int? birthYear}) async {
    if (create) {
      final r = await _own(() => db.auth.signUp(
          email: email.trim(), password: password, data: {'role': role.name, if (birthYear != null) 'birth_year': birthYear}));
      if (r.session == null) {
        throw AuthException('Check your inbox to confirm your email, then sign in. (Admins can turn off "Confirm email" in Supabase → Authentication.)');
      }
    } else {
      await _own(() => db.auth.signInWithPassword(email: email.trim(), password: password));
    }
  }

  // ---- Batch 3 (3.2): forgot / change password ----

  /// The email this account signs in with (null for phone-only accounts).
  String? get accountEmail => _ready ? db.auth.currentUser?.email : null;

  /// Sends the reset link. Supabase answers the same whether the email exists or not.
  Future<void> sendPasswordReset(String email) =>
      db.auth.resetPasswordForEmail(email.trim(), redirectTo: DarsConfig.webAppUrl);

  /// Web app opened from the reset link: signs in with the link's one-time session.
  Future<bool> takeRecoveryLink(Uri url) async {
    final r = await _own(() => db.auth.getSessionFromUrl(url));
    final s = r.session;
    hasSavedSession = true;
    savedUid = s.user.id;
    final p = await SharedPreferences.getInstance();
    await p.setString(_sessionKey, jsonEncode(s.toJson()));
    return db.auth.currentUser != null;
  }

  /// After the reset link: the new password.
  Future<void> setNewPassword(String password) => _own(() => db.auth.updateUser(UserAttributes(password: password)));

  /// Account → Change password: the current password is checked first; other devices are signed out.
  Future<void> changePassword({required String email, required String current, required String next}) async {
    await _own(() => db.auth.signInWithPassword(email: email.trim(), password: current));
    await _own(() => db.auth.updateUser(UserAttributes(password: next)));
    try {
      await db.auth.signOut(scope: SignOutScope.others);
    } catch (_) {}
  }

  /// Phone-only accounts: add an email first (Supabase sends a confirmation link to it).
  Future<void> addEmail(String email) => _own(() => db.auth.updateUser(UserAttributes(email: email.trim())));

  /// 24 Dec: an under-age sign-up the age step refused: only the account type, the reason and the time are kept.
  Future<void> noteSignUpRefusal(String role, String reason) =>
      db.rpc('note_signup_refusal', params: {'p_role': role, 'p_reason': reason});

  // ---- Batch 3 (3.3): year of birth ----
  Future<Map<String, dynamic>> changeBirthYear(int year) async =>
      Map<String, dynamic>.from(await db.rpc('change_birth_year', params: {'p_year': year}) as Map);
  Future<void> cancelAgeChange() => db.rpc('cancel_age_change');
  Future<void> decideAgeChange(int id, bool approve) => db.rpc('decide_age_change', params: {'p_id': id, 'p_approve': approve});

  /// Waiting year-of-birth changes this person can see: his own, and (parents) his linked children's.
  Future<List<Map<String, dynamic>>> waitingAgeChanges() async {
    final rows = await db.from('age_changes').select('id, user_id, old_year, new_year, approver, created_at').eq('status', 'waiting');
    return [for (final r in rows) Map<String, dynamic>.from(r)];
  }

  Future<void> signOut() async {
    hasSavedSession = false;
    savedUid = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_sessionKey);
    try {
      await _own(() => db.auth.signOut());
    } catch (_) {}
  }

  // ------------------------------------------------------------------ reads
  Future<Map<String, dynamic>?> myProfile() => db.from('profiles').select().eq('id', uid!).maybeSingle();
  Future<Map<String, dynamic>?> myTutorProfile() => db.from('tutor_profiles').select().eq('user_id', uid!).maybeSingle();

  Future<List<String>> mySubjects() async {
    final rows = await db.from('tutor_subjects').select('subject_id').eq('tutor_id', uid!);
    return [for (final r in rows) '${r['subject_id']}'];
  }

  /// One page of the tutor list (Stage 3 B3), searched / filtered / sorted on the server.
  /// Each row also carries total_count (all tutors that match).
  Future<List<Map<String, dynamic>>> searchTutors({
    String? query,
    String? subject,
    String? gender,
    num? priceMin,
    num? priceMax,
    String sort = 'best',
    int limit = 30,
    int offset = 0,
    bool available = false,
    bool instant = false,
    bool packages = false,
    bool inPerson = false,
    List<String>? interests,
    String? level,
    String? curriculum,
  }) async {
    final params = <String, dynamic>{
      if (query != null && query.trim().isNotEmpty) 'p_query': query.trim(),
      if (subject != null) 'p_subject': subject,
      if (gender != null && gender != 'all') 'p_gender': gender,
      if (priceMin != null) 'p_price_min': priceMin,
      if (priceMax != null) 'p_price_max': priceMax,
      'p_sort': sort,
      'p_limit': limit,
      'p_offset': offset,
      if (available) 'p_available': true,
      if (instant) 'p_instant': true,
      if (packages) 'p_packages': true,
      if (inPerson) 'p_in_person': true,
      if (interests != null && interests.isNotEmpty) 'p_interests': interests,
      // Batch 3 (8.4): study level and curriculum
      if (level != null && level.isNotEmpty && level != 'all') 'p_level': level,
      if (curriculum != null && curriculum.isNotEmpty && curriculum != 'all') 'p_curriculum': curriculum,
    };
    dynamic r;
    try {
      r = await db.rpc('search_tutors', params: params);
    } on PostgrestException catch (e) {
      // a server without the Batch 3 step does not know the two filters yet: search without them
      if (!(params.containsKey('p_level') || params.containsKey('p_curriculum')) || e.code != 'PGRST202') rethrow;
      params
        ..remove('p_level')
        ..remove('p_curriculum');
      r = await db.rpc('search_tutors', params: params);
    }
    return [for (final x in (r as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  }

  /// Tutors by id (e.g. ones that accepted a live-help request).
  Future<List<Map<String, dynamic>>> tutorsByIds(List<String> ids) => db.from('public_tutors').select().inFilter('id', ids);

  /// One tutor with the full "about" text (the list leaves it out to stay small).
  Future<Map<String, dynamic>?> tutorRow(String id) => db.from('public_tutors').select().eq('id', id).maybeSingle();

  /// A tutor's visible reviews, newest first, [limit] at a time (loaded when the profile opens).
  Future<List<Map<String, dynamic>>> tutorReviews(String tutorId, {int offset = 0, int limit = 20}) => db
      .from('reviews')
      .select('id, stars, comment, created_at, reply, student_lessons')
      .eq('tutor_id', tutorId)
      .eq('status', 'visible')
      .order('created_at', ascending: false)
      .range(offset, offset + limit - 1);
  Future<List<Map<String, dynamic>>> myReviews() => db.from('reviews').select('lesson_id').eq('student_id', uid!);

  Future<List<Map<String, dynamic>>> myLessons({required bool asTutor}) =>
      db.from('lessons').select().eq(asTutor ? 'tutor_id' : 'student_id', uid!).order('starts_at').limit(500);
  Future<List<Map<String, dynamic>>> myPackages() => db.from('packages').select().eq('student_id', uid!).order('created_at', ascending: false);
  Future<List<Map<String, dynamic>>> walletTx() => db.from('wallet_transactions').select().eq('user_id', uid!).order('created_at', ascending: false).limit(100);
  /// Round F: total, held (earnings in their 48-hour hold or in dispute) and available.
  Future<Map<String, dynamic>?> myWallet() async {
    final r = await db.rpc('my_wallet');
    return r is Map ? Map<String, dynamic>.from(r) : null;
  }

  /// Round F: the tutor's four package discounts (4 / 8 / 12 / 20 hours, whole % 0–50).
  Future<void> setPackageDiscounts(Map<int, int> d) =>
      db.rpc('set_package_discounts', params: {'p_discounts': {for (final e in d.entries) '${e.key}': e.value}});

  Future<double> walletBalance() async {
    final r = await db.from('wallet_balances').select('balance').eq('user_id', uid!).maybeSingle();
    return _num(r?['balance']);
  }

  Future<List<Map<String, dynamic>>> notifications() => db.from('notifications').select().eq('user_id', uid!).order('created_at', ascending: false).limit(60);
  /// My chats, newest first. "Where I am student or tutor" lets the server use its two chat indexes.
  /// [since]: only chats with a message after that server time (the fallback reload).
  Future<List<Map<String, dynamic>>> conversations({String? since}) {
    var q = db.from('conversations').select().or('student_id.eq.$uid,tutor_id.eq.$uid');
    if (since != null) q = q.gt('last_message_at', since);
    return q.order('last_message_at', ascending: false).limit(100);
  }
  /// How many of the newest messages of each chat are loaded at first (older ones load on scroll).
  static const pageSize = 50;

  /// The newest [pageSize] messages of each chat, oldest first (asked 20 chats at a time,
  /// so no answer goes over the server's 1,000-row limit).
  Future<List<Map<String, dynamic>>> messagesFor(List<String> conversationIds) async {
    if (conversationIds.isEmpty) return [];
    final chunks = [
      for (var i = 0; i < conversationIds.length; i += 20)
        conversationIds.sublist(i, i + 20 > conversationIds.length ? conversationIds.length : i + 20),
    ];
    final parts = await Future.wait<List<Map<String, dynamic>>>([
      for (final ids in chunks) _rows('recent_messages', {'p_conversations': ids, 'p_limit': pageSize}),
    ]);
    return [for (final p in parts) ...p];
  }

  Future<List<Map<String, dynamic>>> _rows(String fn, Map<String, dynamic> params) async {
    final r = await db.rpc(fn, params: params);
    return [for (final x in (r as List)) Map<String, dynamic>.from(x as Map)];
  }

  /// [pageSize] messages of a chat written before the given one, oldest first.
  Future<List<Map<String, dynamic>>> olderMessages(String conversationId, DateTime beforeAt, int beforeId) => _rows('older_messages', {
        'p_conversation': conversationId,
        'p_before_at': beforeAt.toUtc().toIso8601String(),
        'p_before_id': beforeId,
        'p_limit': pageSize,
      });

  /// Names and photos of people I share a lesson or chat with (never their phone or email).
  Future<Map<String, String>> names(Iterable<String> ids) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return {};
    final rows = await _rows('partner_profiles', {'p_ids': list});
    for (final r in rows) {
      photos[r['id'] as String] = (r['avatar_url'] as String?) ?? '';
    }
    return {for (final r in rows) r['id'] as String: (r['full_name'] as String?) ?? ''};
  }

  /// Profile photos of the people I have chats / lessons with (filled by [names]).
  final Map<String, String> photos = {};

  Future<List<Map<String, dynamic>>> openLiveRequests() async {
    final rows = await db.from('live_requests').select().eq('status', 'open').gt('expires_at', DateTime.now().toUtc().toIso8601String()).order('created_at', ascending: false);
    final answered = await db.from('live_responses').select('request_id').eq('tutor_id', uid!);
    final done = {for (final a in answered) a['request_id']};
    return rows.where((r) => r['student_id'] != uid && !done.contains(r['id'])).toList();
  }

  Future<List<String>> liveAcceptedTutors(String requestId) async {
    final rows = await db.from('live_responses').select('tutor_id').eq('request_id', requestId).eq('accepted', true);
    return [for (final r in rows) r['tutor_id'] as String];
  }

  // ------------------------------------------------------------------ writes
  Future<dynamic> rpc(String fn, [Map<String, dynamic>? params]) => db.rpc(fn, params: params);

  // ------------------------------------------------------------------ working hours
  Future<List<Map<String, dynamic>>> myWorkHours() =>
      db.from('availability_slots').select('weekday, start_time, end_time').eq('tutor_id', uid!).order('weekday').order('start_time');

  Future<void> setWorkingHours(int tzOffset, List<Map<String, dynamic>> slots) =>
      db.rpc('set_working_hours', params: {'p_tz_offset': tzOffset, 'p_slots': slots});

  Future<Map<String, dynamic>> tutorSchedule(String tutorId) async =>
      Map<String, dynamic>.from((await db.rpc('tutor_schedule', params: {'p_tutor': tutorId})) as Map);

  // ------------------------------------------------------------------ calls
  /// Servers that help two phones find each other. STUN is public; the TURN relay (needed on most
  /// mobile networks) is entered by the admin in the dashboard and handed out only to signed-in users.
  Future<List<Map<String, dynamic>>> iceServers() async {
    final list = <Map<String, dynamic>>[
      {
        'urls': ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302', 'stun:stun.cloudflare.com:3478'],
      },
    ];
    // Stage 3 B2: short-lived relay passwords (Cloudflare) from the turn-credentials function first.
    try {
      final r = await db.functions.invoke('turn-credentials', body: const {}).timeout(const Duration(seconds: 6));
      final data = r.data;
      final servers = data is Map ? data['iceServers'] : null;
      if (data is Map && data['source'] == 'cloudflare' && servers is List && servers.isNotEmpty) {
        return [for (final x in servers) if (x is Map) Map<String, dynamic>.from(x)];
      }
    } catch (_) {/* not deployed yet / offline: the current relay below */}
    try {
      final r = await db.rpc('call_ice_servers');
      if (r is List) {
        for (final x in r) {
          if (x is Map) list.add(Map<String, dynamic>.from(x));
        }
      }
    } catch (_) {}
    return list;
  }

  // ---- Round E ----
  /// Uploads a verification document (ID, certificate, CV) to the private tutor-docs bucket and records it.
  Future<void> addTutorDocument(String kind, Uint8List bytes, String ext, String mime) async {
    final path = '$uid/$kind-${DateTime.now().millisecondsSinceEpoch}.$ext';
    await db.storage.from('tutor-docs').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime, upsert: false));
    await db.rpc('add_tutor_document', params: {'p_kind': kind, 'p_path': 'tutor-docs/$path'});
  }

  /// My verification documents: [{id, kind, file_path, created_at}].
  Future<List<Map<String, dynamic>>> myTutorDocuments() async =>
      List<Map<String, dynamic>>.from(await db.from('tutor_documents').select('id, kind, file_path, created_at').eq('tutor_id', uid!).order('created_at'));

  Future<void> removeTutorDocument(String id) => db.rpc('remove_tutor_document', params: {'p_id': id});

  /// Sends the application for review (after a rejection too); the code of conduct must be accepted.
  Future<void> submitTutorApplication() => db.rpc('submit_tutor_application', params: {'p_accept_conduct': true});

  /// Changes of an approved tutor that wait for the Dars team (null = none).
  Future<Map<String, dynamic>?> myPendingTutorChanges() async {
    final r = await db.rpc('my_pending_tutor_changes');
    return r is Map ? Map<String, dynamic>.from(r) : null;
  }

  /// Round E3: a student under 18 gets a code for his parent (needed: false once approved or 18+).
  Future<Map<String, dynamic>> myParentCode() async => Map<String, dynamic>.from(await db.rpc('my_parent_code') as Map);
  Future<Map<String, dynamic>> linkChildAccount(String code) async =>
      Map<String, dynamic>.from(await db.rpc('link_child_account', params: {'p_code': code}) as Map);
  Future<void> unlinkChildAccount(String studentId) => db.rpc('unlink_child_account', params: {'p_student': studentId});
  Future<Map<String, dynamic>> myChildren() async => Map<String, dynamic>.from(await db.rpc('my_children') as Map);
  Future<void> saveChildProfile({String? id, required String name, String? level, int? birthYear}) =>
      db.rpc('save_child_profile', params: {'p_id': id, 'p_name': name, 'p_level': level, 'p_birth_year': birthYear});
  Future<void> removeChildProfile(String id) => db.rpc('remove_child_profile', params: {'p_id': id});
  Future<Map<String, dynamic>> childActivity(String id) async =>
      Map<String, dynamic>.from(await db.rpc('child_activity', params: {'p_child': id}) as Map);
  Future<List<Map<String, dynamic>>> childChatMessages(String conversationId, {DateTime? before}) async {
    final r = await db.rpc('child_chat_messages', params: {'p_conversation': conversationId, 'p_before': before?.toUtc().toIso8601String()});
    return [for (final x in (r as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  }

  Future<List<String>> myBlockedUsers() async =>
      [for (final r in await db.from('user_blocks').select('blocked_id').eq('blocker_id', uid!)) '${r['blocked_id']}'];
  Future<void> blockUser(String userId) => db.rpc('block_user', params: {'p_user': userId});
  Future<void> unblockUser(String userId) => db.rpc('unblock_user', params: {'p_user': userId});

  /// Join / leave of a lesson's video room (kept for the Dars team, e.g. no-show disputes).
  Future<void> logAttendance(String lessonId, String event, {String? device}) async {
    if (device != null) {
      try {
        // Batch 2: which device joined (older servers don't have this form: then the plain one below)
        await db.rpc('log_lesson_attendance', params: {'p_lesson': lessonId, 'p_event': event, 'p_device': device});
        return;
      } catch (_) {}
    }
    await db.rpc('log_lesson_attendance', params: {'p_lesson': lessonId, 'p_event': event});
  }

  /// Batch 2 (11.0): must this tutor teach lessons from the computer? (false on older servers)
  Future<bool> tutorComputerOnly() async {
    try {
      final r = await db.rpc('my_teaching_rule');
      return r is Map && r['computer_only'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Round E4: the Terms version to accept and a deletion waiting ({version, accepted, deletion}).
  Future<Map<String, dynamic>?> termsStatus() async {
    final r = await db.rpc('terms_status');
    return r is Map ? Map<String, dynamic>.from(r) : null;
  }

  Future<void> acceptTerms(int version) => db.rpc('accept_terms', params: {'p_version': version});
  Future<Map<String, dynamic>> requestAccountDeletion() async => Map<String, dynamic>.from(await db.rpc('request_account_deletion') as Map);
  Future<void> cancelAccountDeletion() => db.rpc('cancel_account_deletion');

  // ---- Round D ----
  /// The call I started ended before the other person joined: they get one "missed call" (which also stops
  /// the ringing on their phone if the app is closed). True if it was sent.
  Future<bool> callNotAnswered(String room) async => (await db.rpc('call_not_answered', params: {'p_room': room})) == true;

  /// The server's clock (is a call found by a reload still ringing? — the phone's clock may be wrong).
  Future<DateTime?> serverNow() async {
    try {
      final r = await db.rpc('server_now').timeout(const Duration(seconds: 5));
      return r == null ? null : DateTime.parse('$r').toUtc();
    } catch (_) {
      return null;
    }
  }

  /// This phone's push token for the signed-in account (and the app's language for the notification texts).
  Future<void> saveDeviceToken(String token, {required String lang}) =>
      db.rpc('save_device_token', params: {'p_token': token, 'p_platform': 'android', 'p_lang': lang});

  Future<void> removeDeviceToken(String token) => db.rpc('remove_device_token', params: {'p_token': token});

  /// Notification switches: messages / calls / reminders (all on by default).
  Future<({bool messages, bool calls, bool reminders})> notificationPrefs() async {
    final r = await db.rpc('my_notification_prefs');
    final row = r is List && r.isNotEmpty ? r.first as Map : (r is Map ? r : const {});
    return (messages: row['messages'] != false, calls: row['calls'] != false, reminders: row['reminders'] != false);
  }

  Future<void> setNotificationPrefs({bool? messages, bool? calls, bool? reminders}) => db.rpc('set_notification_prefs',
      params: {'p_messages': messages, 'p_calls': calls, 'p_reminders': reminders});

  /// Batch 8 (file 10): the server's `realtime_public_fallback`: while it is true, apps also open the public
  /// channels beside the private ones so older builds still hear them. Read at each sign-in / app start.
  /// 18 Dec: off unless the server says it is on (a failed read no longer opens the public channels).
  bool realtimePublic = false;

  /// Chat broadcast (19 Dec): chat messages by private broadcast (true) or through postgres_changes like older
  /// builds (false). Server setting `chat_broadcast`, read with `realtime_public_fallback`; see [chatBroadcastOn].
  bool chatBroadcast = true;

  Future<void> refreshRealtimeMode() async {
    try {
      final rows = await db
          .from('app_settings')
          .select('key, value')
          .inFilter('key', ['realtime_public_fallback', 'chat_broadcast']).timeout(const Duration(seconds: 5));
      final m = <String, dynamic>{for (final r in rows) '${r['key']}': r['value']};
      final v = m['realtime_public_fallback'];
      realtimePublic = v == true || '$v' == 'true';
      chatBroadcast = chatBroadcastOn(m);
    } catch (_) {/* keep the last values (public off, chat broadcast on when never read) */}
  }

  /// Batch 8: a live channel, private first (see [LiveChannel]).
  LiveChannel liveChannel(String topic, {LiveMode mode = LiveMode.both}) => LiveChannel(db, topic, mode: mode, allowPublic: realtimePublic);

  /// Realtime room the two sides of a call use to exchange connection details.
  LiveChannel callChannel(String room) => liveChannel('dars-call-$room');

  /// Removing a channel is always put off to after the current realtime message: called from a realtime
  /// callback, it changed the client's channel list while the client was walking it ("Concurrent modification
  /// during iteration", phone tests 25–26 Nov 2026).
  Future<void> closeChannel(LiveChannel ch) async {
    try {
      await ch.close();
    } catch (_) {}
  }

  Future<void> updateProfile(Map<String, dynamic> values) => db.from('profiles').update(values).eq('id', uid!);
  Future<void> updateTutor(Map<String, dynamic> values) => db.from('tutor_profiles').update(values).eq('user_id', uid!);

  Future<void> saveTutorApplication({
    required Map<String, dynamic> profile,
    required Map<String, dynamic> tutor,
    required Set<String> subjects,
    required Set<String> curricula,
    required Map<String, double> levelPrices,
  }) async {
    final me = uid!;
    if (await myTutorProfile() == null) {
      throw PostgrestException(message: 'This account is registered as a student. Sign out and sign in again choosing "I am a tutor" with a different number or email.');
    }
    await updateProfile(profile);
    await updateTutor(tutor);
    await db.from('tutor_subjects').delete().eq('tutor_id', me);
    if (subjects.isNotEmpty) await db.from('tutor_subjects').insert([for (final s in subjects) {'tutor_id': me, 'subject_id': s}]);
    await db.from('tutor_curricula').delete().eq('tutor_id', me);
    if (curricula.isNotEmpty) await db.from('tutor_curricula').insert([for (final c in curricula) {'tutor_id': me, 'curriculum_id': c}]);
    await db.from('tutor_level_prices').delete().eq('tutor_id', me);
    if (levelPrices.isNotEmpty) {
      await db.from('tutor_level_prices').insert([
        for (final e in levelPrices.entries) {'tutor_id': me, 'level_id': e.key, 'price': double.parse(e.value.toStringAsFixed(2))}
      ]);
    }
  }

  /// Posts a message and returns the server's copy (id, time, and whether the contact filter hid it).
  /// [clientId] is made once per message: if an earlier attempt already reached the server
  /// (only the answer was lost), the server refuses the copy and the stored message is returned.
  Future<Map<String, dynamic>> sendMessage(String conversationId, String text,
      {String kind = 'text', int? seconds, String? fileUrl, String? clientId, int? replyTo}) async {
    try {
      return await db
          .from('messages')
          .insert({
            'conversation_id': conversationId,
            'sender_id': uid,
            'kind': kind,
            'body': text,
            if (seconds != null) 'duration_sec': seconds,
            if (fileUrl != null && fileUrl.isNotEmpty) 'file_url': fileUrl,
            if (clientId != null) 'client_id': clientId,
            if (replyTo != null && replyTo > 0) 'reply_to': replyTo,
          })
          .select()
          .single();
    } on PostgrestException catch (e) {
      if (e.code != '23505' || clientId == null) rethrow;
      return await db.from('messages').select().eq('sender_id', uid!).eq('client_id', clientId).single();
    }
  }

  static final _rnd = Random.secure();

  /// A random id (UUID v4), e.g. for a message or a receipt file name.
  static String newId() {
    final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  // ------------------------------------------------------------------ payments (transfer + receipt)
  /// Pay-to accounts the owner has set up, by method ('' = not offered).
  Future<Map<String, String>> payToAccounts() async {
    final rows = await db.from('app_settings').select('key, value').like('key', 'pay_to_%');
    final out = <String, String>{};
    for (final r in rows) {
      final v = r['value'];
      final s = (v is String ? v : '${v ?? ''}').trim();
      if (s.isNotEmpty) out['${r['key']}'.substring(7)] = s; // pay_to_sham_cash → sham_cash, pay_to_bank → bank
    }
    return out;
  }

  /// A setting everyone can read (e.g. min_app_build, top_up_min).
  /// Subjects (20 Dec): every subject of Admin → Subjects & levels, hidden ones too (active = false), by sort.
  Future<List<Map<String, dynamic>>> subjectRows() =>
      db.from('subjects').select('id, name_ar, name_en, icon, color, sort, active').order('sort');

  Future<dynamic> setting(String key) async => (await db.from('app_settings').select('value').eq('key', key).maybeSingle())?['value'];

  Future<List<Map<String, dynamic>>> myTopUps() =>
      db.from('payments').select().eq('user_id', uid!).eq('purpose', 'top_up').order('created_at', ascending: false).limit(30);

  /// The latest payment of one of my lessons (null if none).
  Future<Map<String, dynamic>?> latestPaymentFor(String lessonId) async {
    final rows = await db.from('payments').select().eq('user_id', uid!).eq('lesson_id', lessonId).order('created_at', ascending: false).limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  static PaymentInfo paymentFromRow(Map<String, dynamic> r) => PaymentInfo(
        id: '${r['id']}',
        amount: _num(r['amount']),
        method: '${r['method'] ?? ''}',
        status: '${r['status'] ?? ''}',
        reference: (r['reference'] as String?) ?? '',
        failReason: (r['fail_reason'] as String?) ?? '',
        created: time(r['created_at']),
      );

  static TransferInfo transferFromJson(Map r) => TransferInfo(
        paymentId: '${r['payment_id']}',
        amount: _num(r['amount']),
        method: '${r['method']}',
        payTo: '${r['pay_to'] ?? ''}',
        reference: '${r['reference'] ?? ''}',
      );

  /// Uploads a receipt under a new random name (receipts/<me>/<random id>.<ext>) and returns the stored path.
  /// Never overwrites: a receipt cannot be replaced once uploaded.
  Future<String> uploadReceipt(Uint8List bytes, String ext, String mime) async {
    final path = '$uid/${newId()}.$ext';
    await db.storage.from('receipts').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime, upsert: false));
    return 'receipts/$path';
  }

  // ------------------------------------------------------------------ files
  /// Uploads into "<my id>/<name>" of a storage bucket; returns "<bucket>/<path>".
  Future<String> upload(String bucket, String name, Uint8List bytes, String contentType) async {
    final path = '$uid/$name';
    await db.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: contentType, upsert: true));
    return '$bucket/$path';
  }

  static const _publicBuckets = {'avatars', 'tutor-media'};

  /// A URL that can be opened for a stored "<bucket>/<path>" (public link, or a 1-hour signed link).
  Future<String> fileUrl(String stored) async {
    if (stored.startsWith('http')) return stored;
    final i = stored.indexOf('/');
    if (i <= 0) return '';
    final bucket = stored.substring(0, i);
    final path = stored.substring(i + 1);
    if (_publicBuckets.contains(bucket)) return db.storage.from(bucket).getPublicUrl(path);
    return db.storage.from(bucket).createSignedUrl(path, 3600);
  }

  String publicUrl(String stored) {
    final i = stored.indexOf('/');
    return db.storage.from(stored.substring(0, i)).getPublicUrl(stored.substring(i + 1));
  }

  Future<void> markRead(String conversationId) => db.rpc('mark_conversation_read', params: {'p_conversation': conversationId});

  Future<void> reportConversation(String conversationId, String reason) =>
      db.rpc('report_conversation', params: {'p_conversation': conversationId, 'p_reason': reason});

  /// The price the server will charge: hourly price for my level and the real package discounts.
  Future<Map<String, dynamic>?> priceQuote(String tutorId, String level) async {
    final r = await db.rpc('price_quote', params: {'p_tutor': tutorId, 'p_level': level});
    return r == null ? null : Map<String, dynamic>.from(r as Map);
  }

  /// Batch 3-fix2: the tutor's price an hour for each study level he teaches (server rule, as booking charges).
  Future<Map<String, double>> tutorPrices(String tutorId) async {
    final r = await db.rpc('tutor_prices', params: {'p_tutor': tutorId});
    return {
      for (final e in (r as List? ?? const []))
        if (e is Map && e['level'] != null) '${e['level']}': ((e['hourly'] as num?) ?? 0).toDouble(),
    };
  }

  Future<void> markNotificationRead(int id) =>
      db.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).eq('id', id).eq('user_id', uid!);

  /// New hourly price: every level price moves by the same ratio.
  Future<void> updateTutorPrice(double price, double oldPrice) async {
    await updateTutor({'hourly_price': double.parse(price.toStringAsFixed(2))});
    final rows = await db.from('tutor_level_prices').select().eq('tutor_id', uid!);
    final f = oldPrice > 0 ? price / oldPrice : 1.0;
    for (final r in rows) {
      final p = _num(r['price']) * f;
      await db.from('tutor_level_prices').update({'price': double.parse((p < 1 ? 1 : p).toStringAsFixed(2))}).eq('tutor_id', uid!).eq('level_id', '${r['level_id']}');
    }
  }

  Future<void> setMySubjects(Set<String> subjects) async {
    final me = uid!;
    await db.from('tutor_subjects').delete().eq('tutor_id', me);
    await db.from('tutor_subjects').insert([for (final s in subjects) {'tutor_id': me, 'subject_id': s}]);
  }

  Future<void> markNotificationsRead() =>
      db.from('notifications').update({'read_at': DateTime.now().toUtc().toIso8601String()}).eq('user_id', uid!).isFilter('read_at', null);

  Future<void> submitLead(Map<String, dynamic> lead) => db.from('leads').insert(lead);

  /// Pushes new chat messages / notifications / live requests to the app as they happen.
  LiveChannel listen({
    required void Function(Map<String, dynamic>) onMessage,
    required void Function(Map<String, dynamic>) onNotification,
    void Function(Map<String, dynamic>)? onMessageUpdate,
    void Function(Map<String, dynamic>)? onLiveRequest,
    void Function()? onConnected,
    void Function()? onDisconnected,
  }) {
    // Chat broadcast (19 Dec): with the server's chat_broadcast on, my chat messages come as private broadcasts
    // on this channel (the server checks nothing per person online); postgres_changes on messages stays only for
    // the public channel, which opens only if the private one is refused. Off: postgres_changes as before.
    final bc = chatBroadcast;
    var ch = liveChannel('dars-${uid ?? 'anon'}', mode: LiveMode.fallback);
    if (bc) {
      ch = ch.onBroadcast(event: 'message', callback: (m) {
        final r = chatRowOf(m);
        if (r != null) onMessage(r);
      });
    }
    ch = ch
        .onPostgresChanges(
            event: PostgresChangeEvent.insert, schema: 'public', table: 'messages', onlyOnPublic: bc, callback: (p) => onMessage(p.newRecord))
        // Round I1 (1.1): only my own notifications, also for admin accounts (the server filters before sending).
        .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: uid == null ? null : PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid!),
            callback: (p) => onNotification(p.newRecord));
    if (onMessageUpdate != null) {
      // "read" ticks: the other person opened the chat.
      if (bc) {
        ch = ch.onBroadcast(event: 'message_update', callback: (m) {
          final r = chatRowOf(m);
          if (r != null) onMessageUpdate(r);
        });
      }
      ch = ch.onPostgresChanges(
          event: PostgresChangeEvent.update, schema: 'public', table: 'messages', onlyOnPublic: bc, callback: (p) => onMessageUpdate(p.newRecord));
    }
    if (onLiveRequest != null) {
      ch = ch.onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'live_requests', callback: (p) => onLiveRequest(p.newRecord));
    }
    return ch.subscribe((status, error) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        onConnected?.call();
      } else {
        // channelError / timedOut / closed: live updates stopped until the client reconnects.
        onDisconnected?.call();
      }
    });
  }

  /// Batch 3-fix (B.3): every change of my wallet (top-up, admin add / deduct, booking, refund, earning) as it
  /// happens. A channel of its own, so an older server without it never stops the chat channel.
  LiveChannel listenWallet(void Function() onChange) => liveChannel('dars-wallet-${uid ?? 'anon'}', mode: LiveMode.fallback)
      .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'wallet_transactions',
          filter: uid == null ? null : PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid!),
          callback: (_) => onChange())
      .subscribe();

  Future<void> unlisten(LiveChannel ch) => ch.close(); // put off to after the current realtime message, see [closeChannel]

  // ------------------------------------------------------------------ mapping helpers
  static double _num(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse('$v') ?? 0);
  static int _int(dynamic v) => _num(v).round();
  static DateTime time(dynamic v) => v == null ? DateTime.now() : DateTime.parse('$v').toLocal();

  static const _palette = [
    Color(0xFF2F6BFF), Color(0xFF7B61FF), Color(0xFF0E8F7E), Color(0xFFF59E0B), Color(0xFF22B573),
    Color(0xFFE5484D), Color(0xFF5B45D6), Color(0xFF0EA5E9), Color(0xFFEC4899),
  ];
  static Color colorFor(String s) => _palette[s.codeUnits.fold<int>(0, (a, c) => a + c) % _palette.length];

  static const _langs = {
    'ar': L('العربية', 'Arabic'), 'en': L('الإنجليزية', 'English'), 'fr': L('الفرنسية', 'French'),
    'tr': L('التركية', 'Turkish'), 'de': L('الألمانية', 'German'), 'es': L('الإسبانية', 'Spanish'),
  };

  static Tutor tutorFromRow(Map<String, dynamic> r, {List<Review> reviews = const [], Set<String> interests = const {}}) {
    final id = (r['id'] ?? r['user_id']) as String;
    final name = (r['full_name'] as String?)?.trim();
    final display = (name == null || name.isEmpty) ? 'مدرّس' : name;
    final subjects = [for (final s in (r['subject_ids'] as List?) ?? const []) '$s'];
    final langs = <L>[];
    for (final l in (r['languages'] as List?) ?? const []) {
      final code = l is Map ? '${l['code']}' : '$l';
      langs.add(_langs[code] ?? L(code.toUpperCase(), code.toUpperCase()));
    }
    final rating = _num(r['rating_avg']);
    final overlap = subjects.where(interests.contains).length;
    final country = (r['country'] as String?) ?? '';
    final headline = (r['headline'] as String?) ?? '';
    final about = (r['about'] as String?) ?? '';
    return Tutor(
      id: id,
      name: L(display, display),
      headline: L(headline, headline),
      about: L(about, about),
      subjectIds: subjects.isEmpty ? ['math'] : subjects,
      tags: const [],
      rating: rating,
      reviewCount: _int(r['rating_count']),
      hoursTaught: _int(r['hours_taught'] ?? (_num(r['minutes_taught']) / 60)),
      students: _int(r['students']),
      pricePerHour: _int(r['hourly_price']).clamp(1, 100000).toInt(),
      levelPrice: r['level_price'] == null ? null : _num(r['level_price']), // Batch 3-fix2: my level's price
      maxDiscount: _int(r['max_package_discount']),
      trialPrice: r['trial_price'] == null ? null : _num(r['trial_price']),
      available: r['available_now'] == true,
      instantBooking: r['instant_booking'] != false,
      isNew: r['is_new'] == true,
      gender: (r['gender'] as String?) ?? 'm',
      country: L(country, country),
      languages: langs.isEmpty ? const [L('العربية', 'Arabic')] : langs,
      years: _int(r['years_experience']),
      matchScore: (55 + rating * 6 + overlap * 8 + (r['available_now'] == true ? 4 : 0)).clamp(0, 99).round(),
      color: colorFor(id),
      teachesOnline: r['teaches_online'] != false,
      teachesInPerson: r['teaches_in_person'] == true,
      cancelHours: _int(r['cancel_hours'] ?? 12),
      reviews: reviews,
      photoUrl: (r['avatar_url'] as String?) ?? '',
      videoUrl: (r['video_url'] as String?) ?? '',
      firstLessonText: ((r['first_lesson_text'] as String?) ?? '').trim(), // Batch 6 (9.5)
      recordChecked: r['record_checked'] == true || r['record_checked_at'] != null, // Batch 6 (9.5)
      stub: r['_stub'] == true,
    );
  }

  static Tutor stubTutor(String id, String name) => tutorFromRow({'id': id, 'full_name': name, 'hourly_price': 10, '_stub': true});

  static LessonStatus lessonStatus(String s) => switch (s) {
        'pending_payment' => LessonStatus.pending,
        'confirmed' => LessonStatus.upcoming,
        'cancelled' => LessonStatus.cancelled,
        _ => LessonStatus.delivered, // delivered, no_show, disputed
      };

  static Lesson lessonFromRow(Map<String, dynamic> r, {required Tutor tutor, required L studentName, bool reviewed = false}) {
    final subject = MockData.subject((r['subject_id'] as String?) ?? tutor.subjectIds.first).name;
    final status = '${r['status']}';
    final child = '${r['child_name'] ?? ''}'.trim();
    return Lesson(
      id: r['id'] as String,
      tutor: tutor,
      // A lesson a parent booked for a child shows the child first: "Tala (Ahmad)".
      studentName: child.isEmpty ? studentName : L('$child (${studentName.ar})', '$child (${studentName.en})'),
      childName: child,
      subject: subject,
      start: time(r['starts_at']),
      minutes: _int(r['duration_min']),
      online: r['mode'] != 'in_person',
      status: lessonStatus(status),
      price: _num(r['price']),
      link: r['meeting_url'] as String?,
      reviewed: reviewed || status == 'disputed' || status == 'no_show',
      number: _int(r['number']),
      commission: _num(r['commission']),
      studentId: '${r['student_id'] ?? ''}',
      subjectId: '${r['subject_id'] ?? ''}',
      state: status == 'no_show' || status == 'disputed' ? status : '',
      isTrial: r['is_trial'] == true,
      summary: '${r['summary'] ?? ''}',
      firstRefunded: r['first_refund_at'] != null,
      rescheduleCount: _int(r['reschedule_count']),
      // Session 1 (2): the server holds the booking until the tutor accepts (older servers send nothing).
      awaitingTutor: status == 'confirmed' && r['awaiting_tutor'] == true,
      approvalDeadline: r['approval_deadline'] == null ? null : time(r['approval_deadline']),
      cancelReason: '${r['cancel_reason'] ?? ''}'.trim(), // Build 83: the tutor's reason, shown to the student
      groupId: '${r['group_id'] ?? ''}', // Feature 6: a seat in a group lesson (older servers send nothing)
    );
  }

  static MsgType msgType(String k) => switch (k) {
        'voice' => MsgType.voice,
        'image' => MsgType.image,
        'file' => MsgType.file,
        'system' => MsgType.system,
        'call' => MsgType.call,
        _ => MsgType.text,
      };

  static final _videoName = RegExp(r'\.(mp4|mov|m4v|webm|3gp|mkv)$', caseSensitive: false);

  static Message messageFromRow(Map<String, dynamic> r, String? me) {
    final body = (r['body'] as String?) ?? '';
    final url = (r['file_url'] as String?) ?? '';
    var type = msgType('${r['kind']}');
    if (type == MsgType.file && (_videoName.hasMatch(body) || _videoName.hasMatch(url))) type = MsgType.video;
    return Message(
      mine: r['sender_id'] != null && r['sender_id'] == me,
      text: body,
      time: time(r['created_at']),
      type: type,
      seconds: _int(r['duration_sec']),
      remoteId: _int(r['id']),
      url: url,
      readAt: r['read_at'] == null ? null : time(r['read_at']),
      blocked: r['blocked'] == true,
      clientId: r['client_id'] as String?,
      replyTo: _int(r['reply_to']),
      deleted: r['deleted_at'] != null,
    );
  }

  /// Round G1: the sender deletes his message for both people (the admins keep a copy).
  Future<void> deleteMessage(int id) => db.rpc('delete_message', params: {'p_message': id});

  /// Round H2: an app error for the admins (also before sign-in).
  Future<void> reportError(Map<String, dynamic> params) => db.rpc('report_app_error', params: params);

  // ---- 20 Dec batch (items 8 and 10) ----
  /// The tutor's start checklist (photo, bio, subjects and price, documents, working hours, try the room, pct).
  Future<Map<String, dynamic>?> myTutorChecklist() async {
    final r = await db.rpc('my_tutor_checklist');
    return r == null ? null : Map<String, dynamic>.from(r as Map);
  }

  /// The tutor opened the practice room (the checklist's last step).
  Future<void> markRoomTried() => db.rpc('mark_room_tried');

  /// A screenshot for a problem report, in the private bucket "problem-shots" (only admins can open it).
  /// Returns the path inside the bucket ("<my id>/<file>.png").
  Future<String> uploadProblemShot(Uint8List png) async {
    final path = '$uid/problem-${DateTime.now().millisecondsSinceEpoch}.png';
    await db.storage.from('problem-shots').uploadBinary(path, png, fileOptions: const FileOptions(contentType: 'image/png'));
    return path;
  }

  Future<void> reportProblem(Map<String, dynamic> params) => db.rpc('report_problem', params: params);

  /// Round G2: "I have Dars open" (the server writes it at most once a minute).
  Future<void> touchPresence() => db.rpc('touch_presence');

  /// Round G2: when the other person of my chat was last seen (null = unknown).
  Future<DateTime?> lastSeen(String userId) async {
    final r = await db.rpc('last_seen', params: {'p_user': userId});
    return r == null ? null : DateTime.tryParse('$r');
  }

  /// Round G2: "typing…" signals of one chat (nothing is stored).
  LiveChannel typingChannel(String conversationId) => liveChannel('dars-typing-$conversationId');

  static WalletTx txFromRow(Map<String, dynamic> r) {
    final note = (r['note'] as String?) ?? '';
    final title = switch ('${r['kind']}') {
      'booking' => const L('حجز درس / باقة', 'Lesson / package booking'),
      'refund' => const L('استرداد', 'Refund'),
      'earning' => const L('أرباح درس', 'Lesson earnings'),
      'payout' => const L('طلب تحويل أرباح', 'Payout request'),
      'top_up' => const L('شحن رصيد', 'Top-up'),
      'referral' => const L('مكافأة دعوة', 'Invite reward'), // Feature 4 (20 Dec)
      // Feature 9 (22 Dec): a premium plan charge (minus) or its refund (plus)
      'premium' => _num(r['amount']) < 0 ? const L('الاشتراك المميز', 'Premium plan') : const L('استرداد الاشتراك المميز', 'Premium plan refund'),
      _ => L('تعديل رصيد · $note', 'Balance adjustment · $note'),
    };
    return WalletTx(title, _num(r['amount']), time(r['created_at']), const L('مكتمل', 'Completed'));
  }

  static AppNotification notificationFromRow(Map<String, dynamic> r) {
    final title = (r['title'] as String?) ?? '';
    final body = (r['body'] as String?) ?? '';
    final data = (r['data'] as Map?) ?? const {};
    final urgent = data['urgent'] == true;
    // Round H1: the Arabic saved with the notification, else the server's list, else the usual titles.
    final titleAr = (data['title_ar'] as String?) ?? ServerText.ar(title) ?? _arTitles[title] ?? title;
    final bodyAr = (data['body_ar'] as String?) ?? ServerText.ar(body) ?? body;
    return AppNotification(
      L(titleAr, title),
      L(bodyAr, body),
      time(r['created_at']),
      urgent ? Icons.bolt_rounded : Icons.notifications_rounded,
      urgent ? const Color(0xFFF59E0B) : const Color(0xFF0E8F7E),
      read: r['read_at'] != null,
      data: Map<String, dynamic>.from(data),
      remoteId: _int(r['id']),
    );
  }

  // Server notifications are written in English; show the usual ones in Arabic too.
  static const _arTitles = {
    'New lesson booked': 'تم حجز درس جديد',
    'New package purchased': 'تم شراء باقة جديدة',
    'Payment & booking confirmed': 'تم تأكيد الدفع والحجز',
    'New booking': 'حجز جديد',
    'Refund issued': 'تم استرداد المبلغ لرصيدك',
    'Profile under review': 'ملفك قيد المراجعة',
    'Payout approved': 'تمت الموافقة على طلب التحويل',
    'Payout paid': 'تم تحويل أرباحك',
    'Payout rejected': 'تم رفض طلب التحويل',
    'Lesson cancelled': 'تم إلغاء الدرس',
    'Lesson rescheduled': 'تم تغيير موعد الدرس',
    'We value your opinion!': 'رأيك يهمنا!',
    'New review received': 'وصلك تقييم جديد',
    'Missed lesson': 'درس فائت',
    'Real time request!': 'طلب مساعدة فورية!',
    'A tutor accepted your request': 'قبِل مدرس طلبك',
    'Your profile is approved': 'تم اعتماد ملفك',
    'Your profile needs changes': 'ملفك يحتاج تعديلات',
  };

  /// A server refusal or failure as the person should read it: in Arabic when the app is in Arabic (Round H1).
  static String errorText(Object e) {
    if (e is AuthException) return ServerText.show(e.message);
    if (e is PostgrestException) return ServerText.show(e.message);
    final s = '$e';
    return ServerText.show(s.startsWith('Exception: ') ? s.substring(11) : s);
  }

  // Round H part 2: review replies, trial lesson, first-lesson refund, lesson summary.
  Future<void> replyToReview(String reviewId, String text) => db.rpc('reply_to_review', params: {'p_review': reviewId, 'p_text': text});
  Future<void> setTrialPrice(double? price) => db.rpc('set_trial_price', params: {'p_price': price});
  Future<Map<String, dynamic>> bookTrialLesson({required String tutorId, required DateTime start, String? subject, bool online = true, bool useWallet = true, String method = 'card'}) async =>
      Map<String, dynamic>.from(await db.rpc('book_trial_lesson', params: {
        'p_tutor': tutorId,
        'p_starts_at': start.toUtc().toIso8601String(),
        'p_subject': subject,
        'p_mode': online ? 'online' : 'in_person',
        'p_use_wallet': useWallet,
        'p_method': method,
      }) as Map);
  Future<num> firstLessonRefund(String lessonId) async => (await db.rpc('first_lesson_refund', params: {'p_lesson': lessonId})) as num;
  Future<void> saveLessonSummary(String lessonId, String text) => db.rpc('save_lesson_summary', params: {'p_lesson': lessonId, 'p_text': text});
  /// Build 107 (F.2): one summary for a whole group lesson, saved on every seat by the server.
  Future<void> saveGroupSummary(String groupId, String text) => db.rpc('save_group_summary', params: {'p_group': groupId, 'p_text': text});

  /// Round H1: the English → Arabic list of server texts (anyone may read it).
  Future<List<Map<String, dynamic>>> serverTexts() async =>
      List<Map<String, dynamic>>.from(await db.from('server_texts').select('id, pattern, ar').order('id'));
}
