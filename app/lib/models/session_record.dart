import 'tremor_result.dart';

enum SessionKind { monitoring, test, cupTest }

/// One saved session (one row of the `sessions` table).
class SessionRecord {
  final int id;
  final SessionKind kind;
  final DateTime startedAt;
  final DateTime endedAt;
  final String label; // volunteer code, e.g. V01 (no names)

  const SessionRecord({
    required this.id,
    required this.kind,
    required this.startedAt,
    required this.endedAt,
    required this.label,
  });

  Duration get duration => endedAt.difference(startedAt);
}

/// Session-level numbers, calculated from the saved live results.
class MonitoringSummary {
  final int windows;           // number of results (one per 0.5 s)
  final int tremorWindows;     // results with tremor = 1
  final int episodes;          // 0 -> 1 changes of the tremor flag
  final int lost;              // messages missing according to seq gaps
  final double? medianFreqHz;  // median frequency over tremor windows (null if none)
  final double? meanTremorRmsMg; // mean amplitude over tremor windows (null if none)
  final double maxRmsMg;       // largest amplitude in the session

  const MonitoringSummary({
    required this.windows,
    required this.tremorWindows,
    required this.episodes,
    required this.lost,
    required this.medianFreqHz,
    required this.meanTremorRmsMg,
    required this.maxRmsMg,
  });

  double get percentTremor => windows == 0 ? 0 : 100 * tremorWindows / windows;

  factory MonitoringSummary.fromResults(List<TremorResult> results) {
    var tremorWindows = 0;
    var episodes = 0;
    var lost = 0;
    var prevTremor = false;
    int? lastSeq;
    var maxRms = 0.0;
    final tremorFreqs = <double>[];
    final tremorRms = <double>[];

    for (final r in results) {
      if (lastSeq != null && r.seq > lastSeq + 1) lost += r.seq - lastSeq - 1;
      lastSeq = r.seq;

      if (r.tremor) {
        tremorWindows++;
        if (!prevTremor) episodes++;
        tremorFreqs.add(r.freqHz);
        tremorRms.add(r.rmsAccMg);
      }
      prevTremor = r.tremor;
      if (r.rmsAccMg > maxRms) maxRms = r.rmsAccMg;
    }

    // Median, not mean: averaging two different tremors (e.g. 5 and 8 Hz)
    // would give a frequency that never happened.
    double? median;
    if (tremorFreqs.isNotEmpty) {
      tremorFreqs.sort();
      final mid = tremorFreqs.length ~/ 2;
      median = tremorFreqs.length.isOdd
          ? tremorFreqs[mid]
          : (tremorFreqs[mid - 1] + tremorFreqs[mid]) / 2;
    }

    return MonitoringSummary(
      windows: results.length,
      tremorWindows: tremorWindows,
      episodes: episodes,
      lost: lost,
      medianFreqHz: median,
      meanTremorRmsMg:
          tremorRms.isEmpty ? null : tremorRms.reduce((a, b) => a + b) / tremorRms.length,
      maxRmsMg: maxRms,
    );
  }
}