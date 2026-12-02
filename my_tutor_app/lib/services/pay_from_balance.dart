/// "Pay from my balance" on a booking that waits for payment (Round I1b).
///
/// Splits the amount to pay between the Dars balance and a transfer, the same way the server's
/// pay_pending_from_wallet does: the whole balance up to the amount, the rest by transfer.
class BalanceSplit {
  const BalanceSplit(this.fromBalance, this.byTransfer);
  final double fromBalance;
  final double byTransfer;

  /// Nothing can come from the balance (empty or negative).
  bool get none => fromBalance <= 0;

  /// The balance covers everything.
  bool get full => fromBalance > 0 && byTransfer <= 0;
}

BalanceSplit splitWithBalance(double balance, double amount) {
  final b = balance > 0 ? balance : 0.0;
  final a = amount > 0 ? amount : 0.0;
  final use = b < a ? b : a;
  // cents, so 0.1 + 0.2 never leaves 0.0000001 "to transfer"
  final rest = ((a - use) * 100).round() / 100;
  return BalanceSplit((use * 100).round() / 100, rest);
}
