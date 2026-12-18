import 'file_safety.dart';

/// The web has no viewer apps: the caller opens the link instead (blocked when it is not a known kind of file).
Future<DocOpen> openDocument(String url, String fileName, String mime, {required ChatFileKind kind}) async =>
    fileTypeAllowed(fileExt(fileName), kind) ? DocOpen.failed : DocOpen.blocked;
