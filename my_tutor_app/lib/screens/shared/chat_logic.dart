import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show TextDirection;

import '../../data/models.dart';

/// What the little mark under one of my messages shows.
enum Tick { none, sending, sent, read, failed, hidden }

Tick tickFor(Message m) {
  if (!m.mine || m.type == MsgType.system) return Tick.none;
  if (m.blocked) return Tick.hidden;
  if (m.failed) return Tick.failed;
  if (m.sending || m.remoteId == 0) return m.sending ? Tick.sending : Tick.sent;
  return m.readAt != null ? Tick.read : Tick.sent;
}

/// One row of the chat list: a message, a day header, or the "unread messages" line.
class ChatItem {
  final Message? message;
  final DateTime? day; // set for a day header
  final bool unreadLine;
  const ChatItem.message(Message this.message)
      : day = null,
        unreadLine = false;
  const ChatItem.day(DateTime this.day)
      : message = null,
        unreadLine = false;
  const ChatItem.unread()
      : message = null,
        day = null,
        unreadLine = true;
}

bool sameDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// Messages (oldest first) → rows (oldest first) with a header before each new day and the
/// "unread messages" line before the message with server id [firstUnreadId] (0 = no line).
List<ChatItem> buildChatItems(List<Message> messages, {int firstUnreadId = 0}) {
  final out = <ChatItem>[];
  DateTime? prev;
  for (final m in messages) {
    if (prev == null || !sameDay(prev, m.time)) out.add(ChatItem.day(m.time));
    if (firstUnreadId != 0 && m.remoteId == firstUnreadId) out.add(const ChatItem.unread());
    out.add(ChatItem.message(m));
    prev = m.time;
  }
  return out;
}

/// The first message from the other person that I had not read when the chat opened.
Message? firstUnreadOf(List<Message> messages, int unreadCount) {
  for (final m in messages) {
    if (!m.mine && m.type != MsgType.system && m.remoteId != 0 && m.readAt == null) return m;
  }
  // Fallback: the chat's unread counter (messages loaded before read times were known).
  if (unreadCount > 0 && unreadCount <= messages.length) {
    final m = messages[messages.length - unreadCount];
    return m.mine ? null : m;
  }
  return null;
}

/// "Today" / "Yesterday" / day.month.year, in the user's language.
String dayLabel(DateTime d, {required bool ar, DateTime? now}) {
  final n = (now ?? DateTime.now()).toLocal();
  final x = d.toLocal();
  if (sameDay(x, n)) return ar ? 'اليوم' : 'Today';
  if (sameDay(x, DateTime(n.year, n.month, n.day - 1))) return ar ? 'أمس' : 'Yesterday';
  return x.year == n.year ? '${x.day}/${x.month}' : '${x.day}/${x.month}/${x.year}';
}

final _rtl = RegExp(r'[֐-ࣿיִ-﷿ﹰ-﻿]');
final _ltr = RegExp(r'[A-Za-zÀ-ɏͰ-ϿЀ-ӿ]');

/// Direction of a text from its first strong letter (Arabic → right-to-left, Latin → left-to-right);
/// null when it has no letters (numbers, emoji), so the screen's direction is kept.
TextDirection? directionOf(String text) {
  for (final r in text.runes) {
    final ch = String.fromCharCode(r);
    if (_rtl.hasMatch(ch)) return TextDirection.rtl;
    if (_ltr.hasMatch(ch)) return TextDirection.ltr;
  }
  return null;
}

/// Batch 3-fix2 (test 1b): in the Windows app Enter sends the message and Shift+Enter starts a new line.
/// Phones keep Enter as a new line (their keyboards have no Shift+Enter).
bool enterSendsMessage({required bool desktop, required LogicalKeyboardKey key, required bool shift}) =>
    desktop && !shift && (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter);

/// Launch fixes (test 1c: a call that failed offline stayed under newer messages): messages that failed to go
/// out are shown where they belong by time, among the others. Messages still being sent stay at the end, in
/// the order they were written. Everything else keeps its order. Returns a new list.
List<Message> placeFailedByTime(List<Message> list) {
  final failed = [for (final m in list) if (m.failed && m.remoteId == 0) m];
  if (failed.isEmpty) return List.of(list);
  final rest = [for (final m in list) if (!(m.failed && m.remoteId == 0)) m];
  for (final f in failed) {
    var i = rest.length;
    for (var j = 0; j < rest.length; j++) {
      final r = rest[j];
      if (r.sending && r.remoteId == 0) {
        i = j; // never after messages still being sent
        break;
      }
      if (r.time.isAfter(f.time)) {
        i = j;
        break;
      }
    }
    rest.insert(i, f);
  }
  return rest;
}

/// Build 83 (chat remark b): the name a voice note or video is saved under before the Windows app opens it in
/// the computer's own player ("Dars-voice-812.m4a", "Dars-video-77.mp4"). [stored] is the stored path or link.
String mediaFileName({required bool voice, required String stored, int id = 0}) {
  final path = stored.split('?').first;
  final m = RegExp(r'\.([a-zA-Z0-9]{2,5})$').firstMatch(path);
  final ext = m?.group(1)?.toLowerCase() ?? (voice ? 'm4a' : 'mp4');
  final n = id > 0 ? '$id' : '${path.hashCode.abs()}';
  return 'Dars-${voice ? 'voice' : 'video'}-$n.$ext';
}

/// The file type of a voice note or video, from its name.
String mediaMime(String fileName) {
  final e = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
  return switch (e) {
    'm4a' || 'aac' => 'audio/mp4',
    'mp3' => 'audio/mpeg',
    'ogg' || 'oga' => 'audio/ogg',
    'opus' => 'audio/opus',
    'wav' => 'audio/wav',
    'webm' => 'video/webm',
    'mov' => 'video/quicktime',
    '3gp' => 'video/3gpp',
    'mkv' => 'video/x-matroska',
    'mp4' || 'm4v' => 'video/mp4',
    _ => 'application/octet-stream',
  };
}
