import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../l10n.dart';
import '../../services/platform_caps.dart';
import '../../services/safe_picker.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// Round E2: the tutor's verification documents — ID and certificate (required), CV (optional).
/// They go to the private tutor-docs bucket: only the tutor and the Dars team can open them.
class TutorDocsPanel extends StatefulWidget {
  const TutorDocsPanel({super.key});
  @override
  State<TutorDocsPanel> createState() => _TutorDocsPanelState();
}

class _TutorDocsPanelState extends State<TutorDocsPanel> {
  final Set<String> _busy = {};
  final Set<String> _demo = {};

  /// 1.6: the ID photo was refused with no clear reason. Now: take a photo (camera), choose a photo, or
  /// choose a PDF; the file type is read from its bytes; HEIC / too-big files get a clear way out; a failed
  /// upload shows the real reason in a box the owner can screenshot.
  Future<void> _pick(String kind) async {
    if (SafePicker.busy) return;
    final ar = context.isAr;
    final src = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (Caps.cameraPhoto)
            ListTile(key: const Key('doc-camera'), leading: const Icon(Icons.photo_camera_outlined), title: Text(ar ? 'التقاط صورة' : 'Take a photo'), onTap: () => Navigator.pop(ctx, 'camera')),
          ListTile(key: const Key('doc-gallery'), leading: const Icon(Icons.photo_library_outlined), title: Text(ar ? 'اختيار صورة' : 'Choose a photo'), onTap: () => Navigator.pop(ctx, 'gallery')),
          ListTile(key: const Key('doc-pdf'), leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(ar ? 'اختيار ملف PDF' : 'Choose a PDF'), onTap: () => Navigator.pop(ctx, 'pdf')),
        ]),
      ),
    );
    if (src == null || !mounted) return;
    final app = context.read<AppState>();
    Uint8List? bytes;
    var name = '';
    try {
      if (src == 'pdf') {
        final r = await SafePicker.run(() => FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], withData: true));
        final f = r == null || r.files.isEmpty ? null : r.files.first;
        bytes = f?.bytes;
        name = f?.name ?? '';
      } else {
        // a camera photo is always JPEG; a gallery photo is re-saved as JPEG at most 2200 px
        final f = await SafePicker.run(() => ImagePicker().pickImage(
            source: src == 'camera' ? ImageSource.camera : ImageSource.gallery, maxWidth: 2200, maxHeight: 2200, imageQuality: 85));
        if (f != null) {
          bytes = await f.readAsBytes();
          name = f.name;
        }
      }
    } catch (e) {
      if (mounted) _showProblem(ar ? 'تعذّر فتح الملف: $e' : 'Could not open the file: $e');
      return;
    }
    if (bytes == null || !mounted) return;
    final problem = docProblem(bytes, ar: ar);
    if (problem != null) {
      _showProblem(problem);
      return;
    }
    final mime = sniffMime(bytes);
    setState(() => _busy.add(kind));
    final err = await app.addTutorDocumentWhy(kind, bytes, name.isEmpty ? '$kind.${extForMime(mime)}' : name, mime);
    if (!mounted) return;
    setState(() {
      _busy.remove(kind);
      if (err == null && !app.live) _demo.add(kind);
    });
    if (err != null) _showProblem(err);
  }

  void _showProblem(String text) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('doc-problem'),
        title: Text(context.isAr ? 'لم يُرفع الملف' : 'The file was not uploaded'),
        content: SelectableText(text),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.isAr ? 'حسناً' : 'OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    Widget row(String kind, String title, String hint, IconData icon, bool required) {
      final has = app.live ? app.hasTutorDoc(kind) : _demo.contains(kind);
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ChoiceTile(
          key: Key('doc-$kind'),
          title: has ? '$title ✓' : '$title${required ? ' *' : ''}',
          subtitle: _busy.contains(kind) ? context.tr('uploading') : (has ? context.tr('doc_uploaded') : hint),
          icon: icon,
          color: has ? AppColors.success : AppColors.info,
          selected: has,
          onTap: () {
            if (!_busy.contains(kind)) _pick(kind);
          },
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(context.tr('docs_title'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 4),
      Text(context.tr('docs_private'), style: const TextStyle(color: AppColors.text2, fontSize: 13, height: 1.5)),
      const SizedBox(height: 10),
      row('id', context.tr('doc_id'), context.tr('doc_id_hint'), Icons.badge_outlined, true),
      row('certificate', context.tr('doc_cert'), context.tr('doc_cert_hint'), Icons.workspace_premium_outlined, true),
      row('cv', context.tr('doc_cv'), context.tr('doc_cv_hint'), Icons.description_outlined, false),
    ]);
  }
}

/// Opened from the dashboard when the Dars team asks for changes: fix the documents and send again.
class TutorDocumentsScreen extends StatelessWidget {
  const TutorDocumentsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final ready = !app.live || (app.hasTutorDoc('id') && app.hasTutorDoc('certificate'));
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        title: Text(context.tr('docs_title'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: MaxWidth(
        max: 620,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (app.tutorVerification == 'rejected' && (app.rejectionReason ?? '').isNotEmpty) ...[
            AppCard(
              color: AppColors.dangerSoft,
              borderColor: AppColors.danger,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.danger),
                const SizedBox(width: 10),
                Expanded(child: Text(app.rejectionReason!, style: const TextStyle(height: 1.5))),
              ]),
            ),
            const SizedBox(height: 16),
          ],
          const TutorDocsPanel(),
        ]),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: MaxWidth(
            max: 620,
            child: ElevatedButton(
              key: const Key('docs-resend'),
              onPressed: ready
                  ? () async {
                      if (await app.resubmitTutorApplication() && context.mounted) Navigator.pop(context);
                    }
                  : null,
              child: Text(context.tr('docs_resend')),
            ),
          ),
        ),
      ),
    );
  }
}
