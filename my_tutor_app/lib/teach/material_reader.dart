import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../theme.dart';
import '../widgets/common.dart' show toast;

/// Session 2 (P.4): a material's PDF is read inside Dars. On the tablet the link went to the phone's browser,
/// whose broken web view closed, and the student landed on the home screen with no message.
bool isPdfFile(String path, String name) {
  bool pdf(String s) => s.toLowerCase().split('?').first.endsWith('.pdf');
  return pdf(name) || pdf(path);
}

/// Shows the PDF at [url] (a one-hour link) with Dars' own reader. A file that does not open says so.
class MaterialReaderScreen extends StatelessWidget {
  const MaterialReaderScreen({super.key, required this.title, required this.url});
  final String title;
  final String url;

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Scaffold(
      key: const Key('material-reader'),
      appBar: AppBar(title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: PdfViewer.uri(
        Uri.parse(url),
        params: PdfViewerParams(
          loadingBannerBuilder: (c, got, total) => Center(
            child: CircularProgressIndicator(value: total == null || total == 0 ? null : got / total),
          ),
          errorBannerBuilder: (c, error, stack, ref) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.error_outline_rounded, size: 40, color: AppColors.danger),
                const SizedBox(height: 10),
                Text(
                  ar ? 'تعذّر فتح هذا الملف. تأكّد من اتصالك بالإنترنت ثم حاول مجدداً.' : 'This file could not open. Check your internet, then try again.',
                  key: const Key('material-reader-error'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(ar ? 'رجوع' : 'Back')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a stored file's link: a PDF in [MaterialReaderScreen] (not on the web, where the browser shows it),
/// anything else in the phone's own app. Says so when it could not open.
Future<void> openFileLink(BuildContext context, String url, {required bool pdf, String title = ''}) async {
  final ar = context.isAr;
  try {
    if (url.isEmpty) throw Exception('no link');
    if (pdf && !kIsWeb) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MaterialReaderScreen(title: title.isEmpty ? 'PDF' : title, url: url)));
    } else if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank')) {
      throw Exception('no app');
    }
  } catch (_) {
    if (context.mounted) {
      toast(context, ar ? 'تعذّر فتح الملف. حاول مجدداً بعد قليل.' : 'Could not open the file. Try again in a moment.', icon: Icons.error_outline);
    }
  }
}
