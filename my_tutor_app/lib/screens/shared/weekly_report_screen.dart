import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/backend.dart';
import '../../l10n.dart';
import '../../services/invite_rules.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// Feature 5 (20 Dec 2026): the parent's weekly reports (made every Friday 18:00 Damascus), newest first.
class WeeklyReportsScreen extends StatefulWidget {
  const WeeklyReportsScreen({super.key});
  @override
  State<WeeklyReportsScreen> createState() => _WeeklyReportsScreenState();
}

class _WeeklyReportsScreenState extends State<WeeklyReportsScreen> {
  late Future<List<Map<String, dynamic>>> _list;

  @override
  void initState() {
    super.initState();
    _list = context.read<AppState>().weeklyReports();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'التقارير الأسبوعية' : 'Weekly reports', style: const TextStyle(fontWeight: FontWeight.w800))),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _list,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return EmptyState(
              icon: Icons.cloud_off_rounded,
              title: loadFailedTitle(ar),
              body: Backend.errorText(snap.error!),
              action: TextButton(
                onPressed: () => setState(() => _list = context.read<AppState>().weeklyReports()),
                child: Text(loadRetryText(ar)),
              ),
            );
          }
          final rows = snap.data ?? const [];
          if (rows.isEmpty) {
            return EmptyState(
              key: const Key('weekly-reports-empty'),
              icon: Icons.summarize_outlined,
              title: ar ? 'لا تقارير بعد' : 'No reports yet',
              body: ar
                  ? 'يصلك تقرير كل جمعة الساعة 6 مساءً بتوقيت دمشق، عن دروس أولادك وواجباتهم.'
                  : 'A report comes every Friday at 6 PM Damascus time, about your children\'s lessons and homework.',
            );
          }
          return MaxWidth(
            max: 720,
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final r = rows[i];
                final names = [for (final n in (r['children'] as List? ?? const [])) '$n'].join(ar ? '، ' : ', ');
                final day = DateTime.tryParse('${r['week_end'] ?? ''}');
                return AppCard(
                  key: Key('weekly-report-${r['id']}'),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => WeeklyReportScreen(reportId: '${r['id']}')));
                    if (mounted) setState(() => _list = context.read<AppState>().weeklyReports());
                  },
                  child: Row(children: [
                    Icon(Icons.summarize_outlined, color: r['read'] == true ? AppColors.text3 : AppColors.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(day == null ? '—' : (ar ? 'أسبوع ${day.day}/${day.month}/${day.year}' : 'Week of ${day.day}/${day.month}/${day.year}'),
                            style: TextStyle(fontWeight: r['read'] == true ? FontWeight.w600 : FontWeight.w800)),
                        if (names.isNotEmpty) Text(names, style: const TextStyle(color: AppColors.text2)),
                      ]),
                    ),
                    if (r['read'] != true) Pill(ar ? 'جديد' : 'New', bg: AppColors.primarySoft, fg: AppColors.primary),
                  ]),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// One report: per child, the last 7 days (attendance, tutor's summary), the next 7 days and homework.
class WeeklyReportScreen extends StatefulWidget {
  final String reportId;
  const WeeklyReportScreen({super.key, required this.reportId});
  @override
  State<WeeklyReportScreen> createState() => _WeeklyReportScreenState();
}

class _WeeklyReportScreenState extends State<WeeklyReportScreen> {
  late Future<Map<String, dynamic>> _report;

  @override
  void initState() {
    super.initState();
    _report = context.read<AppState>().weeklyReport(widget.reportId);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    return Scaffold(
      appBar: AppBar(title: Text(ar ? 'التقرير الأسبوعي' : 'Weekly report', style: const TextStyle(fontWeight: FontWeight.w800))),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _report,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snap.hasError) {
            return EmptyState(icon: Icons.cloud_off_rounded, title: loadFailedTitle(ar), body: Backend.errorText(snap.error!));
          }
          final kids = reportChildren(snap.data ?? const {});
          if (kids.isEmpty) {
            return EmptyState(icon: Icons.summarize_outlined, title: ar ? 'لا شيء هذا الأسبوع' : 'Nothing this week', body: '');
          }
          return MaxWidth(
            max: 720,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              for (final k in kids) ...[ReportChildCard(child: k), const SizedBox(height: 14)],
            ]),
          );
        },
      ),
    );
  }
}

class ReportChildCard extends StatelessWidget {
  final Map<String, dynamic> child;
  const ReportChildCard({super.key, required this.child});

  String _subject(BuildContext c, Map<String, dynamic> l) => '${(c.isAr ? l['subject_ar'] : l['subject_en']) ?? ''}';

  String _when(BuildContext c, Map<String, dynamic> l) {
    final d = DateTime.tryParse('${l['starts_at'] ?? ''}')?.toLocal();
    return d == null ? '' : '${dayOf(c, d)} · ${timeOf(c, d)}';
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.isAr;
    final past = reportList(child, 'past');
    final next = reportList(child, 'next');
    final hw = reportList(child, 'homework');
    Widget head(String t) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.text2)),
        );
    return AppCard(
      key: Key('report-child-${child['name']}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${child['name'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
          Pill(attendanceSummary(child, ar: ar), bg: AppColors.primarySoft, fg: AppColors.primary),
        ]),
        head(ar ? 'آخر 7 أيام' : 'Last 7 days'),
        if (past.isEmpty) Text(ar ? 'لا دروس' : 'No lessons', style: const TextStyle(color: AppColors.text3)),
        for (final l in past)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${_subject(context, l)} · ${_when(context, l)}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Text(attendanceText(l, ar: ar),
                    style: TextStyle(color: l['attended'] == true ? AppColors.success : AppColors.danger, fontWeight: FontWeight.w700)),
              ]),
              if ('${l['tutor'] ?? ''}'.isNotEmpty) Text('${ar ? 'المعلّم' : 'Tutor'}: ${l['tutor']}', style: const TextStyle(color: AppColors.text3)),
              if ('${l['summary'] ?? ''}'.isNotEmpty)
                Text('${ar ? 'ملخص المعلّم' : 'Tutor\'s summary'}: ${l['summary']}', style: const TextStyle(color: AppColors.text2, height: 1.5)),
            ]),
          ),
        head(ar ? 'الأيام السبعة القادمة' : 'Next 7 days'),
        if (next.isEmpty) Text(ar ? 'لا دروس محجوزة' : 'No lessons booked', style: const TextStyle(color: AppColors.text3)),
        for (final l in next)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('${_subject(context, l)} · ${_when(context, l)}${'${l['tutor'] ?? ''}'.isEmpty ? '' : ' · ${l['tutor']}'}'),
          ),
        head(ar ? 'الواجبات' : 'Homework'),
        if (hw.isEmpty) Text(ar ? 'لا واجبات هذا الأسبوع' : 'No homework this week', style: const TextStyle(color: AppColors.text3)),
        for (final h in hw)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Text('${h['title'] ?? ''}')),
              Text(homeworkStatusText('${h['status'] ?? ''}', ar: ar),
                  style: TextStyle(color: h['status'] == 'late' ? AppColors.danger : AppColors.text2, fontWeight: FontWeight.w600)),
            ]),
          ),
      ]),
    );
  }
}
