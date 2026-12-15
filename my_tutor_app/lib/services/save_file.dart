// Batch 9 (14.3): saves a file made in the app (the lesson PDF) and opens it: a download on the web, the
// Downloads folder on a computer, a viewer app on a phone.
export 'save_file_stub.dart' if (dart.library.io) 'save_file_io.dart' if (dart.library.js_interop) 'save_file_web.dart';
