// Web app: replace the address without the fragment (no reload, no new history entry).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

void clearUrlFragment() {
  try {
    final loc = globalContext['location'] as JSObject?;
    final history = globalContext['history'] as JSObject?;
    if (loc == null || history == null) return;
    final path = (loc['pathname'] as JSString?)?.toDart ?? '/';
    final search = (loc['search'] as JSString?)?.toDart ?? '';
    history.callMethod<JSAny?>('replaceState'.toJS, null, ''.toJS, '$path$search'.toJS);
  } catch (_) {}
}
