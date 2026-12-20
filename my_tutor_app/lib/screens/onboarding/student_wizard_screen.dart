import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/backend.dart';
import '../../data/mock_data.dart';
import '../../data/models.dart';
import '../../l10n.dart';
import '../../services/invite_rules.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// First-install wizard: study level → curriculum → subjects of interest.
class StudentWizardScreen extends StatefulWidget {
  final UserRole role;
  final String phone;
  const StudentWizardScreen({super.key, required this.role, required this.phone});
  @override
  State<StudentWizardScreen> createState() => _StudentWizardScreenState();
}

class _StudentWizardScreenState extends State<StudentWizardScreen> {
  int _step = 0;
  String _level = 'high';
  String _curriculum = MockData.curricula.first.id;
  final Set<String> _subjects = {};
  final _name = TextEditingController();
  final _invite = TextEditingController(); // Feature 4 (20 Dec): a friend's invite code (optional)
  bool _inviteUsed = false;
  int? _birthYear; // Round E3: students only (parents are adults)
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().loadInvite(); // is the invite code switched on?
  }

  @override
  void dispose() {
    _name.dispose();
    _invite.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    final app = context.read<AppState>();
    if (app.live && _name.text.trim().isEmpty) {
      setState(() => _step = 0);
      app.say(context.tr('name_required'), bad: true);
      return;
    }
    final student = widget.role == UserRole.student;
    if (app.live && student && _birthYear == null && app.birthYear == null) {
      setState(() => _step = 0);
      app.say(context.tr('birth_year_required'), bad: true);
      return;
    }
    if (student && _birthYear != null && DateTime.now().year - _birthYear! <= 12) {
      setState(() => _step = 0);
      _under13();
      return;
    }
    // Feature 4 (20 Dec): the friend's invite code, once, before the profile is saved.
    final code = _invite.text.trim();
    if (code.isNotEmpty && !_inviteUsed) {
      if (!looksLikeInviteCode(code)) {
        setState(() => _step = 0);
        app.say(context.isAr ? 'رمز الدعوة 6 أحرف وأرقام' : 'An invite code has 6 letters and digits', bad: true);
        return;
      }
      setState(() => _saving = true);
      final r = await app.redeemInviteCode(code);
      if (!mounted) return;
      if (r == null) {
        setState(() {
          _saving = false;
          _step = 0;
        });
        return;
      }
      _inviteUsed = true;
      app.say(redeemResultText(r, ar: context.isAr), bad: r['discount'] != true);
    }
    setState(() => _saving = true);
    try {
      await app.setProfile(fullName: _name.text, level: _level, curriculum: _curriculum, subjects: _subjects.isEmpty ? {'math'} : _subjects,
          birthYear: student ? _birthYear : null);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      app.say(Backend.errorText(e), bad: true);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    app.login(asRole: widget.role, phoneNumber: widget.phone);
  }

  void _under13() => showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(context.tr('under13_t'), style: const TextStyle(fontWeight: FontWeight.w800)),
          content: Text(context.tr('under13_b'), style: const TextStyle(height: 1.6)),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.tr('close')))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final titles = [context.tr('wiz_level'), context.tr('wiz_curriculum'), context.tr('wiz_interests')];
    final subs = [context.tr('wiz_level_sub'), context.tr('wiz_curriculum_sub'), context.tr('wiz_interests_sub')];

    Widget body;
    if (_step == 0) {
      body = Column(children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: context.tr(widget.role == UserRole.parent ? 'parent_name' : 'your_name'), prefixIcon: const Icon(Icons.person_outline)),
        ),
        if (widget.role == UserRole.student) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: const Key('birth-year'),
            value: _birthYear,
            decoration: InputDecoration(hintText: context.tr('birth_year'), prefixIcon: const Icon(Icons.cake_outlined)),
            items: [
              for (var y = DateTime.now().year - 5; y >= DateTime.now().year - 70; y--) DropdownMenuItem(value: y, child: Text('$y')),
            ],
            onChanged: (v) {
              setState(() => _birthYear = v);
              if (v != null && DateTime.now().year - v <= 12) _under13();
            },
          ),
        ],
        if (context.watch<AppState>().inviteOn) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('invite-code-field'),
            controller: _invite,
            enabled: !_inviteUsed,
            textCapitalization: TextCapitalization.characters,
            maxLength: 8,
            decoration: InputDecoration(
              counterText: '',
              hintText: context.isAr ? 'رمز دعوة من صديق (اختياري)' : 'Invite code from a friend (optional)',
              prefixIcon: const Icon(Icons.redeem_rounded),
            ),
          ),
        ],
        const SizedBox(height: 14),
        for (final l in MockData.levels)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ChoiceTile(title: l.name.of(context), icon: l.icon, selected: _level == l.id, onTap: () => setState(() => _level = l.id)),
          ),
      ]);
    } else if (_step == 1) {
      body = Column(children: [
        for (final c in MockData.curricula)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ChoiceTile(title: c.name.of(context), icon: Icons.menu_book_outlined, selected: _curriculum == c.id, onTap: () => setState(() => _curriculum = c.id)),
          ),
      ]);
    } else {
      body = GridView.count(
        crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.95,
        children: [
          for (final s in MockData.subjectsWith(_subjects))
            InkWell(
              onTap: () => setState(() => _subjects.contains(s.id) ? _subjects.remove(s.id) : _subjects.add(s.id)),
              borderRadius: BorderRadius.circular(18),
              child: Container(
                decoration: BoxDecoration(
                  color: _subjects.contains(s.id) ? AppColors.primarySoft : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _subjects.contains(s.id) ? AppColors.primary : AppColors.line, width: _subjects.contains(s.id) ? 1.6 : 1),
                ),
                padding: const EdgeInsets.all(8),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(s.icon, color: s.color, size: 32),
                  const SizedBox(height: 6),
                  Text(s.name.of(context), textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3)),
                ]),
              ),
            ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        leading: _step > 0 ? IconButton(icon: const BackButtonIcon(), onPressed: () => setState(() => _step--)) : null,
        actions: [TextButton(onPressed: _saving ? null : _finish, child: Text(context.tr('skip')))],
      ),
      body: SafeArea(
        child: MaxWidth(
          max: 560,
          child: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), children: [
                StepDots(count: 3, index: _step),
                const SizedBox(height: 22),
                Text(titles[_step], style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(subs[_step], style: const TextStyle(color: AppColors.text2)),
                const SizedBox(height: 20),
                body,
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saving
                      ? null
                      : () {
                          if (_step < 2) {
                            setState(() => _step++);
                          } else {
                            _finish();
                          }
                        },
                  child: Text(_step < 2 ? context.tr('next') : context.tr('finish')),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
