/// Round I1 (1.1, 2 Dec 2026): live notifications reach only the person they are for.
///
/// Cause found: the database lets admins read every notification, and the app's live connection receives every
/// row its user may read. An admin account used in the app (the owner's test student is an admin) therefore
/// popped up other people's booking notifications. The server no longer lets admins read them (migration
/// 20261202000025); these checks make the app safe on its own too, also after a sign-out / account switch.
library;

/// A live notification row is shown only to the account it was written for.
bool notificationIsMine(Map<String, dynamic> row, String? me) =>
    me != null && me.isNotEmpty && '${row['user_id'] ?? ''}' == me;

/// A live event belongs to the session that opened the channel: after a sign-out or a switch to another account,
/// late events of the old channel are dropped.
bool liveEventCurrent({required String? subscribedFor, required String? signedIn, required bool loggedIn}) =>
    loggedIn && subscribedFor != null && subscribedFor.isNotEmpty && subscribedFor == signedIn;
