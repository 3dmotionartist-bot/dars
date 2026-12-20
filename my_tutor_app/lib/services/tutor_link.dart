// 20 Dec 2026, item 7: the tutor's public profile link ("Share my profile").
// Pure rules (no Flutter, no network), tested in test/batch20dec_b_test.dart.

/// The page anyone can open: https://3dmotionartist-bot.github.io/dars/tutor/?id=<tutor id>.
/// On an Android phone with Dars installed the link opens the app (App Links, same site as the meeting links);
/// anywhere else it opens the web page with the name, photo, subjects, price, rating and "Book in Dars".
const tutorPageBase = 'https://3dmotionartist-bot.github.io/dars/tutor/';

final _uuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

String tutorShareLink(String tutorId) => '$tutorPageBase?id=$tutorId';

/// The tutor id in a link that opened the app or the web app, or null when it is not a tutor link:
/// the https page above, dars://tutor?id=…, or the web app opened with ?tutor=….
String? tutorIdFromLink(Uri? u) {
  if (u == null) return null;
  String? id;
  if (u.scheme == 'dars' && u.host == 'tutor') {
    id = u.queryParameters['id'];
  } else if (u.scheme == 'https' && u.host == '3dmotionartist-bot.github.io' && u.path.startsWith('/dars/tutor')) {
    id = u.queryParameters['id'];
  } else if (u.queryParameters.containsKey('tutor')) {
    id = u.queryParameters['tutor'];
  }
  id = id?.trim();
  return id != null && _uuid.hasMatch(id) ? id.toLowerCase() : null;
}

/// The message the tutor shares (WhatsApp, Facebook or copy). No phone number or contact, only the Dars link.
String tutorShareText({required String name, required List<String> subjects, required bool ar, required String link}) {
  final s = subjects.where((x) => x.trim().isNotEmpty).take(4).join(ar ? '، ' : ', ');
  return ar
      ? 'أنا $name، مدرّس على درس${s.isEmpty ? '' : ' ($s)'}. احجز درسك معي من هنا:\n$link'
      : "I'm $name, a tutor on Dars${s.isEmpty ? '' : ' ($s)'}. Book a lesson with me here:\n$link";
}

String facebookShareUrl(String link) => 'https://www.facebook.com/sharer/sharer.php?u=${Uri.encodeComponent(link)}';
String whatsappShareUrl(String text) => 'https://wa.me/?text=${Uri.encodeComponent(text)}';
