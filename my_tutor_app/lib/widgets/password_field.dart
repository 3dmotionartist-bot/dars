import 'package:flutter/material.dart';

/// Batch 3 (3.1): a password box with the show / hide eye. Hidden by default; the eye sits on the end side
/// (left in Arabic, right in English); the text itself is always left-to-right.
class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String> autofillHints;
  final String? errorText;
  final Key? fieldKey;

  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
    this.autofillHints = const [AutofillHints.password],
    this.errorText,
    this.fieldKey,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final ar = Directionality.of(context) == TextDirection.rtl;
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      obscureText: !_show,
      enableSuggestions: false,
      autocorrect: false,
      textDirection: TextDirection.ltr,
      autofillHints: widget.autofillHints,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        hintText: widget.hint,
        errorText: widget.errorText,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        suffixIcon: IconButton(
          key: const Key('pw-eye'),
          tooltip: _show ? (ar ? 'إخفاء كلمة المرور' : 'Hide password') : (ar ? 'إظهار كلمة المرور' : 'Show password'),
          icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: () => setState(() => _show = !_show),
        ),
      ),
    );
  }
}
