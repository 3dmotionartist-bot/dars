import 'dart:async';
import 'dart:io';

import '../config.dart';

/// Phone and Windows app: opens (and closes at once) a connection to the Dars server, at most [limit].
/// A name lookup alone is not enough: Windows answers it from its cache while the internet is off.
Future<bool?> deviceOnline({Duration limit = const Duration(seconds: 3)}) async {
  final host = Uri.tryParse(DarsConfig.supabaseUrl)?.host ?? '';
  if (host.isEmpty) return null;
  try {
    final s = await Socket.connect(host, 443, timeout: limit);
    s.destroy();
    return true;
  } on SocketException {
    return false;
  } on TimeoutException {
    return false;
  } catch (_) {
    return null;
  }
}
