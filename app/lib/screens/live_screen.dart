import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../data/tremor_source.dart';
import '../data/history_repository.dart';
import '../widgets/save_session_dialog.dart';
import '../models/device_status.dart';
import '../models/tremor_result.dart';
import '../utils/format.dart';

class LiveScreen extends StatefulWidget {
  final TremorSource source;
  final HistoryRepository history;
  const LiveScreen({super.key, required this.source, required this.history});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _HistoryPoint {
  final double x;
  final double? y; // null = gap in the line (e.g. frequency while no tremor)
  const _HistoryPoint(this.x, this.y);
}

class _LiveScreenState extends State<LiveScreen> {
  static const int _maxPoints = 60; // 60 results at 2 Hz = last 30 s

  StreamSubscription<TremorResult>? _sub;
  StreamSubscription<DeviceStatus>? _statusSub;
  TremorResult? _latest;
  bool _running = false; // true while the DEVICE says it is monitoring

  final List<_HistoryPoint> _freqHistory = [];
  final List<_HistoryPoint> _ampHistory = [];
  int _index = 0;

  // Session statistics, worked out in the app (protocol decision 4)
  int _windows = 0;
  int _tremorWindows = 0;
  int _episodes = 0;
  int _lost = 0;
  bool _prevTremor = false;
  int? _lastSeq;

  // Everything received this session, for saving to history
  final List<TremorResult> _sessionResults = [];
  DateTime? _sessionStart;

  Timer? _clock; // ticks once a second while monitoring
  Duration? _elapsed; // null until the first Start

