import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web app: the browser's own "online" flag (false only when the device surely has no network).
Future<bool?> deviceOnline({Duration limit = const Duration(seconds: 3)}) async {
  try {
    final nav = globalContext['navigator'] as JSObject?;
    final v = nav?['onLine'];
    if (v == null) return null;
    return (v as JSBoolean).toDart;
  } catch (_) {
    return null;
  }
}
