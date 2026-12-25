// A night still going at local midnight is one night. The search for a day's
// sleep stops at that day's midnight, so the first half used to look like a
// sleep that ended at 23:59 and was scored on that day, then again, whole, on
// the next. An early bedtime or a change of time zone is enough.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/onehz_pipeline.dart';
import 'package:openstrap_edge/compute/substrate.dart';

int _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 3, day, hour, minute).millisecondsSinceEpoch ~/ 1000;

/// Awake from [from] to [to] except between [asleep] and [awake].
Substrate _record(int from, int to, int asleep, int awake) {
  final ts = <int>[], hr = <int>[];
  final ax = <double>[], ay = <double>[], az = <double>[];
  for (var t = from; t < to; t++) {
    final sleeping = t >= asleep && t < awake;
    ts.add(t);
    hr.add(sleeping ? 52 + (t ~/ 40) % 4 : 82 + (t ~/ 7) % 9);
    final tilt = sleeping ? (t ~/ 2400) % 2 * .05 : (t ~/ 5) % 7 * .12;
    ax.add(tilt);
    ay.add(sleeping ? .1 : (t ~/ 11) % 5 * .15);
    az.add(1 - tilt);
  }
  final n = ts.length;
  return Substrate(
    tsSec: ts,
    hr: hr,
    rrTsMs: const [],
    rrMs: const [],
    ax: ax,
    ay: ay,
    az: az,
    spo2Red: List.filled(n, 0),
    spo2Ir: List.filled(n, 0),
    skinTemp: List.filled(n, 3000),
    skinContact: List.filled(n, 0),
    deviceFamily: 'gen4',
  );
}

void main() {
  for (final (name, asleep, awake) in [
    ('an early night', _at(10, 20), _at(11, 5)),
    ('a night that ends soon after midnight', _at(10, 15), _at(11, 0, 40)),
  ]) {
    test('$name is scored only on the day it ends', () {
      final days = {
        for (final d in calendarDays(
          _record(_at(10, 8), _at(11, 14), asleep, awake),
        ))
          d.date: d,
      };
      expect(days['2026-03-10']!.hasSleep, isFalse);
      final night = days['2026-03-11']!;
      expect(night.hasSleep, isTrue);
      expect(night.sleep.window!.offsetMs! ~/ 1000, closeTo(awake, 20 * 60));
    });
  }

  test('a sleep that really ends just before midnight stays on its day', () {
    final days = {
      for (final d in calendarDays(
        _record(_at(10, 8), _at(11, 14), _at(10, 18), _at(10, 23, 30)),
      ))
        d.date: d,
    };
    expect(days['2026-03-10']!.hasSleep, isTrue);
    expect(days['2026-03-11']!.hasSleep, isFalse);
  });

  test('a few beats between dropouts are not a five-minute HRV window', () {
    final rr = <double>[], ts = <double>[];
    var t = 0.0;
    while (t < 300000) {
      t += 1000;
      rr.add(1000);
      ts.add(t - 1);
    }
    for (var i = 0; i < 10; i++) {
      rr.add(1000);
      ts.add(400000.0 + i * 1000);
    }
    final (keptRr, keptTs) = denseRrWindows(rr, ts, startSec: 0);
    expect(keptRr.length, inInclusiveRange(299, 300));
    expect(keptTs.last, lessThan(300000));
  });
}
