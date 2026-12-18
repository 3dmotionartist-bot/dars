import 'dart:async';

/// Build 83 (lost actions): every server call the person starts has a time limit, and a call that failed only
/// because the connection was dead (the Windows app was idle, the phone changed network) is sent once more.
/// A server refusal is never sent again. Plain Dart, so it is unit-tested.

/// The time limit for one try of a server call the person started.
const netCallLimit = Duration(seconds: 15);

final _netWords = RegExp(
  r'SocketException|ClientException|HandshakeException|HttpException|TimeoutException|'
  r'Connection (closed|reset|refused|failed|terminated|aborted)|Failed host lookup|Network is unreachable|'
  r'No route to host|Broken pipe|XMLHttpRequest error|Failed to fetch|NetworkError',
  caseSensitive: false,
);

/// True when [e] means "the server was not reached / did not answer" (no answer at all), not "the server said no".
bool isConnectionError(Object e) {
  if (e is TimeoutException) return true;
  final s = '$e';
  // The server answered (a refusal, a rule, a database error): never a connection problem.
  if (s.startsWith('PostgrestException') || s.startsWith('FunctionException') || s.startsWith('StorageException')) return false;
  // The sign-in service could not be reached (gotrue's own wrapper for network failures).
  if (s.startsWith('AuthRetryableFetchException')) return true;
  if (s.startsWith('AuthException') || s.startsWith('AuthApiException') || s.startsWith('AuthWeakPasswordException')) return false;
  return _netWords.hasMatch(s);
}

/// Should a failed try be sent again? Only connection failures, and only while tries are left.
bool shouldRetry(Object e, {required int attempt, int retries = 1}) => attempt < retries && isConnectionError(e);

/// Runs [call] with [limit] per try; a connection failure is tried again once (after [pause]).
/// Anything else (and the second failure) is thrown to the caller, who shows it.
Future<T> withNetRetry<T>(
  Future<T> Function() call, {
  Duration limit = netCallLimit,
  int retries = 1,
  Duration pause = const Duration(milliseconds: 400),
}) async {
  var attempt = 0;
  while (true) {
    try {
      return await call().timeout(limit);
    } catch (e) {
      if (!shouldRetry(e, attempt: attempt, retries: retries)) rethrow;
      attempt++;
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
  }
}

/// The text shown when a call still failed for the connection: nothing was saved.
String netFailText({required bool ar}) => ar
    ? 'تعذّر الوصول إلى الخادم، فلم يُحفظ شيء. تحقّق من الإنترنت وحاول مجدداً.'
    : 'Could not reach the server, so nothing was saved. Check the internet and try again.';
