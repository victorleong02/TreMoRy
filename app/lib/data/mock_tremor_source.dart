import 'dart:async';
import 'dart:math';

import '../models/device_status.dart';
import '../models/phase_result.dart';
import '../models/tremor_result.dart';
import 'tremor_source.dart';

/// Fake TreMoRy device that follows docs/ble_protocol.md.
///
/// Every message is built as the protocol text the firmware will send
/// (R, S, E, H lines) and parsed with the same parsers the BLE code will use.
///
/// Monitoring: repeating 60 s cycle (rest -> 5 Hz -> 8 Hz), values from the Python results.
/// Test (protocol v2): GOTO_REST 5 s -> REST 30 s -> GOTO_FLEX 5 s -> HOLD_FLEX 30 s
///       -> GOTO_EXT 5 s -> HOLD_EXT 30 s -> DONE -> IDLE.
class MockTremorSource implements TremorSource {
  /// Set true to simulate the patient never reaching the flexion position.
  final bool simulatePostureTimeout;

  MockTremorSource({this.simulatePostureTimeout = false});

  final _results = StreamController<TremorResult>.broadcast();
  final _status = StreamController<DeviceStatus>.broadcast();
  final _errors = StreamController<DeviceError>.broadcast();
  final _phases = StreamController<PhaseResult>.broadcast();
  final _rng = Random();

  Timer? _timer;
  DeviceStatus _current = DeviceStatus.idle;
  int _seq = 0;        // R message counter (since "boot")
  int _tMs = 0;        // device time, ms
  int _cycleMs = 0;    // position in the monitoring cycle

  int _stepIndex = 0;  // which test step
  int _stepTicks = 0;  // 0.5 s ticks spent in the current step

  // 'shown'  = countdown shown to the user
  // 'actual' = seconds before the mock moves on to the next step
  // GOTO steps: 5 s move time; the mock's "arm" is in position when it ends.
  static const _postureSteps = [
    _MockStep('GOTO_REST', 5, 5),
    _MockStep('REST', 30, 30),
    _MockStep('GOTO_FLEX', 5, 5),
    _MockStep('HOLD_FLEX', 30, 30),
    _MockStep('GOTO_EXT', 5, 5),
    _MockStep('HOLD_EXT', 30, 30),
  ];
  static const _cupSteps = [
    _MockStep('GOTO_EMPTY', 10, 10),
    _MockStep('HOLD_EMPTY', 30, 30),
    _MockStep('GOTO_CUP', 10, 10),
    _MockStep('HOLD_CUP', 30, 30),
    _MockStep('GOTO_MOUTH', 10, 10),
    _MockStep('HOLD_MOUTH', 30, 30),
  ];
  List<_MockStep> _steps = _postureSteps; // the test that is running

  /// Give up if the posture is not reached this long after a GOTO step began.
  static const _postureTimeoutS = 15;

  @override
  Stream<TremorResult> get results => _results.stream;
  @override
  Stream<DeviceStatus> get status => _status.stream;
  @override
  Stream<DeviceError> get errors => _errors.stream;
  @override
  Stream<PhaseResult> get phaseResults => _phases.stream;
  @override
  DeviceStatus get currentStatus => _current;

  @override
  Future<void> startMonitoring() async => _command('START_MON');
  @override
  Future<void> startTest() async => _command('START_TEST');
  @override
  Future<void> startCupTest() async => _command('START_CUP');
  @override
  Future<void> stop() async => _command('STOP');

  @override
  void dispose() {
    _timer?.cancel();
    _results.close();
    _status.close();
    _errors.close();
    _phases.close();
  }

  // ---------------- Commands: what the firmware will do ----------------

