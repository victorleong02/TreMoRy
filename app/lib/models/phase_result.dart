/// TEST_RESULT message from docs/ble_protocol.md section 7:
///   `H,<phase>,<mean_freq_hz>,<rms_acc_mg>,<peak_power>,<stability_pct>,<valid_s>`
///   e.g. `H,FLEX,5.12,41.7,20.3,8.4,8.0`

enum TestPhase {
  rest('Rest'),
  flex('Flexion'),
  ext('Extension'),
  // Cup test (protocol v3)
  empty('Empty hand'),
  cup('Cup in front'),
  mouth('Cup near mouth');

  const TestPhase(this.label);
  final String label;
}

class PhaseResult {
  final TestPhase phase;
  final double meanFreqHz;    // mean dominant frequency over the analysed part
  final double rmsAccMg;      // mean RMS amplitude, milli-g
  final double peakPower;     // mean spectral peak height, arbitrary units
  final double stabilityPct;  // variation of RMS (std / mean x 100); lower = steadier
  final double validS;        // seconds actually analysed
  
  /// Same 15 mg minimum as the detection rule (tremor.py DETECT_MIN_RMS_G).
  /// Below it the "mean frequency" is only the loudest bit of sensor noise.
  static const minTremorMg = 15.0;
  bool get hasTremorAmplitude => rmsAccMg >= minTremorMg;

  const PhaseResult({
    required this.phase,
    required this.meanFreqHz,
    required this.rmsAccMg,
    required this.peakPower,
    required this.stabilityPct,
    required this.validS,
  });

  factory PhaseResult.fromProtocol(String line) {
    final p = line.trim().split(',');
    if (p.length != 7 || p[0] != 'H') {
      throw FormatException('Not a phase result message', line);
    }
    final phase = switch (p[1]) {
      'REST' => TestPhase.rest,
      'FLEX' => TestPhase.flex,
      'EXT' => TestPhase.ext,
      'EMPTY' => TestPhase.empty,
      'CUP' => TestPhase.cup,
      'MOUTH' => TestPhase.mouth,
      _ => throw FormatException('Unknown phase', line),
    };
    return PhaseResult(
      phase: phase,
      meanFreqHz: double.parse(p[2]),
      rmsAccMg: double.parse(p[3]),
      peakPower: double.parse(p[4]),
      stabilityPct: double.parse(p[5]),
      validS: double.parse(p[6]),
    );
  }

  String get label => phase.label;
}
