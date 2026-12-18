import 'dart:async';

import 'package:flutter/material.dart';

/// Build 83 (lost actions): a button whose action waits for the server. From the first press until the action's
/// Future ends it shows a small spinner and ignores more presses, so a press is never lost or sent twice, and
/// nothing on screen says "sent" before the server answered.
///
/// ```dart
/// BusyButton(onPressed: () => app.declineRequest(r), child: Text('Decline'))
/// BusyButton.filled(onPressed: () => app.answerBookingRequest(l, accept: true), icon: Icons.check, child: Text('Accept'))
/// ```
/// [onPressed] may return anything (Future<bool>, Future<void>); errors are left to it (AppState shows them).
/// [busy] forces the spinner (e.g. `app.isBusy('booking:${l.id}')` when another screen started the call).
enum BusyButtonKind { elevated, filled, outlined, text }

class BusyButton extends StatefulWidget {
  final FutureOr<Object?> Function()? onPressed;
  final Widget child;
  final IconData? icon;
  final BusyButtonKind kind;
  final ButtonStyle? style;
  final bool busy;

  const BusyButton({super.key, required this.onPressed, required this.child, this.icon, this.style, this.busy = false})
      : kind = BusyButtonKind.elevated;
  const BusyButton.filled({super.key, required this.onPressed, required this.child, this.icon, this.style, this.busy = false})
      : kind = BusyButtonKind.filled;
  const BusyButton.outlined({super.key, required this.onPressed, required this.child, this.icon, this.style, this.busy = false})
      : kind = BusyButtonKind.outlined;
  const BusyButton.text({super.key, required this.onPressed, required this.child, this.icon, this.style, this.busy = false})
      : kind = BusyButtonKind.text;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _running = false;

  bool get _busy => _running || widget.busy;

  Future<void> _press() async {
    final f = widget.onPressed;
    if (f == null || _busy) return;
    setState(() => _running = true);
    try {
      await f();
    } catch (_) {
      // the action shows its own error
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !_busy;
    final onPressed = enabled ? _press : null;
    final Widget? icon = _busy
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
        : (widget.icon == null ? null : Icon(widget.icon));
    switch (widget.kind) {
      case BusyButtonKind.elevated:
        return icon == null
            ? ElevatedButton(onPressed: onPressed, style: widget.style, child: widget.child)
            : ElevatedButton.icon(onPressed: onPressed, style: widget.style, icon: icon, label: widget.child);
      case BusyButtonKind.filled:
        return icon == null
            ? FilledButton(onPressed: onPressed, style: widget.style, child: widget.child)
            : FilledButton.icon(onPressed: onPressed, style: widget.style, icon: icon, label: widget.child);
      case BusyButtonKind.outlined:
        return icon == null
            ? OutlinedButton(onPressed: onPressed, style: widget.style, child: widget.child)
            : OutlinedButton.icon(onPressed: onPressed, style: widget.style, icon: icon, label: widget.child);
      case BusyButtonKind.text:
        return icon == null
            ? TextButton(onPressed: onPressed, style: widget.style, child: widget.child)
            : TextButton.icon(onPressed: onPressed, style: widget.style, icon: icon, label: widget.child);
    }
  }
}

/// A switch that saves on the server: the thumb shows the saved value only; while [busy] (e.g.
/// `app.isBusy('available')`) a small spinner sits next to it and presses are ignored.
class BusySwitch extends StatelessWidget {
  final bool value;
  final bool busy;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  const BusySwitch({super.key, required this.value, required this.busy, required this.onChanged, this.activeColor});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (busy) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
      Switch(value: value, activeTrackColor: activeColor, onChanged: busy ? null : onChanged),
    ]);
  }
}
