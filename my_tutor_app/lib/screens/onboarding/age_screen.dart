import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/backend.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/age_rules.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// 24 Dec (owner session, build 103): the first step of every new account (student, parent and tutor), before the
/// e-mail or phone step. There is no Skip: the server refuses a new account without an allowed year of birth.
///
/// [onYear] decides what happens with an allowed year:
/// - sign-up: keep it for the sign-up call and open the sign-in screen;
/// - [AgeScreen.pick]: return it to the screen that asked (the e-mail screen switched to "create account");
/// - [AgeScreen.save]: an account made before this step has no year yet: save it, then go on.
class AgeScreen extends StatefulWidget {
  final UserRole role;
  final Future<void> Function(BuildContext context, int year) onYear;
  const AgeScreen({super.key, required this.role, required this.onYear});

  /// Opens the step and returns the chosen year (null when they went back).
  static Future<int?> pick(BuildContext context, UserRole role) => Navigator.push<int>(
        context,
        MaterialPageRoute(builder: (_) => AgeScreen(role: role, onYear: (c, y) async => Navigator.pop(c, y))),
      );

  @override
  State<AgeScreen> createState() => _AgeScreenState();
}

class _AgeScreenState extends State<AgeScreen> {
  int? _year;
  bool _busy = false;

  Future<void> _continue() async {
    final y = _year;
    if (y == null) return;
    final app = context.read<AppState>();
    final no = signUpAgeRefusal(widget.role, y);
    if (no != AgeRefusal.none) {
      app.noteSignUpRefusal(widget.role, no); // count and time only, for Admin → Today
      _refused(no);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.onYear(context, y);
    } catch (e) {
      app.say(Backend.errorText(e), bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refused(AgeRefusal why) => showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(context.tr(why == AgeRefusal.under13 ? 'under13_t' : 'adult_only_t'), style: const TextStyle(fontWeight: FontWeight.w800)),
          content: Text(context.tr(why == AgeRefusal.under13 ? 'under13_b' : 'adult_only_b'), style: const TextStyle(height: 1.6)),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('close')))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      body: SafeArea(
        child: MaxWidth(
          max: 480,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text(context.tr('age_step_t'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(context.tr('age_step_sub'), style: const TextStyle(color: AppColors.text2, fontSize: 15)),
            const SizedBox(height: 24),
            DropdownButtonFormField<int>(
              key: const Key('signup-birth-year'),
              value: _year,
              menuMaxHeight: 360,
              decoration: InputDecoration(hintText: context.tr('birth_year'), prefixIcon: const Icon(Icons.cake_outlined)),
              items: [for (final y in signUpYears()) DropdownMenuItem(value: y, child: Text('$y'))],
              onChanged: (v) => setState(() => _year = v),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              key: const Key('age-continue'),
              onPressed: _year != null && !_busy ? _continue : null,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(context.tr('next')),
            ),
          ]),
        ),
      ),
    );
  }
}
