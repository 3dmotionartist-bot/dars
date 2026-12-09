import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n.dart';
import '../../services/password_rules.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/password_field.dart';

/// Batch 3 (3.2): "Forgot password?" — the reset link is sent by email and opens the web app.
class ForgotPasswordScreen extends StatefulWidget {
  final String email;
  const ForgotPasswordScreen({super.key, this.email = ''});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    final ok = await context.read<AppState>().sendPasswordReset(_email.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final valid = _email.text.contains('@') && _email.text.contains('.');
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      body: SafeArea(
        child: MaxWidth(
          max: 480,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text(context.tr('pw_forgot_t'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(context.tr('pw_forgot_b'), style: const TextStyle(color: AppColors.text2, fontSize: 15, height: 1.5)),
            const SizedBox(height: 24),
            if (_sent)
              AppCard(
                key: const Key('pw-reset-sent'),
                color: AppColors.successSoft,
                borderColor: AppColors.successSoft,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.mark_email_read_outlined, color: AppColors.success),
                  const SizedBox(width: 10),
                  Expanded(child: Text(context.tr('pw_reset_sent'), style: const TextStyle(height: 1.5))),
                ]),
              )
            else ...[
              TextField(
                key: const Key('pw-reset-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(hintText: context.tr('email'), prefixIcon: const Icon(Icons.mail_outline_rounded)),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => valid && !_busy ? _send() : null,
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                key: const Key('pw-reset-send'),
                onPressed: valid && !_busy ? _send : null,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Text(context.tr('pw_send_link')),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// The new password, twice (after the reset link, and in Account → Change password).
class _NewPasswordFields extends StatelessWidget {
  final TextEditingController first;
  final TextEditingController again;
  final VoidCallback onChanged;
  const _NewPasswordFields({required this.first, required this.again, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final problem = newPasswordProblem(first.text, again.text);
    return Column(children: [
      PasswordField(
        fieldKey: const Key('pw-new'),
        controller: first,
        hint: context.tr('pw_new'),
        autofillHints: const [AutofillHints.newPassword],
        onChanged: (_) => onChanged(),
      ),
      const SizedBox(height: 10),
      PasswordField(
        fieldKey: const Key('pw-again'),
        controller: again,
        hint: context.tr('pw_again'),
        autofillHints: const [AutofillHints.newPassword],
        onChanged: (_) => onChanged(),
        errorText: again.text.isNotEmpty && problem == 'pw_not_same' ? context.tr('pw_not_same') : null,
      ),
      const SizedBox(height: 6),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(context.tr('pw_rule'),
            style: TextStyle(color: first.text.isNotEmpty && problem == 'pw_too_short' ? AppColors.danger : AppColors.text3, fontSize: 13)),
      ),
    ]);
  }
}

/// Opened from the reset link (web app): choose the new password; you stay signed in.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key});
  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _p1.dispose();
    _p2.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final app = context.read<AppState>();
    setState(() => _busy = true);
    final ok = await app.setNewPassword(_p1.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      app.say(context.tr('pw_saved'));
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ok = newPasswordProblem(_p1.text, _p2.text).isEmpty;
    return Scaffold(
      key: const Key('new-password-screen'),
      backgroundColor: Colors.white,
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      body: SafeArea(
        child: MaxWidth(
          max: 480,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text(context.tr('pw_new_t'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 20),
            _NewPasswordFields(first: _p1, again: _p2, onChanged: () => setState(() {})),
            const SizedBox(height: 20),
            ElevatedButton(
              key: const Key('pw-save'),
              onPressed: ok && !_busy ? _save : null,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(context.tr('save')),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Account → Change password. Phone-only accounts add an email first.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  final _email = TextEditingController();
  bool _busy = false;
  bool _emailSent = false;

  @override
  void dispose() {
    _current.dispose();
    _p1.dispose();
    _p2.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    final app = context.read<AppState>();
    setState(() => _busy = true);
    final ok = await app.changePassword(_current.text, _p1.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      app.say(context.tr('pw_changed'));
      Navigator.pop(context);
    }
  }

  Future<void> _addEmail() async {
    setState(() => _busy = true);
    final ok = await context.read<AppState>().addEmail(_email.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _emailSent = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final email = app.accountEmail;
    final phoneOnly = needsEmailForPassword(email);
    final ok = _current.text.length >= minSignInPassword && newPasswordProblem(_p1.text, _p2.text).isEmpty;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text(context.tr('pw_change_t'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: MaxWidth(
        max: 480,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (phoneOnly) ...[
            AppCard(
              key: const Key('pw-add-email-first'),
              color: AppColors.accentSoft,
              borderColor: AppColors.accentSoft,
              child: Text(context.tr('pw_add_email_first'), style: const TextStyle(height: 1.5)),
            ),
            const SizedBox(height: 16),
            if (_emailSent)
              Text(context.tr('pw_email_confirm_sent'), key: const Key('pw-email-sent'), style: const TextStyle(color: AppColors.success, height: 1.5))
            else ...[
              TextField(
                key: const Key('pw-add-email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(hintText: context.tr('email'), prefixIcon: const Icon(Icons.mail_outline_rounded)),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _email.text.contains('@') && !_busy ? _addEmail : null,
                child: Text(context.tr('pw_add_email')),
              ),
            ],
          ] else ...[
            Text(email ?? '', textDirection: TextDirection.ltr, style: const TextStyle(color: AppColors.text2)),
            const SizedBox(height: 12),
            PasswordField(
              fieldKey: const Key('pw-current'),
              controller: _current,
              hint: context.tr('pw_current'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            _NewPasswordFields(first: _p1, again: _p2, onChanged: () => setState(() {})),
            const SizedBox(height: 10),
            Text(context.tr('pw_other_devices'), style: const TextStyle(color: AppColors.text3, fontSize: 13)),
            const SizedBox(height: 20),
            ElevatedButton(
              key: const Key('pw-change'),
              onPressed: ok && !_busy ? _change : null,
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(context.tr('pw_change_t')),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ForgotPasswordScreen(email: email ?? ''))),
              child: Text(context.tr('pw_forgot_q')),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Batch 3 (3.3): Edit profile → year of birth. Under 18 → 18+ waits for the parent (or Dars).
class BirthYearCard extends StatelessWidget {
  const BirthYearCard({super.key});

  Future<void> _change(BuildContext context, AppState app) async {
    final now = DateTime.now().year;
    final chosen = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(context.tr('birth_year')),
        children: [
          SizedBox(
            width: 280,
            height: 320,
            child: YearPicker(
              firstDate: DateTime(now - 90),
              lastDate: DateTime(now - 13),
              selectedDate: DateTime(app.birthYear ?? now - 18),
              onChanged: (d) => Navigator.pop(c, d.year),
            ),
          ),
        ],
      ),
    );
    if (chosen == null || chosen == app.birthYear || !context.mounted) return;
    final r = await app.changeBirthYear(chosen);
    if (!context.mounted || r == null) return;
    app.say(context.tr(r == 'saved' ? 'age_saved' : (r == 'parent' ? 'age_wait_parent' : 'age_wait_admin')));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final waiting = app.myAgeChange;
    return AppCard(
      key: const Key('birth-year-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.cake_outlined, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(context.tr('birth_year'), style: const TextStyle(fontWeight: FontWeight.w800))),
          Text(app.birthYear?.toString() ?? '—', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(width: 6),
          TextButton(
            key: const Key('birth-year-change'),
            onPressed: waiting == null ? () => _change(context, app) : null,
            child: Text(context.tr('change')),
          ),
        ]),
        if (waiting != null) ...[
          const SizedBox(height: 6),
          Text(
            context.tr(waiting['approver'] == 'parent' ? 'age_waiting_parent' : 'age_waiting_admin').replaceAll('{y}', '${waiting['new_year']}'),
            key: const Key('birth-year-waiting'),
            style: const TextStyle(color: AppColors.text2, height: 1.5),
          ),
          TextButton(onPressed: app.cancelAgeChange, child: Text(context.tr('age_cancel'))),
        ] else
          Text(context.tr('age_rule'), style: const TextStyle(color: AppColors.text3, fontSize: 12.5, height: 1.5)),
      ]),
    );
  }
}

/// Batch 3 (3.3): parents approve or refuse their linked child's year-of-birth change.
class AgeApprovalsSheet extends StatelessWidget {
  const AgeApprovalsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('age_approvals'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (app.ageApprovals.isEmpty) Text(context.tr('age_none'), style: const TextStyle(color: AppColors.text2)),
          for (final r in app.ageApprovals)
            AppCard(
              key: Key('age-approval-${r['id']}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  context
                      .tr('age_ask')
                      .replaceAll('{name}', app.childName('${r['user_id']}'))
                      .replaceAll('{old}', '${r['old_year']}')
                      .replaceAll('{new}', '${r['new_year']}'),
                  style: const TextStyle(height: 1.5),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => app.decideAgeChange((r['id'] as num).toInt(), false),
                      child: Text(context.tr('age_refuse')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => app.decideAgeChange((r['id'] as num).toInt(), true),
                      child: Text(context.tr('age_approve')),
                    ),
                  ),
                ]),
              ]),
            ),
        ]),
      ),
    );
  }
}
