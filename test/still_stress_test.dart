// The score ranks today's still minutes against the wearer's own earlier days.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/still_stress.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';

const _t0 = 1750000200; // on a five-minute boundary

Substrate _sub(
  int minutes,
  int Function(int m) hr,
  bool Function(int m) moves, {
  bool accel = true,
}) {
  final n = minutes * 60;
  return Substrate(
    tsSec: [for (var i = 0; i < n; i++) _t0 + i],
    hr: [for (var i = 0; i < n; i++) hr(i ~/ 60)],
    rrTsMs: const [],
    rrMs: const [],
    ax: [
      for (var i = 0; i < n; i++)
        !accel
            ? 0
            : moves(i ~/ 60)
            ? .2 * (i % 2)
            : 0,
    ],
    ay: List.filled(n, 0),
    az: List.filled(n, accel ? 1 : 0),
    spo2Red: List.filled(n, 0),
    spo2Ir: List.filled(n, 0),
    skinTemp: List.filled(n, 0),
    skinContact: List.filled(n, 0),
    deviceFamily: 'gen4',
  );
}

List<Map<String, num>> _day(num hr, [int bins = 40]) => [
  for (var i = 0; i < bins; i++) {'t': _t0 + i * 300, 'v': hr + i % 5},
];

List<List<num>> _past(int days) => [
  for (var d = 0; d < days; d++) [for (final p in _day(70)) p['v']!],
];

void main() {
  test('only settled, still, awake stretches count', () {
    // Moving for the first 30 minutes, still after; asleep from 100 to 130.
    final s = _sub(160, (m) => m < 30 ? 120 : 70, (m) => m < 30);
    final got = stillHeart(s, _t0 + 6000, _t0 + 7800);
    expect(got.map((p) => p['v']).toSet(), {70});
    // Five minutes to settle after the movement stops.
    expect(got.first['t'], _t0 + 35 * 60);
    expect(
      got.any((p) => p['t']! >= _t0 + 6000 && p['t']! < _t0 + 7800),
      isFalse,
    );
  });

  test('without movement data nothing is called still', () {
    expect(
      stillHeart(_sub(60, (_) => 70, (_) => false, accel: false), 0, 0),
      isEmpty,
    );
  });

  test('a usual day scores 50, and the score follows the heart rate', () {
    int score(num hr) => stillStress(_day(hr), _past(6))['score'] as int;
    expect(score(70), 50);
    expect(score(72), greaterThan(60));
    expect(score(68), lessThan(40));
    expect(score(90), 100);
    expect(score(50), 0);
  });

  test('no score before five days or half an hour of sitting', () {
    final few = stillStress(_day(70), _past(4));
    expect(few['score'], isNull);
    expect(few['days_have'], 4);
    expect(few['points'], isEmpty);
    final short = stillStress(_day(70, 5), _past(6));
    expect(short['score'], isNull);
    expect(short['still_min'], 25);
  });

  test('strain at a minute of the day needs data close to it', () {
    int at(int h, int m) =>
        DateTime(2026, 3, 10, h, m).millisecondsSinceEpoch ~/ 1000;
    final curve = [
      {'t': at(8, 0), 'v': 1.0},
      {'t': at(12, 0), 'v': 5.0},
      {'t': at(18, 0), 'v': 9.0},
    ];
    expect(strainAtMinute(curve, 12 * 60 + 10), 5.0);
    expect(strainAtMinute(curve, 15 * 60), isNull);
    expect(strainAtMinute(curve, 7 * 60), isNull);
    // Recorded one time zone away: the curve begins the evening before.
    final before = DateTime(2026, 3, 9, 23).millisecondsSinceEpoch ~/ 1000;
    expect(
      strainAtMinute([
        {'t': before, 'v': 0.0},
        ...curve,
      ], 12 * 60 + 10),
      5.0,
    );
  });
}
