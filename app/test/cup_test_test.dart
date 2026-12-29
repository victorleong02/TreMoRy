import 'package:flutter_test/flutter_test.dart';
import 'package:tremortrack/ai/summary_prompt.dart';
import 'package:tremortrack/models/device_status.dart';
import 'package:tremortrack/models/phase_result.dart';
import 'package:tremortrack/models/test_kind.dart';

void main() {
  final cupResults = [
    PhaseResult.fromProtocol('H,EMPTY,5.02,20.0,12.0,9.5,28.0'),
    PhaseResult.fromProtocol('H,CUP,5.05,30.0,18.0,9.0,28.0'),
    PhaseResult.fromProtocol('H,MOUTH,5.10,40.0,23.0,10.0,28.0'),
  ];

  test('cup steps from the device are understood', () {
    const names = ['GOTO_EMPTY', 'HOLD_EMPTY', 'GOTO_CUP', 'HOLD_CUP', 'GOTO_MOUTH', 'HOLD_MOUTH'];
    final steps = [for (final n in names) DeviceStatus.fromProtocol('S,TEST,$n,10').step];
    expect(steps, TestKind.cup.steps);
  });

  test('results are recognised as the right test', () {
    expect(TestKind.of(cupResults), TestKind.cup);
    expect(TestKind.of([PhaseResult.fromProtocol('H,FLEX,5.12,41.7,20.3,8.4,28.0')]),
        TestKind.posture);
  });

  test('AI prompt for the cup test compares with the empty hand and does not diagnose', () {
    final prompt = SummaryPromptBuilder.test(cupResults);
    expect(prompt, contains('against the empty hand'));
    expect(prompt, contains('40.0 mg'));
    expect(prompt, isNot(contains('Flexion')));
    expect(prompt, contains('Do not diagnose or grade any medical condition.'));
  });
}
