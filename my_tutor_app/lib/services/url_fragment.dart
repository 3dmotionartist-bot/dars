import 'url_fragment_stub.dart' if (dart.library.js_interop) 'url_fragment_web.dart' as impl;

/// Batch 3 (3.2): web app only — removes "#access_token=…" from the address bar after a password-reset link
/// was used, so the token is not left in the browser history. Does nothing elsewhere.
void clearUrlFragment() => impl.clearUrlFragment();
