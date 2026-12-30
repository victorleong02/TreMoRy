import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../ai/ai_summary_card.dart';
import '../ai/summary_prompt.dart';
import '../data/history_repository.dart';
import '../models/session_record.dart';
import '../models/tremor_result.dart';
import '../utils/format.dart';
import '../data/csv_share.dart';
import '../utils/csv_export.dart';

/// One saved monitoring session: summary numbers + whole-session charts.
class MonitoringDetailScreen extends StatefulWidget {
  final HistoryRepository history;
  final SessionRecord session;
  const MonitoringDetailScreen({super.key, required this.history, required this.session});

  @override
  State<MonitoringDetailScreen> createState() => _MonitoringDetailScreenState();
}

class _MonitoringDetailScreenState extends State<MonitoringDetailScreen> {
  late final Future<List<TremorResult>> _future =
      widget.history.loadLiveResults(widget.session.id);

    @override
  Widget build(BuildContext context) {
    // FutureBuilder wraps the whole page so the Share button knows when data is loaded
    return FutureBuilder<List<TremorResult>>(
      future: _future,
      builder: (context, snap) {
        final results = snap.data;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Monitoring session'),
            actions: [
              IconButton(
                tooltip: 'Export CSV',
                icon: const Icon(Icons.share),
                onPressed: results == null ? null : () => _export(results),
              ),
            ],
          ),
          body: snap.hasError
              ? Center(child: Text('Could not load: ${snap.error}'))
              : results == null
                  ? const Center(child: CircularProgressIndicator())
                  : _buildContent(context, results),
        );
      },
    );
  }

  Future<void> _export(List<TremorResult> results) async {
    final s = widget.session;
    try {
      await shareCsv(
        fileName: csvFileName(label: s.label, startedAt: s.startedAt, kind: 'monitoring'),
        content: monitoringCsv(
          startedAt: s.startedAt,
          endedAt: s.endedAt,
          label: s.label,
          results: results,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Widget _buildContent(BuildContext context, List<TremorResult> results) {
    final theme = Theme.of(context);
    final s = widget.session;
    final sum = MonitoringSummary.fromResults(results);

    // x axis = seconds since the first result
    final t0 = results.isEmpty ? 0 : results.first.tMs;
    double x(TremorResult r) => (r.tMs - t0) / 1000.0;
    final lastX = results.isEmpty ? 1.0 : x(results.last);
    final freqSpots = results
        .map((r) => r.tremor ? FlSpot(x(r), r.freqHz) : FlSpot.nullSpot)
        .toList();
    final ampSpots = results.map((r) => FlSpot(x(r), r.rmsAccMg)).toList();
    // Top of the amplitude chart: the first round number that fits
    final ampMax = const [100.0, 200.0, 500.0, 1000.0, 1500.0, 2000.0, 3000.0, 4000.0, 5000.0]
        .firstWhere((top) => sum.maxRmsMg <= top, orElse: () => 10000.0);

    String mg(double? v) => v == null ? '--' : '${v.toStringAsFixed(1)} mg';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(formatDateTime(s.startedAt), style: theme.textTheme.titleLarge),
        Text('Duration ${formatDuration(s.duration)}'
            '${s.label.isEmpty ? '' : '   Volunteer ${s.label}'}'),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.6,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            _StatCard('Time with tremor', '${sum.percentTremor.round()} %'),
            _StatCard('Episodes', '${sum.episodes}'),
            _StatCard('Median frequency',
                sum.medianFreqHz == null ? '--' : '${sum.medianFreqHz!.toStringAsFixed(2)} Hz'),
            _StatCard('Mean amplitude (tremor)', mg(sum.meanTremorRmsMg)),
            _StatCard('Max amplitude', mg(sum.maxRmsMg)),
            _StatCard('Results / lost', '${sum.windows} / ${sum.lost}'),
          ],
        ),
        const SizedBox(height: 20),
        Text('Dominant frequency (Hz), whole session', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(
          height: 180,
          child: _SessionChart(spots: freqSpots, maxX: lastX, maxY: 15, color: theme.colorScheme.primary),
        ),
        const SizedBox(height: 4),
        Text('Gap or dashed line: no steady tremor rhythm detected.',
            style: theme.textTheme.labelSmall),
        const SizedBox(height: 20),
        Text('Amplitude (mg = milli-g), whole session', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(
          height: 180,
          child: _SessionChart(spots: ampSpots, maxX: lastX, maxY: ampMax, color: theme.colorScheme.tertiary),
        ),
                const SizedBox(height: 12),

        AiSummaryCard(
          prompt: SummaryPromptBuilder.monitoring(sum),
        ),

        const SizedBox(height: 12),
        Text(mgNote, style: theme.textTheme.labelSmall),
        const SizedBox(height: 4),
        Text('Monitoring prototype, not a diagnostic device.', style: theme.textTheme.labelSmall),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  const _StatCard(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            const SizedBox(height: 2),
            Text(value, style: theme.textTheme.titleLarge),
          ],
        ),
      ),
    );
  }
}

class _SessionChart extends StatelessWidget {
  final List<FlSpot> spots;
  final double maxX;
  final double maxY;
  final Color color;
  const _SessionChart({
    required this.spots,
    required this.maxX,
    required this.maxY,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (spots.isEmpty) return const Center(child: Text('No data'));
    // A single result between two gaps has no line to draw, so show it as a dot
    final single = <double>{};
    for (var i = 0; i < spots.length; i++) {
      final gapBefore = i == 0 || spots[i - 1].isNull();
      final gapAfter = i == spots.length - 1 || spots[i + 1].isNull();
      if (spots[i].isNotNull() && gapBefore && gapAfter) single.add(spots[i].x);
    }
        // Short gaps (up to 4 s, one analysis window) are joined with a dashed line
    final joins = <LineChartBarData>[];
    FlSpot? last;
    for (final spot in spots) {
      if (spot.isNull()) continue;
      if (last != null && spot.x - last.x > 0.75 && spot.x - last.x <= 4) {
        joins.add(LineChartBarData(
          spots: [last, spot],
          barWidth: 1.5,
          color: Colors.grey,
          dashArray: const [4, 4],
          dotData: const FlDotData(show: false),
        ));
      }
      last = spot;
    }
    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX <= 0 ? 1 : maxX,
        minY: 0,
        maxY: maxY,
        lineBarsData: [
          ...joins,
          LineChartBarData(
            spots: spots,
            barWidth: 1.5,
            color: color,
            dotData: FlDotData(
              checkToShowDot: (spot, bar) => single.contains(spot.x),
              getDotPainter: (spot, percent, bar, index) =>
                  FlDotCirclePainter(radius: 2, color: color, strokeWidth: 0),
            ),
          ),
        ],
        titlesData: FlTitlesData(
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44)),
          bottomTitles: AxisTitles(
            axisNameWidget: const Text('Time (s)'),
            sideTitles: SideTitles(showTitles: true, reservedSize: 24),
          ),
        ),
      ),
    );
  }
}