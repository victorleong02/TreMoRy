import 'package:flutter_test/flutter_test.dart';
import 'package:tremortrack/models/session_record.dart';
import 'package:tremortrack/models/tremor_result.dart';

TremorResult _r(int seq, bool tremor, double freq, double rms) => TremorResult(
      seq: seq,
      tMs: seq * 500,
      freqHz: freq,
      rmsAccMg: rms,
      rmsGyroDps: 0,
      bandPct: tremor ? 95 : 20,
      tremor: tremor,
      severity: 0,
      received: DateTime(2026, 12, 2),
    );

void main() {
  test('summary of a short session', () {
    final s = MonitoringSummary.fromResults([
      _r(0, false, 9.0, 3),
      _r(1, true, 5.0, 30),
      _r(2, true, 6.0, 40),
      _r(3, false, 8.0, 3),
      _r(5, true, 7.0, 50), // seq 4 missing -> 1 lost
    ]);
    expect(s.windows, 5);
    expect(s.tremorWindows, 3);
    expect(s.percentTremor, 60);
    expect(s.episodes, 2);
    expect(s.lost, 1);
    expect(s.medianFreqHz, 6.0); // median of 5, 6, 7
    expect(s.meanTremorRmsMg, 40.0); // mean of 30, 40, 50
    expect(s.maxRmsMg, 50.0);
  });

  test('empty session', () {
    final s = MonitoringSummary.fromResults([]);
    expect(s.windows, 0);
    expect(s.percentTremor, 0);
    expect(s.medianFreqHz, isNull);
    expect(s.meanTremorRmsMg, isNull);
  });
}