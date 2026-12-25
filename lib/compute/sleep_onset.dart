// Lying still is not sleep. The detector opens the night where the wrist goes
// still, and the stager then finds "sleep" in the quiet minutes before the
// wearer has dropped off. On five nights recorded beside a second tracker the
// first sleep came 12 to 64 minutes too early.
//
// Sleep starts at the first ten minutes in which the wrist is still, the heart
// rate is steady, and it has come down to the level of the NEXT ninety minutes.
// Deliberately not the whole night's level: after alcohol, a late workout or
// with a fever the heart runs high for hours, and measuring against the night
// would call those hours awake.
//
// The window itself does not move: those minutes were spent in bed, and handing
// them back to the day would offer them to the nap detector.

import 'dart:math' as math;

import 'package:openstrap_analytics/onehz.dart' as ana;

const int _settleMin = 10;
const int _referenceMin = 90;

/// The most a night may be shortened. Nothing settled by then: leave it alone.
const int kMaxOnsetTrimMin = 90;
const double _maxMovingShare = .10;
const double _movingG = .01;
const double _maxHrSd = 4;
const double _hrOverReference = 1.10;
const int _minSecPerMin = 30;

/// Epoch second at which sleep starts inside [startSec, endSec), or null when
/// no settled stretch is found early enough. All lists share one time base.
int? settledSleepStart({
  required List<int> tsSec,
  required List<int> hr,
  required List<double> ax,
  required List<double> ay,
  required List<double> az,
  required bool Function(int) accelPresentAt,
  required int startSec,
  required int endSec,
}) {
  final minutes = math.min(
    (endSec - startSec) ~/ 60,
    kMaxOnsetTrimMin + _referenceMin,
  );
  if (minutes < _settleMin) return null;
  final beats = List.generate(minutes, (_) => <int>[]);
  final moving = List.filled(minutes, 0);
  final pairs = List.filled(minutes, 0);
  for (var i = 0; i < tsSec.length; i++) {
    final t = tsSec[i];
    if (t < startSec) continue;
    final m = (t - startSec) ~/ 60;
    if (m >= minutes) break;
    if (hr[i] > 0) beats[m].add(hr[i]);
    if (i == 0 || t - tsSec[i - 1] != 1) continue;
    if (!accelPresentAt(i) || !accelPresentAt(i - 1)) continue;
    final dx = ax[i] - ax[i - 1],
        dy = ay[i] - ay[i - 1],
        dz = az[i] - az[i - 1];
    pairs[m]++;
    if (math.sqrt(dx * dx + dy * dy + dz * dz) > _movingG) moving[m]++;
  }
  for (var m = 0; m + _settleMin <= minutes && m <= kMaxOnsetTrimMin; m++) {
    final h = [for (var k = m; k < m + _settleMin; k++) ...beats[k]];
    var mv = 0, pr = 0;
    for (var k = m; k < m + _settleMin; k++) {
      mv += moving[k];
      pr += pairs[k];
    }
    const need = _minSecPerMin * _settleMin;
    if (h.length < need || pr < need || mv > _maxMovingShare * pr) continue;
    final mean = h.reduce((a, b) => a + b) / h.length;
    var ss = 0.0;
    for (final x in h) {
      ss += (x - mean) * (x - mean);
    }
    if (math.sqrt(ss / h.length) > _maxHrSd) continue;
    final ref = [
      for (var k = m; k < math.min(minutes, m + _referenceMin); k++) ...beats[k],
    ]..sort();
    if (mean <= ref[ref.length ~/ 2] * _hrOverReference) {
      return startSec + m * 60;
    }
  }
  return null;
}

/// [s] with every sleeping second before [sleepStartSec] called awake, and the
/// totals counted again the way analytics' `segmentSleep` counts them.
ana.SleepSegmentation awakeUntil(ana.SleepSegmentation s, int sleepStartSec) {
  final on = s.window?.onsetMs;
  if (!s.present || on == null) return s;
  final cut = math.min(sleepStartSec - on ~/ 1000, s.stages4.length);
  if (cut <= 0 || !s.stages4.take(cut).any(_asleep)) return s;
  final four = [
    for (var i = 0; i < s.stages4.length; i++)
      i < cut && _asleep(s.stages4[i]) ? 'wake' : s.stages4[i],
  ];
  final first = four.indexWhere(_asleep);
  if (first < 0) return s;
  final last = four.lastIndexWhere(_asleep);
  var light = 0, deep = 0, rem = 0, wake = 0, waso = 0;
  var awakenings = 0, longest = 0, sleepRun = 0, wakeRun = 0;
  for (var i = 0; i < four.length; i++) {
    final x = four[i];
    if (x == 'light') light++;
    if (x == 'deep') deep++;
    if (x == 'rem') rem++;
    if (x == 'wake') wake++;
    sleepRun = _asleep(x) ? sleepRun + 1 : 0;
    longest = math.max(longest, sleepRun);
    if (x == 'wake' && i > first && i < last) {
      waso++;
      if (++wakeRun == ana.kSustainedAwakeningSec) awakenings++;
    } else {
      wakeRun = 0;
    }
  }
  final asleep = light + deep + rem;
  final observed = four.length - (s.unobservedSec ?? 0);
  return ana.SleepSegmentation(
    window: s.window,
    stages: [
      for (var i = 0; i < four.length; i++)
        i < cut ? ana.SleepStage.wake : s.stages[i],
    ],
    stages4: four,
    tstSec: asleep,
    wasoSec: waso,
    inBedSec: s.inBedSec,
    unobservedSec: s.unobservedSec,
    efficiencyPct: observed > 0 ? 100.0 * asleep / observed : 0,
    nremSec: light + deep,
    lightSec: light,
    deepSec: deep,
    remSec: rem,
    wakeSec: wake,
    sustainedAwakenings: awakenings,
    longestSleepRunSec: longest,
    confidence: s.confidence,
    absenceReason: s.absenceReason,
  );
}

bool _asleep(String x) => x == 'light' || x == 'deep' || x == 'rem';
