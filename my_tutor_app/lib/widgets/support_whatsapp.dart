import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Build 107 (8): the support buttons open WhatsApp on the number set in Admin → Settings. With no number set
/// (or the old placeholder +963 000 000 000) they say so instead of showing a fake number.
Future<void> openSupportWhatsApp(BuildContext context) async {
  final digits = context.read<AppState>().supportWhatsApp;
  final ar = context.isAr;
  if (digits.isEmpty) {
    toast(context, ar ? 'رقم الدعم غير متاح بعد. استخدم «الإبلاغ عن مشكلة» في حسابك.' : 'The support number is not set yet. Use Report a problem in your account.',
        icon: Icons.info_outline_rounded);
    return;
  }
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse('https://wa.me/$digits'), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) toast(context, '+$digits', icon: Icons.chat_rounded);
}
