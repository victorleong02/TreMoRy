/// One live result from the device: the "R" message in docs/ble_protocol.md.
///
///   R,<seq>,<t_ms>,<freq_hz>,<rms_acc_mg>,<rms_gyro_dps>,<band_pct>,<tremor>,<severity>
///   e.g. R,152,76000,5.08,34.2,7.9,97,1,0
class TremorResult {
  final int seq;            // message counter; a gap means a lost message
  final int tMs;            // device time at the end of the analysis window (ms)
  final double freqHz;      // dominant frequency, only meaningful when tremor is true
  final double rmsAccMg;    // RMS of band-passed acceleration, milli-g
  final double rmsGyroDps;  // RMS of band-passed gyro, deg/s
  final int bandPct;        // tremor-band power / total power, 0-100 %
  final bool tremor;        // tremor detected in this window
  final int severity;       // 0 = not calibrated yet, otherwise 1-10
  final DateTime received;  // when the phone received it

  const TremorResult({
    required this.seq,
    required this.tMs,
    required this.freqHz,
    required this.rmsAccMg,
    required this.rmsGyroDps,
    required this.bandPct,
    required this.tremor,
    required this.severity,
    required this.received,
  });

  /// Parse one protocol line. Throws FormatException if it is not a valid R message.
  factory TremorResult.fromProtocol(String line) {
    final parts = line.trim().split(',');
    if (parts.length != 9 || parts[0] != 'R') {
      throw FormatException('Not a live result message', line);
    }
    return TremorResult(
      seq: int.parse(parts[1]),
      tMs: int.parse(parts[2]),
      freqHz: double.parse(parts[3]),
      rmsAccMg: double.parse(parts[4]),
      rmsGyroDps: double.parse(parts[5]),
      bandPct: int.parse(parts[6]),
      tremor: parts[7] == '1',
      severity: int.parse(parts[8]),
      received: DateTime.now(),
    );
  }
}