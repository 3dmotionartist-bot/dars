import '../data/models.dart';

/// 24 Dec (owner session, build 103): the sign-up age rules. The server applies the same rules when the account is
/// created (handle_new_user / signup_age_refusal, migration 059), so the app only says it first.
/// Same year arithmetic as the server: under 13 = this year - birth year <= 12; adult = this year - birth year > 18.
enum AgeRefusal { none, under13, adultOnly }

AgeRefusal signUpAgeRefusal(UserRole role, int birthYear, {int? thisYear}) {
  final age = (thisYear ?? DateTime.now().year) - birthYear;
  if (role != UserRole.student && age <= 18) return AgeRefusal.adultOnly;
  if (age <= 12) return AgeRefusal.under13;
  return AgeRefusal.none;
}

/// The years the age step offers: from 5 years ago back to 100 years ago (the server refuses under 13 anyway).
List<int> signUpYears({int? thisYear}) {
  final y = thisYear ?? DateTime.now().year;
  return [for (var v = y - 5; v >= y - 100; v--) v];
}
