// Stress, from the band alone: how high the heart runs while the wearer is
// sitting quietly, against their own usual.
//
// Not from heart-rate variability. Awake, the wrist's beat timing breaks up
// with movement and WHOOP 4 says nothing about which beats to trust, so a
// daytime variability score would be mostly noise (see `_daytimeHrv`). Heart
// rate averaged over still minutes holds up.
//
// The scale is a rank, not a formula: 50 is the wearer's median still minute
// over the last weeks, 90 is higher than nine in ten of them. Nothing in it is
// tuned, and it cannot be compared between people. Coffee, a meal, heat and
// illness raise it too, and the screen says so.

import 'substrate.dart';

const int kStillBinSec = 300;

/// Movement in the five minutes before keeps a bin out too: the heart is still
/// coming down.
const int _settleSec = 300;

/// Change of the gravity vector between two seconds that counts as moving, in g.
const double _movingG = 0.05;

/// Typing and gesturing move the wrist too. On eight real days the heart rate
/// was level up to about four moving seconds in ten and climbed 12 to 25 bpm
/// above that, so that is where sitting ends. A stricter limit left most days
/// with nothing to score.
const double _maxMovingShare = 0.4;

const int kStressDaysNeeded = 5;
const int kStressDays = 30;

/// Still bins a day needs before it counts as a day of the wearer's usual, and
/// before today gets a score: half an hour.
const int kStressMinBins = 6;

/// Mean heart rate of every awake, settled five-minute bin: `[{t, v}]`.
List<Map<String, num>> stillHeart(Substrate s, int onsetSec, int offsetSec) {
  final hrSum = <int, int>{}, hrN = <int, int>{};
  final moving = <int, int>{}, pairs = <int, int>{};
  for (var i = 1; i < s.length; i++) {
    final t = s.tsSec[i], b = t ~/ kStillBinSec;
    if (s.hr[i] > 0) {
      hrSum[b] = (hrSum[b] ?? 0) + s.hr[i];
      hrN[b] = (hrN[b] ?? 0) + 1;
    }
    if (t - s.tsSec[i - 1] != 1) continue;
    // No reading is not stillness.
    if (!s.accelPresentAt(i) || !s.accelPresentAt(i - 1)) continue;
    final dx = s.ax[i] - s.ax[i - 1],
        dy = s.ay[i] - s.ay[i - 1],
        dz = s.az[i] - s.az[i - 1];
    pairs[b] = (pairs[b] ?? 0) + 1;
    if (dx * dx + dy * dy + dz * dz > _movingG * _movingG) {
      moving[b] = (moving[b] ?? 0) + 1;
    }
  }
  bool still(int b) =>
      (pairs[b] ?? 0) >= kStillBinSec ~/ 2 &&
      (moving[b] ?? 0) <= _maxMovingShare * pairs[b]!;
  final out = <Map<String, num>>[];
  for (final b in hrN.keys.toList()..sort()) {
    final from = b * kStillBinSec;
    if (offsetSec > onsetSec &&
        from + kStillBinSec > onsetSec &&
        from < offsetSec) {
      continue;
    }
    if (hrN[b]! < kStillBinSec ~/ 2) continue;
    if (![
      for (var k = 0; k <= _settleSec ~/ kStillBinSec; k++) b - k,
    ].every(still)) {
      continue;
    }
    out.add({'t': from, 'v': (hrSum[b]! / hrN[b]!).round()});
  }
  return out;
}

/// Today's still minutes ranked against [earlier] days, one list of still heart
/// rates per day, today not included.
Map<String, dynamic> stillStress(
  List<Map<String, num>> today,
  List<List<num>> earlier,
) {
  final days = [
    for (final d in earlier)
      if (d.length >= kStressMinBins) d,
  ];
  // Every day weighs the same, or one long day at a desk would be the usual.
  double rank(num v) {
    var sum = 0.0;
    for (final d in days) {
      var below = 0.0;
      for (final x in d) {
        if (x < v) below += 1;
        if (x == v) below += .5;
      }
      sum += below / d.length;
    }
    return 100 * sum / days.length;
  }

  final ready = days.length >= kStressDaysNeeded;
  final points = [
    if (ready)
      for (final p in today) {'t': p['t']!, 'v': rank(p['v']!)},
  ];
  return {
    'score': ready && today.length >= kStressMinBins
        ? (points.fold<double>(0, (a, p) => a + p['v']!) / points.length)
              .round()
        : null,
    'days_have': days.length,
    'days_need': kStressDaysNeeded,
    'still_min': today.length * kStillBinSec ~/ 60,
    'points': points,
  };
}
