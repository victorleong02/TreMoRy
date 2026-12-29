import 'dart:async';

import 'package:flutter/material.dart';

import '../data/tremor_source.dart';
import '../models/device_status.dart';
import '../models/phase_result.dart';
import '../models/test_kind.dart';
import '../models/tremor_result.dart';
import 'results_screen.dart';
import '../data/history_repository.dart';
import '../utils/format.dart';

/// Posture-hold test. The DEVICE runs the sequence and gives buzzer cues;
/// this screen only starts it and shows progress from the S messages.
class TestScreen extends StatefulWidget {
  final TremorSource source;
  final HistoryRepository history;
  const TestScreen({super.key, required this.source, required this.history});

  @override
  State<TestScreen> createState() => _TestScreenState();
}

// (title, instruction, countdown label) for each step.
// Positions and joint (elbow assumed) are TBC with the clinic.
const _stepInfo = {
  TestStep.gotoRest: (
    'Get ready',
    'Sit comfortably and relax the arm. The rest measurement starts after the countdown.',
    'to get ready'
  ),
  TestStep.rest: ('Rest', 'Rest the forearm. Keep the arm relaxed and still.', 'remaining'),
  TestStep.gotoFlex: (
    'Move to flexion',
    'Bend the elbow into the flexion position. The hold starts when the time is up and the position is reached.',
    'to move into position'
  ),
  TestStep.holdFlex: ('Hold flexion', 'Hold the arm still in flexion.', 'remaining'),
  TestStep.gotoExt: (
    'Move to extension',
    'Straighten the elbow into the extension position. The hold starts when the time is up and the position is reached.',
    'to move into position'
  ),
  TestStep.holdExt: ('Hold extension', 'Hold the arm still in extension.', 'remaining'),
  TestStep.gotoEmpty: (
    'Get ready',
    'Bend the elbow and hold the hand as if holding a cup, but without the cup.',
    'to get ready'
  ),
  TestStep.holdEmpty: ('Empty hand', 'Hold the hand still, without the cup.', 'remaining'),
  TestStep.gotoCup: (
    'Pick up the cup',
    'Rest the arm for a moment, then pick up the empty cup by the handle.',
    'to rest and pick up the cup'
  ),
  TestStep.holdCup: ('Hold the cup', 'Hold the cup still in front of the body.', 'remaining'),
  TestStep.gotoMouth: (
    'Move to the mouth',
    'Rest the arm for a moment, then lift the cup near the mouth.',
    'to rest and lift the cup'
  ),
  TestStep.holdMouth: (
    'Cup near the mouth',
    'Hold the cup still near the mouth. Do not drink.',
    'remaining'
  ),
  TestStep.done: ('Test complete', 'Results are ready.', ''),
};

class _TestScreenState extends State<TestScreen> {
  final List<StreamSubscription> _subs = [];
  late DeviceStatus _status;
  TestKind _kind = TestKind.posture; // chosen with the buttons at the top
  TremorResult? _live;
  final List<PhaseResult> _phases = [];
  DateTime? _startedAt;
  String? _abortReason; // set when the last test did not finish

