/// Round I1c: is this sign-in event someone else's?
///
/// On the web, every tab of the same site shares one sign-in channel. The admin dashboard (older builds) used
/// the same one as the Dars web app, so signing in there — or its hourly token refresh — silently switched an
/// open web-app tab to the admin account (3 Dec test: wrong balance, wrong prices, refused bookings, and a
/// "student" call that was really sent by the admin). An event the app did not ask for is foreign:
/// * a sign-in of another account, or any sign-in while this app is signed out;
/// * a sign-out while this app is signed in.
/// The app's own calls (sign-in, codes, sign-out) and the restore at start are never foreign, and a token
/// refresh of our own account is not either.
bool isForeignAuthEvent({
  required String? savedUid,
  required String? newUid,
  required bool signedOut,
  required int ownCalls,
  required bool restoring,
}) {
  if (restoring || ownCalls > 0) return false;
  if (signedOut) return savedUid != null;
  if (newUid == null) return false;
  if (savedUid == null) return true;
  return newUid != savedUid;
}

/// Round I1c: a call that arrived by push rings only on the account it is for. Newer servers send the
/// caller (`sender_id`) and the person it is for (`for_user`); older pushes without them still ring.
bool pushedCallIsForMe(Map<String, dynamic> call, String? me) {
  if (me == null || me.isEmpty) return true; // not signed in yet: the old behaviour
  final sender = '${call['sender_id'] ?? ''}';
  final forUser = '${call['for_user'] ?? ''}';
  if (sender.isNotEmpty && sender == me) return false;
  if (forUser.isNotEmpty && forUser != me) return false;
  return true;
}
