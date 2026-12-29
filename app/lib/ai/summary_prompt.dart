
import '../models/phase_result.dart';
import '../models/session_record.dart';
import '../models/test_kind.dart';

class SummaryPromptBuilder {
  static String monitoring(MonitoringSummary summary) {
    final frequency = summary.medianFreqHz == null
        ? 'Not available'
        : '${summary.medianFreqHz!.toStringAsFixed(2)} Hz';

    final meanAmplitude = summary.meanTremorRmsMg == null
        ? 'Not available'
        : '${summary.meanTremorRmsMg!.toStringAsFixed(1)} mg';

    return '''
Summarise these tremor monitoring measurements in simple English.

Measurements:
- Time with detected tremor: ${summary.percentTremor.toStringAsFixed(1)}%
- Number of detected episodes: ${summary.episodes}
- Median frequency during detected tremor: $frequency
- Mean amplitude during detected tremor: $meanAmplitude
- Maximum amplitude during the session: ${summary.maxRmsMg.toStringAsFixed(1)} mg
- Total result windows: ${summary.windows}
- Lost messages: ${summary.lost}

Instructions:
- Describe only the measurements provided.
- If frequency or mean amplitude is not available, say it was not available.
- Do not interpret missing values as zero.
- Do not diagnose or grade any medical condition.
- Do not make assumptions about the person's health.
- Keep the summary short and easy to understand.
''';
  }

  static String test(List<PhaseResult> phases) {
    String phaseDetails(TestPhase phase) {
      PhaseResult? result;

      for (final item in phases) {
        if (item.phase == phase) {
          result = item;
          break;
        }
      }

      if (result == null) {
        return '${phase.name}: No result available';
      }

      final frequency = result.hasTremorAmplitude
          ? '${result.meanFreqHz.toStringAsFixed(2)} Hz'
          : 'Not reported (amplitude below 15 mg)';

      return '''
${phase.name}:
- Frequency: $frequency
- Amplitude: ${result.rmsAccMg.toStringAsFixed(1)} mg
- Peak power: ${result.peakPower.toStringAsFixed(1)}
- Stability variation: ${result.stabilityPct.toStringAsFixed(1)}%
- Phase length: ${(result.validS + 2).toStringAsFixed(0)} seconds (the first 2 seconds are settling time and are not analysed)
- Analysed duration: ${result.validS.toStringAsFixed(0)} seconds''';
    }

    final kind = TestKind.of(phases);
    final intro = kind == TestKind.cup
        ? '''
Summarise these cup-holding test measurements in simple English.
The three phases use the same arm:
- empty: hand held as if holding a cup, but without a cup
- cup: holding a cup in front of the body
- mouth: holding the cup near the mouth, without drinking'''
        : 'Summarise these posture-hold test measurements in simple English.';
    final compare = kind == TestKind.cup
        ? '- Compare the measured amplitude with the cup (cup, mouth) against the empty hand.'
        : '- Compare the measured amplitude between Rest, Flexion and Extension.';

    return '''
$intro

${kind.phases.map(phaseDetails).join('\n\n')}

Instructions:
$compare
- Explain that a lower stability variation percentage means steadier amplitude.
- Only describe frequency when amplitude is at least 15 mg.
- Do not treat a frequency below the 15 mg threshold as tremor frequency.
- Mention missing results if any.
- If you mention duration, say each phase lasted 30 seconds and the last 28 seconds were analysed.
- Do not diagnose or grade any medical condition.
- Do not make assumptions about the person's health.
- Keep the summary short and easy to understand.
''';
  }
}
