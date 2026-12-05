import 'browser_signals_stub.dart' if (dart.library.js_interop) 'browser_signals_web.dart' as impl;

/// Batch 2 (11.0): what the browser says about the device (web app only; empty elsewhere).
Map<String, Object?> browserSignals() => impl.browserSignals();