  void _command(String cmd) {
    switch (cmd) {
      case 'START_MON':
        if (_current.state != DeviceState.idle) {
          _send('E,BUSY');
          return;
        }
        _cycleMs = 5000; // first result after 1 s settling + 4 s window
        _send('S,MON');
        _startTimer();
      case 'START_TEST':
      case 'START_CUP':
        if (_current.state != DeviceState.idle) {
          _send('E,BUSY');
          return;
        }
        _steps = cmd == 'START_CUP' ? _cupSteps : _postureSteps;
        _stepIndex = 0;
        _stepTicks = 0;
        _send('S,TEST,${_steps[0].name},${_steps[0].shown}');
        _startTimer();
      case 'STOP':
        _goIdle();
      default:
        _send('E,UNKNOWN_CMD');
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void _goIdle() {
    _timer?.cancel();
    _timer = null;
    _send('S,IDLE');
  }

  /// Every 0.5 s: one live result, then advance the test if one is running.
  void _tick() {
    _tMs += 500;
    _cycleMs += 500;
    _send(_liveLine());
    if (_current.state == DeviceState.test) _advanceTest();
  }

  void _advanceTest() {
    final step = _steps[_stepIndex];
    _stepTicks++;
    if (_stepTicks % 2 != 0) return; // act once per second
    final elapsed = _stepTicks ~/ 2;

    final timingOut = simulatePostureTimeout &&
        (step.name == 'GOTO_FLEX' || step.name == 'GOTO_EXT');
    final finishAt = timingOut ? _postureTimeoutS : step.actual;

    if (elapsed < finishAt) {
      // After the 5 s move time, keep reporting 0 while waiting for the posture
      final left = step.shown - elapsed;
      _send('S,TEST,${step.name},${left < 0 ? 0 : left}');
      return;
    }
    if (timingOut) {
      _send('E,POSTURE_TIMEOUT');
      _goIdle();
      return;
    }

    // Step finished: send the phase result for rest and hold steps
    if (step.name == 'REST') _send(_phaseLine('REST'));
    if (step.name == 'HOLD_FLEX') _send(_phaseLine('FLEX'));
    if (step.name == 'HOLD_EXT') _send(_phaseLine('EXT'));
    if (step.name == 'HOLD_EMPTY') _send(_phaseLine('EMPTY'));
    if (step.name == 'HOLD_CUP') _send(_phaseLine('CUP'));
    if (step.name == 'HOLD_MOUTH') _send(_phaseLine('MOUTH'));

    _stepIndex++;
    _stepTicks = 0;
    if (_stepIndex >= _steps.length) {
      _send('S,TEST,DONE,0');
      _goIdle();
      return;
    }
    final next = _steps[_stepIndex];
    _send('S,TEST,${next.name},${next.shown}');
  }

  // ---------------- Message building ----------------

  double _jitter(double size) => (_rng.nextDouble() - 0.5) * 2 * size;

  /// R message. 0 = no tremor, 1 = 5 Hz tremor, 2 = 8 Hz tremor.
  String _liveLine() {
    int level;
    if (_current.state == DeviceState.test) {
      level = _steps[_stepIndex].name.startsWith('HOLD') ? 1 : 0;
    } else {
      final t = (_cycleMs / 1000.0) % 60.0;
      level = t < 20 ? 0 : (t < 40 ? 1 : 2);
    }

    final (freq, rms, gyro, band, tremor) = switch (level) {
      0 => (3 + _rng.nextDouble() * 9, 3.0 + _jitter(0.3), 0.23 + _jitter(0.02),
          16 + _rng.nextInt(9), false),
      1 => (5.08, 34.2 + _jitter(0.5), 7.9 + _jitter(0.1), 96 + _rng.nextInt(2), true),
      _ => (8.01, 67.6 + _jitter(0.6), 15.7 + _jitter(0.1), 86 + _rng.nextInt(2), true),
    };

    final line = 'R,$_seq,$_tMs,${freq.toStringAsFixed(2)},${rms.toStringAsFixed(1)},'
        '${gyro.toStringAsFixed(1)},$band,${tremor ? 1 : 0},0';
    _seq++;
    return line;
  }

  /// H message for one phase.
  String _phaseLine(String phase) {
    final (f, rms, peak, stab, valid) = switch (phase) {
      'REST' => (4.20 + _jitter(0.5), 3.1 + _jitter(0.2), 0.1, 12.0 + _jitter(2), 28.0),
      'FLEX' => (5.08 + _jitter(0.05), 34.5 + _jitter(1.0), 20.3 + _jitter(1.0), 8.4 + _jitter(1), 28.0),
      // Cup test: invented demo values, not measurements
      'EMPTY' => (5.08 + _jitter(0.05), 22.0 + _jitter(1.0), 12.0 + _jitter(1.0), 9.5 + _jitter(1), 28.0),
      'CUP' => (5.05 + _jitter(0.05), 31.0 + _jitter(1.0), 18.0 + _jitter(1.0), 9.0 + _jitter(1), 28.0),
      'MOUTH' => (5.02 + _jitter(0.05), 38.0 + _jitter(1.0), 23.0 + _jitter(1.0), 10.0 + _jitter(1), 28.0),
      _ => (5.10 + _jitter(0.05), 31.8 + _jitter(1.0), 18.9 + _jitter(1.0), 9.1 + _jitter(1), 28.0),
    };
    return 'H,$phase,${f.toStringAsFixed(2)},${rms.toStringAsFixed(1)},'
        '${peak.toStringAsFixed(1)},${stab.toStringAsFixed(1)},${valid.toStringAsFixed(1)}';
  }

  /// Route a protocol line to the right stream, like the BLE code will.
  void _send(String line) {
    switch (line[0]) {
      case 'R':
        _results.add(TremorResult.fromProtocol(line));
      case 'S':
        _current = DeviceStatus.fromProtocol(line);
        _status.add(_current);
      case 'E':
        _errors.add(DeviceError.fromProtocol(line));
      case 'H':
        _phases.add(PhaseResult.fromProtocol(line));
    }
  }
}

class _MockStep {
  final String name;
  final int shown;
  final int actual;
  const _MockStep(this.name, this.shown, this.actual);
}