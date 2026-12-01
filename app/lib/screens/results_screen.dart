import 'package:flutter/material.dart';

import '../models/phase_result.dart';

class ResultsScreen extends StatelessWidget {
  final List<PhaseResult> phases;
  final DateTime testedAt;
  const ResultsScreen({super.key, required this.phases, required this.testedAt});

  PhaseResult? _get(TestPhase phase) {
    for (final p in phases) {
      if (p.phase == phase) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rest = _get(TestPhase.rest);
    final flex = _get(TestPhase.flex);
    final ext = _get(TestPhase.ext);
    final cols = [rest, flex, ext];

    String fmt(double? v, int decimals) => v == null ? '--' : v.toStringAsFixed(decimals);
    String ratio(PhaseResult? p) => (p == null || rest == null || rest.rmsAccMg <= 0)
        ? '--'
        : '${(p.rmsAccMg / rest.rmsAccMg).toStringAsFixed(1)} x rest';

    return Scaffold(
      appBar: AppBar(title: const Text('Test results')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Posture-hold test', style: theme.textTheme.titleLarge),
          Text(_formatDate(testedAt), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Table(
                columnWidths: const {0: FlexColumnWidth(1.6)},
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  _row(theme, ['', 'Rest', 'Flexion', 'Extension'], header: true),
                  _row(theme, ['Frequency (Hz)', ...cols.map((c) => fmt(c?.meanFreqHz, 2))]),
                  _row(theme, ['Amplitude (mg)', ...cols.map((c) => fmt(c?.rmsAccMg, 1))]),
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
                  Text('Compared with rest', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text('Flexion amplitude: ${ratio(flex)}'),
                  Text('Extension amplitude: ${ratio(ext)}'),
                  const SizedBox(height: 8),
                  Text('Stability: a lower % means a steadier tremor amplitude during the hold.',
                      style: theme.textTheme.labelSmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Monitoring prototype, not a diagnostic device. '
            'Rest frequency is only meaningful if tremor is present at rest.',
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: 20),
          const FilledButton(
            onPressed: null, // PDF export comes later
            child: Text('Export PDF (coming later)'),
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

String _formatDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}