import 'package:supabase/supabase.dart' show FunctionException;

import '../data/backend.dart';

/// Feature 6 (21 Dec 2026): server calls for group lessons, kept here so backend.dart does not grow.
extension GroupBackend on Backend {
  Future<bool> groupLessonsEnabled() async {
    final v = await setting('group_lessons_enabled');
    return v == true || v == 'true';
  }

  /// {group_min_students, group_max_students, group_cutoff_hours} with the defaults the server uses.
  Future<({int lo, int hi, int cutoff})> groupLimits() async {
    int n(Object? v, int d) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? d;
    final rows = await db.from('app_settings').select('key, value').inFilter('key', ['group_min_students', 'group_max_students', 'group_cutoff_hours']);
    Object? v(String k) => [for (final r in rows) if (r['key'] == k) r['value']].firstOrNull;
    final lo = n(v('group_min_students'), 2).clamp(2, 12);
    return (lo: lo, hi: n(v('group_max_students'), 6).clamp(lo, 12), cutoff: n(v('group_cutoff_hours'), 6).clamp(0, 72));
  }

  List<Map<String, dynamic>> _list(Object? r) => [for (final x in (r is List ? r : const [])) if (x is Map) Map<String, dynamic>.from(x)];
  Map<String, dynamic> _map(Object? r) => r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};

  Future<List<Map<String, dynamic>>> openGroupLessons({String? subject}) async =>
      _list(await db.rpc('open_group_lessons', params: {'p_subject': subject}));
  Future<Map<String, dynamic>> groupLesson(String id) async => _map(await db.rpc('group_lesson', params: {'p_group': id}));
  Future<List<Map<String, dynamic>>> myGroupLessons() async => _list(await db.rpc('my_group_lessons'));

  /// {lesson_id, group_id, status, price, wallet_used, amount_due, payment_id}
  Future<Map<String, dynamic>> bookGroupSeat(String id, {required bool useWallet, required String method}) async =>
      _map(await db.rpc('book_group_seat', params: {'p_group': id, 'p_use_wallet': useWallet, 'p_method': method}));

  Future<Map<String, dynamic>> createGroupLesson({
    required String subject,
    required DateTime start,
    required int minutes,
    required int capacity,
    required int minStudents,
    required double price,
    String? level,
    String? title,
    String? notes,
  }) async =>
      _map(await db.rpc('create_group_lesson', params: {
        'p_subject': subject,
        'p_starts_at': start.toUtc().toIso8601String(),
        'p_duration': minutes,
        'p_capacity': capacity,
        'p_price': price,
        'p_level': level,
        'p_min_students': minStudents,
        'p_title': (title ?? '').trim().isEmpty ? null : title!.trim(),
        'p_notes': (notes ?? '').trim().isEmpty ? null : notes!.trim(),
      }));

  Future<void> cancelGroupLesson(String id, String? reason) =>
      db.rpc('cancel_group_lesson', params: {'p_group': id, 'p_reason': (reason ?? '').trim().isEmpty ? null : reason!.trim()});
  Future<int> markGroupDelivered(String id) async => ((await db.rpc('mark_group_delivered', params: {'p_group': id})) as num?)?.toInt() ?? 0;
  Future<void> saveGroupSummary(String id, String text) => db.rpc('save_group_summary', params: {'p_group': id, 'p_text': text});

  // ---- the room ----
  Future<Map<String, dynamic>> groupRoomInfo(String id) async => _map(await db.rpc('group_room_info', params: {'p_group': id}));
  Future<void> logGroupAttendance(String id, String event, {String? device}) =>
      db.rpc('log_group_attendance', params: {'p_group': id, 'p_event': event, 'p_device': device});
  Future<List<Map<String, dynamic>>> groupMessages(String id, {int after = 0}) async =>
      _list(await db.rpc('group_messages', params: {'p_group': id, 'p_after': after}));
  Future<Map<String, dynamic>> sendGroupMessage(String id, String body) async =>
      _map(await db.rpc('send_group_message', params: {'p_group': id, 'p_body': body}));
  LiveChannel groupRoomChannel(String id) => liveChannel('dars-room-group-$id', mode: LiveMode.fallback); // new: private only

  // ---- the group call (media server) ----
  Future<void> groupCallPublish(String id, String session, List<Map<String, dynamic>> tracks) =>
      db.rpc('group_call_publish', params: {'p_group': id, 'p_session': session, 'p_tracks': tracks});
  Future<void> groupCallLeave(String id) => db.rpc('group_call_leave', params: {'p_group': id});
  Future<List<Map<String, dynamic>>> groupCallPeers(String id) async => _list(await db.rpc('group_call_peers', params: {'p_group': id}));

  /// The group-call edge function. Returns its JSON; {error: ...} when it refused (not_set_up, not_allowed, …).
  Future<Map<String, dynamic>> groupCall(Map<String, dynamic> body) async {
    try {
      final r = await db.functions.invoke('group-call', body: body).timeout(const Duration(seconds: 15));
      return _map(r.data);
    } on FunctionException catch (e) {
      final d = e.details;
      return d is Map ? Map<String, dynamic>.from(d) : {'error': 'status_${e.status}'};
    }
  }
}
