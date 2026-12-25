// What Apple Health is told about HRV and energy: real readings at real times,
// on the scale other writers use.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' show rsaRespRate;
import 'package:openstrap_edge/compute/onehz_pipeline.dart';
import 'package:openstrap_edge/health/health_energy_buckets.dart';
import 'package:openstrap_edge/health/health_export.dart';

/// [minutes] of ~1 s beats whose SDNN is [sdnn] in every 5-minute window.
(List<double>, List<double>) _beats(int minutes, double sdnn, {int from = 0}) {
  final nn = <double>[], t = <double>[];
  var clock = from * 60000.0;
  final end = (from + minutes) * 60000.0;
  for (var i = 0; clock < end - 1100; i++) {
    final v = 1000 + (i.isEven ? sdnn : -sdnn);
    clock += v;
    nn.add(v);
    t.add(clock);
  }
  return (nn, t);
}

void main() {
  const origin = 1790000000000.0;

  group('sdnnWindows', () {
    test('tracks the injected variability, window by window', () {
      for (final sdnn in [15.0, 40.0, 90.0]) {
        final (nn, t) = _beats(30, sdnn);
        final w = sdnnWindows(nn, t, origin);
        expect(w, hasLength(6));
        for (final r in w) {
          expect(r['v'], closeTo(sdnn, sdnn * 0.02));
        }
      }
    });

    test('slow drift across the night does not inflate a window', () {
      final nn = <double>[], t = <double>[];
      var clock = 0.0;
      for (var i = 0; clock < 8 * 3600000; i++) {
        final v =
            1000 + 150 * math.sin(clock / 5e6) + (i.isEven ? 30.0 : -30.0);
        clock += v;
        nn.add(v);
        t.add(clock);
      }
      final w = [for (final r in sdnnWindows(nn, t, origin)) r['v']!];
      expect(w.reduce((a, b) => a + b) / w.length, closeTo(30, 2));
    });

    test('readings carry the time they were taken, and a gap stays a gap', () {
      final (a, ta) = _beats(5, 40);
      final (b, tb) = _beats(5, 40, from: 15);
      final (c, tc) = _beats(2, 40, from: 20); // 2 of 5 minutes: not enough
      final w = sdnnWindows([...a, ...b, ...c], [...ta, ...tb, ...tc], origin);
      expect([for (final r in w) r['t']], [1790000000, 1790000000 + 900]);
    });

    test('no clock, no readings', () {
      final (nn, t) = _beats(30, 40);
      expect(sdnnWindows(nn, t, null), isEmpty);
    });
  });

  test('a dropout does not draw a spike on the HRV curve', () {
    // steady 1200 ms beats, a two-minute hole, then steady 700 ms beats: the
    // only big "difference" is between two beats two minutes apart.
    const t0 = 1790000000;
    final rr = <double>[], ts = <double>[];
    var clock = t0 * 1000.0;
    void run(int n, double mean) {
      for (var i = 0; i < n; i++) {
        final v = mean + (i.isEven ? 5.0 : -5.0);
        clock += v;
        rr.add(v);
        ts.add(clock);
      }
    }

    run(1200, 1200);
    clock += 120000;
    run(1500, 700);
    final secs = [for (var i = 0; i < 2520; i++) t0 + i];
    final bundle = deriveDayBundle(
      DayBundleInput(
        date: '2026-09-21',
        dayTsSec: secs,
        dayHr: List.filled(secs.length, 65),
        sleepTsSec: secs,
        sleepHr: List.filled(secs.length, 65),
        sleepRrTsMs: ts,
        sleepRrMs: rr,
        sleepSkinTemp: List.filled(secs.length, 0),
        sleepJson: {
          'tst_sec': secs.length,
          'in_bed_sec': secs.length,
          'window': {'onset_ms': t0 * 1000, 'offset_ms': (t0 + 2520) * 1000},
        },
        hypnoStages: List.filled(secs.length, 'nrem'),
        sleepOnsetSec: t0,
        sleepOffsetSec: t0 + 2520,
        profile: const {
          'age': 35,
          'sex': 'm',
          'weight_kg': 75,
          'height_cm': 178,
        },
        deviceFamily: 'gen4',
      ).toJson(),
    );
    final curve = ((bundle['series'] as Map)['hrv_timeline'] as List)
        .cast<Map>();
    expect(curve, isNotEmpty);
    for (final p in curve) {
      expect(p['v'], lessThan(20)); // ~30 when the hole is differenced
    }
  });

  group('quietRr', () {
    // A still wrist gives neighbouring beats close together; a moving one gives
    // scatter across the whole plausible range.
    final rnd = math.Random(7);
    final rr = <double>[], ts = <double>[];
    var clock = 0.0;
    void add(double untilMin, double Function() beat) {
      while (clock < untilMin * 60000) {
        final v = beat();
        clock += v;
        rr.add(v);
        ts.add(clock);
      }
    }

    add(10, () => 400 + rnd.nextDouble() * 1400);
    add(40, () => 1000 + 40 * math.sin(clock / 2000) + rnd.nextDouble() * 30);

    test('drops the stretches with no pulse and keeps every other beat', () {
      final (keptRr, keptTs) = quietRr(rr, ts);
      expect(keptTs.first, greaterThan(9.5 * 60000));
      expect(keptTs.length, greaterThan(rr.length * 0.6));
      expect(keptRr.every((v) => (v - 1000).abs() < 100), isTrue);
    });

    test('a clean night is returned untouched', () {
      final (keptRr, keptTs) = quietRr(rr, ts);
      final again = quietRr(keptRr, keptTs);
      expect(again.$1.length, greaterThan(keptRr.length * 0.95));
    });

    test('nothing but scatter leaves nothing', () {
      final n = ts.indexWhere((t) => t > 9.9 * 60000);
      expect(quietRr(rr.sublist(0, n), ts.sublist(0, n)).$1, isEmpty);
    });
  });

  test('removed stretches do not cost the night its breathing rate', () {
    // A 53 bpm sleeper with a third of the night removed, breathing at several
    // different rates: each one must come back, not just one that happens to fit.
    for (final brpm in [10.5, 12.0, 15.0, 18.0]) {
      final nn = <double>[], ts = <double>[];
      var clock = 0.0;
      while (clock < 3 * 3600000) {
        clock += 1130 + 45 * math.sin(2 * math.pi * brpm / 60000 * clock);
        final block = clock ~/ 300000;
        if (block % 3 == 1) continue;
        nn.add(
          ts.isEmpty
              ? 1130
              : clock - (ts.last > clock - 2000 ? ts.last : clock - 1130),
        );
        ts.add(clock);
      }
      expect(rsaRespRate(nn, ts, artifactFraction: 0).present, isFalse);
      final r = rsaRespRate(nn, closeBeatGaps(nn, ts), artifactFraction: 0);
      expect(r.present, isTrue, reason: r.note);
      expect(r.value!.brpm, closeTo(brpm, 0.5));
    }
  });

  group('healthHrvSamples', () {
    final mid = DateTime(2026, 11, 2, 3);
    final bundle = <String, dynamic>{
      'scalars': {'rmssd': 55.0, 'sdnn': 140.0},
      'clinical': {
        'hrv_time': {
          'value': {'sdnn_ms': 140.0, 'sdnn_index_ms': 62.0},
        },
      },
      'series': {
        'sdnn_5min': [
          {'t': 1790000000, 'v': 58.0},
          {'t': 1790000300, 'v': 66.0},
        ],
      },
    };

    test('Apple gets each reading over its own five minutes', () {
      final s = healthHrvSamples(bundle, isApple: true, midpoint: mid);
      expect([for (final r in s) r.value], [58.0, 66.0]);
      expect(s.first.start.millisecondsSinceEpoch, 1790000000000);
      expect(s.first.end.difference(s.first.start).inMinutes, 5);
    });

    test('a night whose windows were all too thin sends nothing', () {
      final thin = {
        ...bundle,
        'series': {'sdnn_5min': <Object>[]},
      };
      expect(healthHrvSamples(thin, isApple: true, midpoint: mid), isEmpty);
    });

    test('an older day falls back to the 5-minute mean, never whole-night', () {
      final old = {...bundle}..remove('series');
      final s = healthHrvSamples(old, isApple: true, midpoint: mid);
      expect(s.single.value, 62.0);
      expect(s.single.start, mid);
      expect(
        healthHrvSamples(
          {
            'scalars': {'rmssd': 55.0, 'sdnn': 140.0},
          },
          isApple: true,
          midpoint: mid,
        ),
        isEmpty,
      );
    });

    test('Android gets RMSSD', () {
      final s = healthHrvSamples(bundle, isApple: false, midpoint: mid);
      expect(s.single.value, 55.0);
    });
  });

  test('neighbouring nights never clear each other', () {
    Map<String, dynamic> night(DateTime on, DateTime off) => {
      'sleep': {
        'window': {
          'value': {
            'onset_ms': on.millisecondsSinceEpoch,
            'offset_ms': off.millisecondsSinceEpoch,
          },
        },
      },
    };
    final a = hrvRewriteWindow(
      night(DateTime(2026, 11, 1, 23), DateTime(2026, 11, 2, 7)),
      DateTime(2026, 11, 2),
    );
    final b = hrvRewriteWindow(
      night(DateTime(2026, 11, 2, 22), DateTime(2026, 11, 3, 7)),
      DateTime(2026, 11, 3),
    );
    expect(a.start.isAfter(DateTime(2026, 11, 1, 23)), isFalse);
    expect(a.end.isAfter(b.start), isFalse);
  });

  group('energyBuckets', () {
    final start = DateTime(2026, 11, 2);
    final end = DateTime(2026, 11, 3);

    test('keeps the total, follows effort, and stays out of the future', () {
      final now = DateTime(2026, 11, 2, 18);
      final b = energyBuckets(
        totalKcal: 600,
        dayStart: start,
        dayEnd: end,
        now: now,
        hourlyHr: [for (var h = 0; h < 24; h++) h == 10 ? 140.0 : 65.0],
        restingHr: 55,
      );
      expect(b.fold(0.0, (a, x) => a + x.kcal), closeTo(600, 0.01));
      expect(b.any((x) => x.end.isAfter(now)), isFalse);
      final peak = b.reduce((a, x) => x.kcal > a.kcal ? x : a);
      expect(peak.start.hour, 10);
    });
  });
}
