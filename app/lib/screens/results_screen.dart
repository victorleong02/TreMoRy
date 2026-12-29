import 'package:flutter/material.dart';

import '../ai/ai_summary_card.dart';
import '../ai/summary_prompt.dart';
import '../data/history_repository.dart';
import '../models/phase_result.dart';
import '../models/test_kind.dart';
import '../utils/format.dart';
import '../data/csv_share.dart';
import '../utils/csv_export.dart';
import '../data/pdf_share.dart';
import '../utils/pdf_report.dart';
import '../widgets/save_session_dialog.dart';


/// Test results. If [history] is given (fresh test), a Save button is shown;
/// when opened from the History tab it is left out.
class ResultsScreen extends StatefulWidget {
  final List<PhaseResult> phases;
  final DateTime testedAt;
  final String label;
  final HistoryRepository? history;

  const ResultsScreen({
    super.key,
    required this.phases,
    required this.testedAt,
    this.label = '',
    this.history,
  });

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  bool _saved = false;
  late String _label = widget.label;
  late final TestKind _kind = TestKind.of(widget.phases);
  // Used in the CSV and PDF file names
  String get _fileKind => _kind == TestKind.cup ? 'cup_test' : 'test';

  PhaseResult? _get(TestPhase phase) {
    for (final p in widget.phases) {
      if (p.phase == phase) return p;
    }
    return null;
  }

  Future<void> _save() async {
    final label = await showSaveSessionDialog(
      context,
      title: 'Save test results?',
      cancelText: 'Cancel',
    );
    if (label == null || !mounted) return;
    await widget.history!.saveTest(
      startedAt: widget.testedAt,
      endedAt: DateTime.now(),
      label: label,
      phases: widget.phases,
    );
    if (!mounted) return;
    setState(() {
      _saved = true;
      _label = label;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Test saved to History')));
  }

    Future<void> _export() async {
    try {
      await shareCsv(
        fileName: csvFileName(label: _label, startedAt: widget.testedAt, kind: _fileKind),
        content: testCsv(testedAt: widget.testedAt, label: _label, phases: widget.phases),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

    Future<void> _exportPdf() async {
    try {
      final bytes = await testReportPdf(
        testedAt: widget.testedAt,
        label: _label,
        phases: widget.phases,
      );
      final name = csvFileName(label: _label, startedAt: widget.testedAt, kind: _fileKind)
          .replaceAll(RegExp(r'\.csv$'), '.pdf');
      await sharePdf(fileName: name, bytes: bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('PDF export failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cols = _kind.phases.map(_get).toList();
    final base = cols.first; // rest or empty hand

    String fmt(double? v, int decimals) => v == null ? '--' : v.toStringAsFixed(decimals);
    String ratio(PhaseResult? p) => (p == null || base == null || base.rmsAccMg <= 0)
        ? '--'
        : '${(p.rmsAccMg / base.rmsAccMg).toStringAsFixed(1)} x ${_kind.baseline}';

    return Scaffold(
      appBar: AppBar(title: const Text('Test results')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_kind.title, style: theme.textTheme.titleLarge),
          Text(formatDateTime(widget.testedAt) +
              (_label.isEmpty ? '' : '   Volunteer $_label')),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Table(
                columnWidths: const {0: FlexColumnWidth(1.05)},
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  _row(theme, ['', ..._kind.phases.map((p) => p.label)], header: true),
                  _row(theme, [
                    'Frequency (Hz)',
                    ...cols.map((c) => (c == null || !c.hasTremorAmplitude)
                        ? '--'
                        : c.meanFreqHz.toStringAsFixed(2)),
                  ]),
                  _row(theme, ['Amplitude (mg = milli-g)', ...cols.map((c) => fmt(c?.rmsAccMg, 1))]),
                  _row(theme, ['Peak power', ...cols.map((c) => fmt(c?.peakPower, 1))]),
                  _row(theme, ['Stability (%)', ...cols.map((c) => fmt(c?.stabilityPct, 1))]),
                  _row(theme, ['Analysed (s)', ...cols.map((c) => fmt(c?.validS, 1))]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Compared with ${_kind.baseline}', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  for (var i = 1; i < cols.length; i++)
                    Text('${_kind.phases[i].label} amplitude: ${ratio(cols[i])}'),
                  const SizedBox(height: 8),
                  Text('Stability: a lower % means a steadier tremor amplitude during the hold.',
                      style: theme.textTheme.labelSmall),                     
                        const SizedBox(height: 4),
                  Text(mgNote, style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          AiSummaryCard(
            prompt: SummaryPromptBuilder.test(widget.phases),
          ),

          const SizedBox(height: 12),
          Text(
            'Monitoring prototype, not a diagnostic device. ${_kind.note}',
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: 20),
          if (widget.history != null) ...[
            FilledButton.icon(
              onPressed: _saved ? null : _save,
              icon: Icon(_saved ? Icons.check : Icons.save),
              label: Text(_saved ? 'Saved' : 'Save to history'),
            ),
            const SizedBox(height: 8),
          ],
                    OutlinedButton.icon(
            onPressed: _export,
            icon: const Icon(Icons.share),
            label: const Text('Export CSV'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _exportPdf,
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('Export PDF'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  TableRow _row(ThemeData theme, List<String> cells, {bool header = false}) {
    return TableRow(
      children: [
        for (var i = 0; i < cells.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Text(
              cells[i],
              style: header
                  ? theme.textTheme.labelLarge
                  : (i == 0 ? theme.textTheme.labelMedium : theme.textTheme.bodyMedium),
              textAlign: i == 0 ? TextAlign.left : TextAlign.right,
            ),
          ),
      ],
    );
  }
}