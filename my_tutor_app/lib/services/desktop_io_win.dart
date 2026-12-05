import 'dart:io';

const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

/// Adds Dars to (or removes it from) the programs Windows starts at sign-in, for this Windows user only.
/// reg.exe is started detached, so no black console window flashes on screen.
Future<void> setStartWithWindows(bool on, {required String command}) async {
  if (!Platform.isWindows) return;
  final args = on
      ? ['add', _runKey, '/v', 'Dars', '/t', 'REG_SZ', '/d', command, '/f']
      : ['delete', _runKey, '/v', 'Dars', '/f'];
  try {
    final p = await Process.start('reg', args, mode: ProcessStartMode.detachedWithStdio);
    await p.stdout.drain<void>();
    await p.stderr.drain<void>();
  } catch (_) {}
}

/// Full path of the running Dars.exe.
String darsExecutable() => Platform.isWindows ? Platform.resolvedExecutable : '';
