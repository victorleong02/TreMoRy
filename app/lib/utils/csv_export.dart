import '../models/phase_result.dart';
import '../models/tremor_result.dart';

/// Builds CSV text for exported sessions.
/// Pure functions (no files, no phone features), so they can be unit-tested.
/// Lines starting with '#' are metadata; in Python: pandas.read_csv(path, comment='#').

const csvFormatVersion = 1;

/// Remove characters that would break a CSV line or a file name.
String _clean(String s) => s.replaceAll(RegExp(r'[\r\n,]'), ' ').trim();

String _two(int n) => n.toString().padLeft(2, '0');

/// e.g. V01_2026-12-02_1405_monitoring.csv ("session" if no volunteer code)
String csvFileName({
  required String label,
  required DateTime startedAt,
  required String kind,
}) {
  final safe = label.trim().isEmpty
      ? 'session'
      : label.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final d = startedAt;
  return '${safe}_${d.year}-${_two(d.month)}-${_two(d.day)}_${_two(d.hour)}${_two(d.minute)}_$kind.csv';
}

String monitoringCsv({
  required DateTime startedAt,
  required DateTime endedAt,
  required String label,
  required List<TremorResult> results,
}) {
  final b = StringBuffer()
    ..writeln('# TremorTrack export, format $csvFormatVersion')
    ..writeln('# kind: monitoring')
    ..writeln('# volunteer: ${_clean(label)}')
    ..writeln('# started: ${startedAt.toIso8601String()}')
    ..writeln('# ended: ${endedAt.toIso8601String()}')
    ..writeln('# units: freq Hz, rms_acc milli-g, rms_gyro deg/s, band percent; '
        't_s = seconds from first result')
    ..writeln('t_s,t_ms,seq,freq_hz,rms_acc_mg,rms_gyro_dps,band_pct,tremor,severity');

  final t0 = results.isEmpty ? 0 : results.first.tMs;
  for (final r in results) {
    b.writeln([
      ((r.tMs - t0) / 1000).toStringAsFixed(1),
      r.tMs,
      r.seq,
      r.freqHz.toStringAsFixed(2),
      r.rmsAccMg.toStringAsFixed(1),
      r.rmsGyroDps.toStringAsFixed(1),
      r.bandPct,
      r.tremor ? 1 : 0,
      r.severity,
    ].join(','));
  }
  return b.toString();
}

String testCsv({
  required DateTime testedAt,
  required String label,
  required List<PhaseResult> phases,
}) {
  final b = StringBuffer()
    ..writeln('# TremorTrack export, format $csvFormatVersion')
    ..writeln('# kind: test')
    ..writeln('# volunteer: ${_clean(label)}')
    ..writeln('# tested: ${testedAt.toIso8601String()}')
    ..writeln('# units: freq Hz, rms_acc milli-g, peak_power arbitrary, stability percent, valid seconds')
    ..writeln('phase,mean_freq_hz,rms_acc_mg,peak_power,stability_pct,valid_s');

  for (final p in phases) {
    b.writeln([
      p.phase.name, // rest, flex, ext
      p.meanFreqHz.toStringAsFixed(2),
      p.rmsAccMg.toStringAsFixed(1),
      p.peakPower.toStringAsFixed(1),
      p.stabilityPct.toStringAsFixed(1),
      p.validS.toStringAsFixed(1),
    ].join(','));
  }
  return b.toString();
}