class ChatCache {
  static Future<void> save(String uid, Map<String, dynamic> data, {String kind = 'chats'}) async {}
  static Future<Map<String, dynamic>?> read(String uid, {String kind = 'chats'}) async => null;
  static Future<void> clear() async {}
}
