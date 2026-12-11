import 'dart:async';

/// Runs [run] once, [delay] after the last of a burst of calls (Batch 3-fix, B.3: a booking writes several
/// wallet rows; the balance is reloaded once).
class Debounced {
  final Duration delay;
  final void Function() run;
  Timer? _t;
  Debounced(this.delay, this.run);

  void call() {
    _t?.cancel();
    _t = Timer(delay, run);
  }

  void cancel() {
    _t?.cancel();
    _t = null;
  }
}