  @override
  void initState() {
    super.initState();
    _running = widget.source.currentStatus.state == DeviceState.monitoring;
    _sub = widget.source.results.listen(_onResult);
    _statusSub = widget.source.status.listen((s) {
      final wasRunning = _running;
      setState(() => _running = s.state == DeviceState.monitoring);
      if (!wasRunning && _running) _startClock();
      // Monitoring just ended (Stop button, or later a BLE disconnect)
      if (wasRunning && !_running) {
        _clock?.cancel(); // freeze the clock at the final duration
        _offerSave();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _statusSub?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _onResult(TremorResult r) {
    if (!_running) return; // results during a test belong to the Test screen
    setState(() {
      // Lost messages: the sequence number jumped by more than 1
      if (_lastSeq != null && r.seq > _lastSeq! + 1) {
        _lost += r.seq - _lastSeq! - 1;
      }
      _lastSeq = r.seq;
      _sessionResults.add(r);

      // % time with tremor and episode count (an episode starts on a 0 -> 1 change)
      _windows++;
      if (r.tremor) {
        _tremorWindows++;
        if (!_prevTremor) _episodes++;
      }
      _prevTremor = r.tremor;

      _latest = r;
      _addPoint(_freqHistory, r.tremor ? r.freqHz : null);
      _addPoint(_ampHistory, r.rmsAccMg);
      _index++;
    });
  }

  void _addPoint(List<_HistoryPoint> list, double? y) {
    list.add(_HistoryPoint(_index.toDouble(), y));
    if (list.length > _maxPoints) list.removeAt(0);
  }

  /// Top of the amplitude graph: the first step that fits the last 30 s.
  /// Fixed steps, so the scale does not jump at every new result.
  double _ampScale() {
    double peak = 0;
    for (final p in _ampHistory) {
      final y = p.y;
      if (y != null && y > peak) peak = y;
    }
    for (final step in const [100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0]) {
      if (peak <= step) return step;
    }
    return 10000;
  }

  /// Elapsed time = now minus the moment Start was pressed.
  /// Calculated from the clock each second rather than counting ticks,
  /// so it stays correct even if a timer tick is late.
  void _startClock() {
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      final start = _sessionStart;
      if (start == null || !mounted) return;
      setState(() => _elapsed = DateTime.now().difference(start));
    });
  }

  void _resetSession() {
    _latest = null;
    _freqHistory.clear();
    _ampHistory.clear();
    _index = 0;
    _windows = 0;
    _tremorWindows = 0;
    _episodes = 0;
    _lost = 0;
    _prevTremor = false;
    _lastSeq = null;
    _sessionResults.clear();
    _sessionStart = DateTime.now();
    _elapsed = Duration.zero;
  }

  Future<void> _toggle() async {
    if (_running) {
      await widget.source.stop();
    } else {
      setState(_resetSession);
      await widget.source.startMonitoring();
    }
    // _running is updated by the device's S message, not here
  }

  Future<void> _offerSave() async {
    if (_sessionResults.isEmpty) return;
    final results = List<TremorResult>.of(_sessionResults);
    final start = _sessionStart ?? results.first.received;
    final end = DateTime.now();

    final label = await showSaveSessionDialog(
      context,
      title: 'Save this monitoring session?',
    );
    if (label == null || !mounted) return; // Discard

    await widget.history.saveMonitoring(
      startedAt: start,
      endedAt: end,
      label: label,
      results: results,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Session saved to History')));
  }

  @override
  Widget build(BuildContext context) {
    final r = _latest;
    final theme = Theme.of(context);
    final tremorPct = _windows == 0
        ? 0
        : (100 * _tremorWindows / _windows).round();

    return Scaffold(
      appBar: AppBar(title: const Text('TremorTrack - Live')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _StatusBanner(
            running: _running,
            tremor: r?.tremor ?? false,
            elapsed: _elapsed,
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.6,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              _ValueCard(
                label: 'Frequency',
                // Frequency is meaningless without tremor (protocol rule)
                value: (r != null && r.tremor)
                    ? r.freqHz.toStringAsFixed(1)
                    : '--',
                unit: 'Hz',
              ),
              _ValueCard(
                label: 'Amplitude (RMS)',
                value: r == null ? '--' : r.rmsAccMg.toStringAsFixed(0),
                unit: 'mg',
                caption: 'milli-g',
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(mgNote, style: theme.textTheme.labelSmall),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _SessionStat(
                    label: 'Time with tremor',
                    value: '$tremorPct %',
                  ),
                  _SessionStat(label: 'Episodes', value: '$_episodes'),
                  _SessionStat(
                    label: 'Band power',
                    value: r == null ? '--' : '${r.bandPct} %',
                  ),
                  _SessionStat(label: 'Lost msgs', value: '$_lost'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Dominant frequency (Hz), last 30 s',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 180,
            child: _HistoryChart(
              points: _freqHistory,
              maxPoints: _maxPoints,
              maxY: 15,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 20),
          Text('Amplitude (mg = milli-g), last 30 s', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 180,
            child: _HistoryChart(
              points: _ampHistory,
              maxPoints: _maxPoints,
              maxY: _ampScale(),
              color: theme.colorScheme.tertiary,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _toggle,
        icon: Icon(_running ? Icons.stop : Icons.play_arrow),
        label: Text(_running ? 'Stop' : 'Start'),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final bool running;
  final bool tremor;
  final Duration? elapsed; // null = never started, so no clock shown
  const _StatusBanner({
    required this.running,
    required this.tremor,
    this.elapsed,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final String text;
    final Color bg;
    final Color fg;
    if (!running) {
      text = 'Stopped';
      bg = scheme.surfaceContainerHighest;
      fg = scheme.onSurfaceVariant;
    } else if (tremor) {
      text = 'Tremor detected';
      bg = scheme.errorContainer;
      fg = scheme.onErrorContainer;
    } else {
      text = 'Monitoring - no tremor';
      bg = scheme.primaryContainer;
      fg = scheme.onPrimaryContainer;
    }
    final clock = elapsed == null ? '' : '  ·  ${formatClock(elapsed!)}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$text$clock',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: fg,
          // equal-width digits so the time doesn't jiggle as it changes
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _ValueCard extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final String? caption;
  const _ValueCard({
    required this.label,
    required this.value,
    required this.unit,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Text('$value $unit', style: theme.textTheme.headlineSmall),
            if (caption != null)
              Text(caption!, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _SessionStat extends StatelessWidget {
  final String label;
  final String value;
  const _SessionStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(value, style: theme.textTheme.titleLarge),
        Text(label, style: theme.textTheme.labelSmall),
      ],
    );
  }
}

class _HistoryChart extends StatelessWidget {
  final List<_HistoryPoint> points;
  final int maxPoints;
  final double maxY;
  final Color color;
  const _HistoryChart({
    required this.points,
    required this.maxPoints,
    required this.maxY,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const Center(child: Text('Press Start to begin monitoring'));
    }
    final minX = points.first.x;
    final spots = points
        .map((p) => p.y == null ? FlSpot.nullSpot : FlSpot(p.x, p.y!))
        .toList();

    return LineChart(
      LineChartData(
        minX: minX,
        maxX: minX + maxPoints,
        minY: 0,
        maxY: maxY,
        clipData: const FlClipData.all(), // never draw outside the box
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            barWidth: 2,
            color: color,
            dotData: const FlDotData(show: false),
          ),
        ],
        titlesData: FlTitlesData(
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 44),
          ),
        ),
      ),
    );
  }
}
