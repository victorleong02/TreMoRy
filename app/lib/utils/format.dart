/// Shared text formatting for dates and durations.

String _two(int n) => n.toString().padLeft(2, '0');

/// 2026-12-02 14:05
String formatDateTime(DateTime d) =>
    '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';

/// "45 s" or "5 min 07 s"
String formatDuration(Duration d) {
  final minutes = d.inMinutes;
  final seconds = d.inSeconds % 60;
  return minutes > 0 ? '$minutes min ${_two(seconds)} s' : '$seconds s';
}

/// Stopwatch style: "00:07", "12:34", or "1:02:03" after an hour.
String formatClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return h > 0 ? '$h:${_two(m)}:${_two(s)}' : '${_two(m)}:${_two(s)}';
}

/// Shown wherever amplitudes in mg appear (clinic request, 9 Dec 2026).
const mgNote = 'mg = milli-g: thousandths of Earth\'s gravity '
    '(1 mg = 0.00981 m/s²). Not milligrams.';