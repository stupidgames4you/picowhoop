// The day's strain after each waking minute, never lower than it already was.
//
// The score prices the load earned above a quiet-waking allowance that grows
// with every minute awake, so a quiet afternoon used to take back what a busy
// morning had earned, down to zero. Effort already made does not get undone:
// the day keeps the highest point it reached.

import 'dart:math' as math;

import 'package:openstrap_analytics/onehz.dart' as ana;

List<double> strainSoFar(
  List<double> perMinuteHr, {
  required double? restingHr,
  required double? maxHr,
  required bool female,
}) {
  if (restingHr == null || maxHr == null || maxHr <= restingHr) return const [];
  final reserve = maxHr - restingHr;
  var trimp = 0.0;
  var peak = 0.0;
  final out = <double>[];
  for (final hr in perMinuteHr) {
    final hrr = ((hr - restingHr) / reserve).clamp(0.0, 1.0);
    // The one shared weighting factor, so this and the day's TRIMP agree.
    trimp += hrr * ana.StrainScorer.banisterY(hrr, female: female);
    peak = math.max(
      peak,
      ana.strainScore(
        trimp,
        wakeMinutes: out.length + 1.0,
        // Reference level, not this user's (edge#226).
        quietHrr: ana.quietWakingHrr,
        female: female,
      ),
    );
    out.add(peak);
  }
  return out;
}
