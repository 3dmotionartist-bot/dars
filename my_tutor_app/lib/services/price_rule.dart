/// Batch 3-fix2 (test 1b): one price rule on every screen — the server's tutor_price() at the person's own
/// study level, the price booking charges. The list, the profile and the booking steps all show it.
///
/// Test 1b, child account (middle school): list «يبدأ من 3,000» (base price), profile «2,700» (base × the level
/// factor, ignoring the tutor's own level price), booking «2,400» (the server). Now all three show 2,400.
library;

/// The price an hour for [level]: the server's table for that level first; for my own level the booking quote
/// or the search's level price; only when the server is not reachable the old estimate (base × level factor).
double hourlyPriceFor({
  required String level,
  Map<String, double>? table,
  String? ownLevel,
  double? quote,
  double? listPrice,
  required double base,
  required double factor,
}) {
  final t = table?[level];
  if (t != null) return t;
  if (ownLevel != null && level == ownLevel) {
    if (quote != null) return quote;
    if (listPrice != null) return listPrice;
  }
  return base * factor;
}

/// Do this tutor's levels cost differently? (Then the profile lists the price of each level.)
bool levelPricesDiffer(Map<String, double>? table) => table != null && table.values.toSet().length > 1;
