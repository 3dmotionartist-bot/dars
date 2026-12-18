import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryMouseButton;
import 'package:flutter/material.dart';

import '../../l10n.dart';
import '../../services/desktop_rules.dart' show actOnPointerDown;
import '../../services/platform_caps.dart';
import '../../theme.dart';

/// Full-screen "incoming call" page (shown while the phone rings).
class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({
    super.key,
    required this.name,
    required this.video,
    required this.onAccept,
    required this.onDecline,
    this.onTimeout,
  });

  final String name;
  final bool video;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback? onTimeout;

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  Timer? _timeout;
  bool _done = false;

  /// Build 83: which button was pressed ('answer' / 'decline'), shown busy at once until the screen closes.
  String _pressed = '';

  @override
  void initState() {
    super.initState();
    _timeout = Timer(const Duration(seconds: 45), () => _finish(widget.onTimeout ?? widget.onDecline));
  }

  void _finish(VoidCallback action, {String pressed = ''}) {
    debugPrint('[dars-ring] incoming-call screen: button / timeout (done=$_done)');
    if (_done) return;
    _done = true;
    _timeout?.cancel();
    if (pressed.isNotEmpty && mounted) setState(() => _pressed = pressed);
    action();
    // Batch 3-fix2 (test 1b: «رد» did nothing): whatever the app did with the tap, this screen never stays
    // on top after it — a ringing screen the app had lost track of used to keep showing with dead buttons.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final r = ModalRoute.of(context);
      if (r != null && r.isActive) Navigator.of(context).removeRoute(r);
    });
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty ? 'د' : widget.name.trim().characters.first;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(widget.onDecline);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1220),
        body: SafeArea(
          // Batch 2 (11.3): in the Windows app's small corner window the page is a compact card.
          child: LayoutBuilder(builder: (context, box) => box.maxHeight < 420 ? _compact(context, initial) : Column(
            children: [
              const Spacer(flex: 2),
              AnimatedBuilder(
                animation: _pulse,
                builder: (_, child) => Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(44),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withOpacity(0.5 * (1 - _pulse.value)),
                        blurRadius: 0,
                        spreadRadius: 34 * _pulse.value,
                      ),
                    ],
                  ),
                  child: child,
                ),
                child: Container(
                  width: 120,
                  height: 120,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(44),
                    gradient: const LinearGradient(colors: [Color(0xFF13B39E), AppColors.primary]),
                  ),
                  child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 50, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(height: 28),
              Text(widget.name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(widget.video ? Icons.videocam_rounded : Icons.call_rounded, color: const Color(0xFF9FB0C8), size: 20),
                  const SizedBox(width: 6),
                  Text(context.tr(widget.video ? 'incoming_video' : 'incoming_voice'), style: const TextStyle(color: Color(0xFF9FB0C8), fontSize: 17)),
                ],
              ),
              const Spacer(flex: 3),
              Padding(
                padding: const EdgeInsets.fromLTRB(40, 0, 40, 40),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RoundButton(
                      key: const Key('call-decline'),
                      color: AppColors.danger,
                      icon: Icons.call_end_rounded,
                      label: context.tr('decline'),
                      busy: _pressed == 'decline',
                      onTap: () => _finish(widget.onDecline, pressed: 'decline'),
                    ),
                    _RoundButton(
                      key: const Key('call-answer'),
                      color: AppColors.success,
                      icon: widget.video ? Icons.videocam_rounded : Icons.call_rounded,
                      label: context.tr('answer'),
                      busy: _pressed == 'answer',
                      onTap: () => _finish(widget.onAccept, pressed: 'answer'),
                    ),
                  ],
                ),
              ),
            ],
          )),
        ),
      ),
    );
  }

  Widget _compact(BuildContext context, String initial) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Row(children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(colors: [Color(0xFF13B39E), AppColors.primary]),
                ),
                child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(widget.video ? Icons.videocam_rounded : Icons.call_rounded, color: const Color(0xFF9FB0C8), size: 16),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(context.tr(widget.video ? 'incoming_video' : 'incoming_voice'),
                          overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF9FB0C8), fontSize: 14)),
                    ),
                  ]),
                ]),
              ),
            ]),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _RoundButton(
                  key: const Key('call-decline'),
                  color: AppColors.danger,
                  icon: Icons.call_end_rounded,
                  label: context.tr('decline'),
                  size: 58,
                  busy: _pressed == 'decline',
                  onTap: () => _finish(widget.onDecline, pressed: 'decline'),
                ),
                _RoundButton(
                  key: const Key('call-answer'),
                  color: AppColors.success,
                  icon: widget.video ? Icons.videocam_rounded : Icons.call_rounded,
                  label: context.tr('answer'),
                  size: 58,
                  busy: _pressed == 'answer',
                  onTap: () => _finish(widget.onAccept, pressed: 'answer'),
                ),
              ],
            ),
          ],
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({super.key, required this.color, required this.icon, required this.label, required this.onTap, this.size = 74, this.busy = false});
  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double size;
  final bool busy;

  // Batch 3-fix2: the whole button with its label answers a tap (a bigger target than the circle alone).
  // Build 83 (Windows corner window: the first press of Answer did nothing): on the computer the button acts on
  // the press itself (a raw pointer-down, outside the gesture arena), so a release lost while the window
  // became active can't swallow it; the tap still works as before. The screen acts only once (_finish).
  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: color,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onTap,
                child: SizedBox(
                  width: size,
                  height: size,
                  child: busy
                      ? Padding(padding: EdgeInsets.all(size * 0.3), child: const CircularProgressIndicator(color: Colors.white, strokeWidth: 3))
                      : Icon(icon, color: Colors.white, size: size * 0.46),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ],
        ));
    if (!actOnPointerDown(desktop: Caps.desktop)) return button;
    return Listener(behavior: HitTestBehavior.opaque, onPointerDown: (e) {
      if (e.buttons == 0 || e.buttons == kPrimaryMouseButton) onTap();
    }, child: button);
  }
}
