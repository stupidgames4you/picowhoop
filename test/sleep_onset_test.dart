// Lying still before sleep is not sleep, and a heart that runs high all evening
// must not turn real sleep into wake.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:openstrap_edge/compute/sleep_onset.dart';

/// Awake but mostly still for [awakeMin], then asleep. [hot] is added to the
/// sleeping heart rate and fades over four hours.
int? _start({
  required int awakeMin,
  double hot = 0,
  bool settles = true,
  bool accel = true,
}) {
  const n = 5 * 3600;
  final hr = <int>[], ax = <double>[];
  for (var i = 0; i < n; i++) {
    final awake = !settles || i < awakeMin * 60;
    hr.add(awake
        ? 66 + (i ~/ 30) % 12
        : (52 * (1 + hot * (1 - i / 14400).clamp(0, 1))).round() + (i ~/ 60) % 2);
    // Awake: the wrist shifts in one second out of four.
    ax.add(awake && i % 8 < 2 ? .03 * (i % 2) : 0);
  }
  return settledSleepStart(
    tsSec: List.generate(n, (i) => i),
    hr: hr,
    ax: ax,
    ay: List.filled(n, 0),
    az: List.filled(n, 1),
    accelPresentAt: (_) => accel,
    startSec: 0,
    endSec: n,
  );
}

ana.SleepSegmentation _night(List<String> four) => ana.SleepSegmentation(
      window: ana.SleepWindow(
        onsetIdx: 0,
        offsetIdx: four.length,
        onsetMs: 1000000,
        offsetMs: 1000000 + four.length * 1000,
        immobile: const [],
        immobileUnknown: const [],
        zAngleDeg: const [],
        sptSec: four.length,
      ),
      stages: [
        for (final x in four)
          x == 'light' || x == 'deep'
              ? ana.SleepStage.nrem
              : x == 'rem'
                  ? ana.SleepStage.rem
                  : ana.SleepStage.wake,
      ],
      stages4: four,
      tstSec: null,
      wasoSec: null,
      inBedSec: four.length,
      unobservedSec: four.where((x) => x == 'unobserved').length,
      efficiencyPct: null,
      nremSec: null,
      lightSec: null,
      deepSec: null,
      remSec: null,
      wakeSec: null,
      sustainedAwakenings: null,
      longestSleepRunSec: null,
      confidence: .5,
    );

void main() {
  for (final m in [0, 20, 45, 70]) {
    test('sleep starts when the wearer settles, $m minutes in', () {
      expect(_start(awakeMin: m)! / 60, closeTo(m, 2));
    });
  }

  for (final hot in [.1, .2, .3]) {
    test('a heart ${(hot * 100).round()}% high early on costs no sleep', () {
      expect(_start(awakeMin: 0, hot: hot)! / 60, lessThanOrEqualTo(2));
    });
  }

  test('a night that settles too late, never, or without movement data', () {
    expect(_start(awakeMin: 130), isNull);
    expect(_start(awakeMin: 0, settles: false), isNull);
    expect(_start(awakeMin: 20, accel: false), isNull);
  });

  test('the minutes before are awake, in bed, and nothing else changes', () {
    final before = _night([
      ...List.filled(600, 'rem'),
      ...List.filled(60, 'unobserved'),
      ...List.filled(3000, 'light'),
      ...List.filled(400, 'wake'),
      ...List.filled(1000, 'deep'),
    ]);
    final after = awakeUntil(before, 1000 + 660);
    expect(after.window, same(before.window));
    expect(after.inBedSec, 5060);
    expect(after.tstSec, 4000);
    expect((after.lightSec, after.deepSec, after.remSec), (3000, 1000, 0));
    expect((after.wakeSec, after.wasoSec), (1000, 400));
    expect(after.sustainedAwakenings, 1);
    expect(after.longestSleepRunSec, 3000);
    expect(after.efficiencyPct, closeTo(80, .001));
    expect(after.stages4[630], 'unobserved');
    expect(after.stages4.skip(660), before.stages4.skip(660));
    expect(after.stages.length, before.stages.length);
  });

  test('a start at or before the window changes nothing', () {
    final s = _night(List.filled(1200, 'light'));
    expect(awakeUntil(s, 1000), same(s));
    expect(awakeUntil(s, 900), same(s));
  });
}
