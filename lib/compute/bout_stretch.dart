/// The detector keeps only the hard part of a session. This widens each found
/// workout for as long as the heart stays raised on either side of it.
library;

import 'package:openstrap_analytics/onehz.dart' as ana;

/// Share of heart rate reserve that still counts as part of the session.
const kBoutEdgeShare = 0.30;

/// Quiet minutes allowed inside the widened part.
const kBoutDipMin = 3;

const _maxBoutSec = 3 * 3600;

List<ana.DetectedWorkout> stretchBouts(
  List<ana.DetectedWorkout> bouts, {
  required List<int> hrTs,
  required List<int> hrBpm,
  required int restingBpm,
  required int? maxBpm,
  List<ana.SavedWorkoutSpan> savedSpans = const [],
}) {
  if (bouts.isEmpty || maxBpm == null || maxBpm <= restingBpm) return bouts;
  final floor = restingBpm + kBoutEdgeShare * (maxBpm - restingBpm);
  final sum = <int, int>{}, n = <int, int>{};
  for (var i = 0; i < hrTs.length; i++) {
    final m = hrTs[i] ~/ 60;
    sum[m] = (sum[m] ?? 0) + hrBpm[i];
    n[m] = (n[m] ?? 0) + 1;
  }
  bool taken(int m) =>
      savedSpans.any((s) => m * 60 < s.endSec && (m + 1) * 60 > s.startSec);

  /// The furthest raised minute reachable from [from] going [step].
  int reach(int from, int step) {
    var last = from, quiet = 0;
    for (var m = from + step; quiet <= kBoutDipMin; m += step) {
      if ((m - from).abs() * 60 > _maxBoutSec || taken(m)) break;
      final count = n[m];
      // Nothing recorded is not a dip: the session is not guessed across it.
      if (count == null) break;
      if (sum[m]! / count >= floor) {
        last = m;
        quiet = 0;
      } else {
        quiet++;
      }
    }
    return last;
  }

  final sorted = [...bouts]..sort((a, b) => a.startSec.compareTo(b.startSec));
  final spans = <(int, int)>[];
  for (final b in sorted) {
    final first = reach(b.startSec ~/ 60, -1);
    final last = reach((b.endSec - 1) ~/ 60, 1);
    var start = first * 60 < b.startSec ? first * 60 : b.startSec;
    var end = (last + 1) * 60 > b.endSec ? (last + 1) * 60 : b.endSec;
    if (first == b.startSec ~/ 60) start = b.startSec;
    if (last == (b.endSec - 1) ~/ 60) end = b.endSec;
    if (spans.isNotEmpty && start <= spans.last.$2) {
      final a = spans.removeLast();
      start = a.$1 < start ? a.$1 : start;
      end = a.$2 > end ? a.$2 : end;
    }
    spans.add((start, end));
  }
  return [
    for (final (start, end) in spans)
      () {
        var total = 0, count = 0, peak = 0;
        for (var i = 0; i < hrTs.length; i++) {
          if (hrTs[i] < start || hrTs[i] > end) continue;
          total += hrBpm[i];
          count++;
        }
        for (final b in sorted) {
          if (b.startSec >= start && b.endSec <= end && b.peakBpm > peak) {
            peak = b.peakBpm;
          }
        }
        return ana.DetectedWorkout(
          startSec: start,
          endSec: end,
          avgBpm: count == 0 ? sorted.first.avgBpm : (total / count).round(),
          peakBpm: peak,
          durationMin: (end - start) ~/ 60,
          sport: sorted.firstWhere((b) => b.startSec >= start).sport,
        );
      }(),
  ];
}
