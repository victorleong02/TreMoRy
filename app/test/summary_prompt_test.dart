
import 'package:flutter_test/flutter_test.dart';

import 'package:tremortrack/ai/summary_prompt.dart';
import 'package:tremortrack/models/phase_result.dart';
import 'package:tremortrack/models/session_record.dart';
void main() {
  // Unit Test 1
  test('Frequency is not reported when amplitude is below 15 mg', () {
    final phases = [
      const PhaseResult(
        phase: TestPhase.rest,
        meanFreqHz: 4.5,
        rmsAccMg: 3.2,
        peakPower: 1.0,
        stabilityPct: 10.3,
        validS: 30.0,
      ),
    ];

    final prompt = SummaryPromptBuilder.test(phases);

    expect(prompt, contains('Not reported (amplitude below 15 mg)'));
    expect(prompt, isNot(contains('4.50 Hz')));
  });

  // Unit Test 2
  test('Frequency is reported when amplitude is at least 15 mg', () {
    final phases = [
      const PhaseResult(
        phase: TestPhase.flex,
        meanFreqHz: 5.12,
        rmsAccMg: 15.0,
        peakPower: 20.3,
        stabilityPct: 8.4,
        validS: 30.0,
      ),
    ];

    final prompt = SummaryPromptBuilder.test(phases);

    expect(prompt, contains('5.12 Hz'));
    expect(prompt, contains('15.0 mg'));
  });

  // Unit Test 3
  test('Missing phase results are handled correctly', () {
    final prompt = SummaryPromptBuilder.test([]);

    expect(prompt, contains('rest: No result available'));
    expect(prompt, contains('flex: No result available'));
    expect(prompt, contains('ext: No result available'));
  });

  // Unit Test 4
  test('Monitoring measurements are included correctly', () {
    const summary = MonitoringSummary(
      windows: 100,
      tremorWindows: 70,
      episodes: 2,
      lost: 0,
      medianFreqHz: 5.08,
      meanTremorRmsMg: 48.3,
      maxRmsMg: 68.1,
    );

    final prompt = SummaryPromptBuilder.monitoring(summary);

    expect(prompt, contains('Time with detected tremor: 70.0%'));
    expect(prompt, contains('Number of detected episodes: 2'));
    expect(prompt, contains('Median frequency during detected tremor: 5.08 Hz'));
    expect(prompt, contains('Mean amplitude during detected tremor: 48.3 mg'));
    expect(prompt, contains('Maximum amplitude during the session: 68.1 mg'));
    expect(prompt, contains('Total result windows: 100'));
    expect(prompt, contains('Lost messages: 0'));
  });

  // Unit Test 5
  test('Monitoring without detected tremor is handled correctly', () {
    const summary = MonitoringSummary(
      windows: 100,
      tremorWindows: 0,
      episodes: 0,
      lost: 0,
      medianFreqHz: null,
      meanTremorRmsMg: null,
      maxRmsMg: 8.2,
    );

    final prompt = SummaryPromptBuilder.monitoring(summary);

    expect(prompt, contains('Time with detected tremor: 0.0%'));
    expect(prompt, contains('Number of detected episodes: 0'));
    expect(prompt, contains('Median frequency during detected tremor: Not available'));
    expect(prompt, contains('Mean amplitude during detected tremor: Not available'));
    expect(prompt, contains('Maximum amplitude during the session: 8.2 mg'));
  });
  // Unit Test 6
  test('Both prompts include medical safety instructions', () {
    final testPrompt = SummaryPromptBuilder.test([]);

    final monitoringPrompt = SummaryPromptBuilder.monitoring(
      MonitoringSummary.fromResults([]),
    );

    for (final prompt in [testPrompt, monitoringPrompt]) {
      expect(
        prompt,
        contains('Do not diagnose or grade any medical condition.'),
      );

      expect(
        prompt,
        contains('Do not make assumptions about the person\'s health.'),
      );
    }
  });
}
