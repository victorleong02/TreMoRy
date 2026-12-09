import 'package:flutter_test/flutter_test.dart';
import 'package:tremortrack/models/device_status.dart';
import 'package:tremortrack/models/phase_result.dart';

void main() {
  group('S status messages', () {
    test('idle', () {
      final s = DeviceStatus.fromProtocol('S,IDLE');
      expect(s.state, DeviceState.idle);
      expect(s.step, isNull);
    });

    test('monitoring', () {
      expect(DeviceStatus.fromProtocol('S,MON').state, DeviceState.monitoring);
    });

    test('test step with countdown', () {
      final s = DeviceStatus.fromProtocol('S,TEST,HOLD_FLEX,7');
      expect(s.state, DeviceState.test);
      expect(s.step, TestStep.holdFlex);
      expect(s.secondsLeft, 7);
    });

    test('get-ready step (protocol v2)', () {
      final s = DeviceStatus.fromProtocol('S,TEST,GOTO_REST,5');
      expect(s.step, TestStep.gotoRest);
      expect(s.secondsLeft, 5);
    });

    test('unknown step is rejected', () {
      expect(() => DeviceStatus.fromProtocol('S,TEST,JUMP,3'), throwsFormatException);
    });
  });

  group('E error messages', () {
    test('posture timeout', () {
      expect(DeviceError.fromProtocol('E,POSTURE_TIMEOUT').code, 'POSTURE_TIMEOUT');
    });
  });

  group('H phase results', () {
    test('example from ble_protocol.md', () {
      final h = PhaseResult.fromProtocol('H,FLEX,5.12,41.7,20.3,8.4,8.0');
      expect(h.phase, TestPhase.flex);
      expect(h.meanFreqHz, 5.12);
      expect(h.rmsAccMg, 41.7);
      expect(h.peakPower, 20.3);
      expect(h.stabilityPct, 8.4);
      expect(h.validS, 8.0);
    });

    test('wrong number of fields is rejected', () {
      expect(() => PhaseResult.fromProtocol('H,FLEX,5.12'), throwsFormatException);
    });
  });
}