  @override
  void initState() {
    super.initState();
    _status = widget.source.currentStatus;
    _subs.add(widget.source.status.listen(_onStatus));
    _subs.add(widget.source.phaseResults.listen((p) => setState(() => _phases.add(p))));
    _subs.add(widget.source.results.listen((r) {
      if (_status.state == DeviceState.test) setState(() => _live = r);
    }));
    _subs.add(widget.source.errors.listen((e) {
      if (e.code == 'POSTURE_TIMEOUT') setState(() => _abortReason = e.message);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _onStatus(DeviceStatus s) {
    final wasTesting = _status.state == DeviceState.test;
    setState(() => _status = s);

    if (s.step == TestStep.done) {
      _openResults();
    } else if (wasTesting &&
        s.state == DeviceState.idle &&
        _phases.length < 3 &&
        _abortReason == null) {
      setState(() => _abortReason = 'The test was stopped before it finished.');
    }
  }

  Future<void> _start() async {
    setState(() {
      _phases.clear();
      _live = null;
      _abortReason = null;
      _startedAt = DateTime.now();
    });
    // The device replies E,BUSY if monitoring is running
    if (_kind == TestKind.cup) {
      await widget.source.startCupTest();
    } else {
      await widget.source.startTest();
    }
  }

  void _openResults() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ResultsScreen(
        phases: List.of(_phases),
        testedAt: _startedAt ?? DateTime.now(),
        history: widget.history,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final testing = _status.state == DeviceState.test;
    return Scaffold(
      appBar: AppBar(title: const Text('TremorTrack - Test')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: testing ? _buildRunning(context) : _buildIdle(context),
      ),
    );
  }

  List<Widget> _buildIdle(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return [
      if (_abortReason != null)
        Card(
          color: scheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Last test not completed',
                    style: theme.textTheme.titleMedium?.copyWith(color: scheme.onErrorContainer)),
                const SizedBox(height: 4),
                Text(_abortReason!, style: TextStyle(color: scheme.onErrorContainer)),
              ],
            ),
          ),
        ),
      SegmentedButton<TestKind>(
        segments: const [
          ButtonSegment(
            value: TestKind.posture,
            icon: Icon(Icons.accessibility_new),
            label: Text('Flexion/ext.'),
          ),
          ButtonSegment(
            value: TestKind.cup,
            icon: Icon(Icons.local_cafe),
            label: Text('Cup'),
          ),
        ],
        selected: {_kind},
        onSelectionChanged: (s) => setState(() => _kind = s.first),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_kind.title, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('The device guides the patient with beeps, '
                  'so they do not need to watch the screen.'),
              const SizedBox(height: 8),
              if (_kind == TestKind.posture) ...[
                const _InstructionRow('1', 'Rest', '5 s to get ready, then 30 s, arm relaxed'),
                const _InstructionRow('2', 'Flexion hold', '5 s to move into position, then 30 s hold'),
                const _InstructionRow('3', 'Extension hold', '5 s to move into position, then 30 s hold'),
                const SizedBox(height: 4),
                Text('Total about 1 min 45 s. The first 2 s of each phase are not analysed.',
                    style: theme.textTheme.labelSmall),
                const SizedBox(height: 8),
                Text('Joint and positions: elbow assumed, to be confirmed with the clinic.',
                    style: theme.textTheme.labelSmall),
              ] else ...[
                const _InstructionRow('1', 'Empty hand', '10 s to get ready, then 30 s without the cup'),
                const _InstructionRow('2', 'Cup in front', '10 s to rest and pick it up, then 30 s hold'),
                const _InstructionRow('3', 'Cup near mouth', '10 s to rest and lift it, then 30 s hold'),
                const SizedBox(height: 4),
                Text('Total 2 min. The first 2 s of each phase are not analysed.',
                    style: theme.textTheme.labelSmall),
                const SizedBox(height: 8),
                Text('Use an empty cup, held by the handle. Use the same cup every time. '
                    'Sit at a table and stop if the grip feels unsafe.',
                    style: theme.textTheme.labelSmall),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (_phases.length == 3 && _abortReason == null && TestKind.of(_phases) == _kind) ...[
        OutlinedButton.icon(
          onPressed: _openResults,
          icon: const Icon(Icons.table_chart_outlined),
          label: const Text('View last results'),
        ),
        const SizedBox(height: 8),
      ],
      FilledButton.icon(
        onPressed: _start,
        icon: const Icon(Icons.play_arrow),
        label: const Text('Start test'),
      ),
    ];
  }

  List<Widget> _buildRunning(BuildContext context) {
    final theme = Theme.of(context);
    final step = _status.step ?? TestStep.rest;
    final info = _stepInfo[step]!;
    final index = _kind.steps.indexOf(step);
    final stepNumber = index < 0 ? 6 : index; // 0..6 (6 = done)
    final isHold = step.name.startsWith('hold');
    final isGoto = step.name.startsWith('goto');
    final waiting = isGoto && _status.secondsLeft == 0; // move time over, arm not there yet
    final live = _live;

    return [
      LinearProgressIndicator(value: stepNumber / 6),
      const SizedBox(height: 6),
      Text('Step ${stepNumber < 6 ? stepNumber + 1 : 6} of 6', style: theme.textTheme.labelMedium),
      const SizedBox(height: 16),
      Card(
        color: isHold ? theme.colorScheme.primaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Text(info.$1, style: theme.textTheme.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(info.$2, style: theme.textTheme.bodyLarge, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              Text(
                waiting ? 'Waiting' : '${_status.secondsLeft} s',
                style: waiting ? theme.textTheme.headlineMedium : theme.textTheme.displayMedium,
              ),
              Text(
                waiting ? 'for the arm to reach the position' : info.$3,
                style: theme.textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _MiniValue(
              label: 'Frequency',
              value: (live != null && live.tremor) ? '${live.freqHz.toStringAsFixed(1)} Hz' : '-- Hz',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _MiniValue(
              label: 'Amplitude',
              value: live == null ? '-- mg' : '${live.rmsAccMg.toStringAsFixed(0)} mg',
            ),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(mgNote, style: Theme.of(context).textTheme.labelSmall),
      const SizedBox(height: 12),
      _PhaseChecklist(kind: _kind, phases: _phases),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: () => widget.source.stop(),
        icon: const Icon(Icons.stop),
        label: const Text('Stop test'),
      ),
    ];
  }
}

class _InstructionRow extends StatelessWidget {
  final String number;
  final String title;
  final String detail;
  const _InstructionRow(this.number, this.title, this.detail);

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: CircleAvatar(radius: 14, child: Text(number)),
      title: Text(title),
      subtitle: Text(detail),
    );
  }
}

class _MiniValue extends StatelessWidget {
  final String label;
  final String value;
  const _MiniValue({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Text(value, style: theme.textTheme.titleLarge),
          ],
        ),
      ),
    );
  }
}

class _PhaseChecklist extends StatelessWidget {
  final TestKind kind;
  final List<PhaseResult> phases;
  const _PhaseChecklist({required this.kind, required this.phases});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          for (final phase in kind.phases)
            Builder(builder: (context) {
              PhaseResult? done;
              for (final p in phases) {
                if (p.phase == phase) done = p;
              }
              return ListTile(
                dense: true,
                leading: Icon(
                  done != null ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: done != null ? scheme.primary : scheme.outline,
                ),
                title: Text(phase.label),
                trailing: done != null ? Text('${done.rmsAccMg.toStringAsFixed(1)} mg') : null,
              );
            }),
        ],
      ),
    );
  }
}