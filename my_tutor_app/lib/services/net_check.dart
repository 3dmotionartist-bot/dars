/// Build 83 (test: "The call relay is not answering" while the person's own internet was off): a quick look
/// at whether this device can reach the internet at all. true = online, false = surely offline,
/// null = can't tell (then the app keeps its old messages).
library;

export 'net_check_web.dart' if (dart.library.io) 'net_check_io.dart';
