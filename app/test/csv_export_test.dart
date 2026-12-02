import 'package:flutter_test/flutter_test.dart';
import 'package:tremortrack/models/phase_result.dart';
import 'package:tremortrack/models/tremor_result.dart';
import 'package:tremortrack/utils/csv_export.dart';

TremorResult _r(int seq, int tMs, bool tremor) => TremorResult(
      seq: seq,
      tMs: tMs,
      freqHz: 5.08,
      rmsAccMg: 34.2,
      rmsGyroDps: 7.9,
      bandPct: 97,
      tremor: tremor,
      severity: 0,
      received: DateTime(2026, 12, 2),
    );

/// Data lines only (metadata '#' lines removed).
List<String> _data(String csv) =>
    csv.trim().split('\n').where((l) => !l.startsWith('#')).toList();

void main() {
  test('file name uses a safe volunteer code', () {
    expect(
      csvFileName(label: 'V 01/x', startedAt: DateTime(2026, 12, 2, 14, 5), kind: 'test'),
      'V_01_x_2026-12-02_1405_test.csv',
    );
    expect(
      csvFileName(label: '', startedAt: DateTime(2026, 12, 2, 9, 7), kind: 'monitoring'),
      'session_2026-12-02_0907_monitoring.csv',
    );
  });

  test('monitoring CSV: metadata, header, one row per result', () {
    final csv = monitoringCsv(
      startedAt: DateTime(2026, 12, 2, 14, 5),
      endedAt: DateTime(2026, 12, 2, 14, 6),
      label: 'V01',
      results: [_r(10, 5000, true), _r(11, 5500, false)],
    );
    expect(csv, contains('# volunteer: V01'));
    final lines = _data(csv);
    expect(lines[0], 't_s,t_ms,seq,freq_hz,rms_acc_mg,rms_gyro_dps,band_pct,tremor,severity');
    expect(lines[1], '0.0,5000,10,5.08,34.2,7.9,97,1,0');
    expect(lines[2], '0.5,5500,11,5.08,34.2,7.9,97,0,0');
    expect(lines.length, 3);
  });

  test('test CSV: one row per phase', () {
    final csv = testCsv(
      testedAt: DateTime(2026, 12, 2, 14, 10),
      label: 'V02',
      phases: const [
        PhaseResult(phase: TestPhase.rest, meanFreqHz: 4.2, rmsAccMg: 3.1,
            peakPower: 0.1, stabilityPct: 12, validS: 10),
        PhaseResult(phase: TestPhase.flex, meanFreqHz: 5.08, rmsAccMg: 34.5,
            peakPower: 20.3, stabilityPct: 8.4, validS: 8),
      ],
    );
    final lines = _data(csv);
    expect(lines[0], 'phase,mean_freq_hz,rms_acc_mg,peak_power,stability_pct,valid_s');
    expect(lines[1], 'rest,4.20,3.1,0.1,12.0,10.0');
    expect(lines[2], 'flex,5.08,34.5,20.3,8.4,8.0');
  });
}