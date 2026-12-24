import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/live_hr_window.dart';

void main() {
  test('selects by timestamps rather than sample count', () {
    final now = DateTime.fromMillisecondsSinceEpoch(100000);
    final samples = <({int at, int hr})>[
      (at: 100000 - 15 * 60 * 1000, hr: 60),
      (at: 100000 - 10 * 60 * 1000, hr: 62),
      (at: 100000 - 1000, hr: 64),
      (at: 100001, hr: 80),
    ];
    expect(
      selectLiveHrWindow(
        samples,
        now: now,
        window: const Duration(minutes: 15),
      ),
      [60, 62, 64],
    );
  });

  test('merge prefers foreground over stored at the same timestamp', () {
    final now = DateTime.fromMillisecondsSinceEpoch(3_600_000);
    final merged = mergeLiveHrWindow(
      foreground: [(at: 3_599_000, hr: 72)],
      storedSec: [
        {'rec_ts': 3599, 'hr': 60},
        {'rec_ts': 3600, 'hr': 65},
      ],
      now: now,
      window: const Duration(minutes: 15),
    );
    expect(merged.map((e) => e.hr), [72, 65]);
  });

  test('downsample caps long series for chart paint', () {
    final long = [for (var i = 0; i < 2000; i++) i % 40 + 60];
    expect(downsampleHrValues(long).length, 900);
  });

  test('a second the band both streamed and stored is one reading', () {
    final merged = mergeLiveHrWindow(
      foreground: [(at: 3_599_400, hr: 72)],
      storedSec: [
        {'rec_ts': 3598, 'hr': 60},
        {'rec_ts': 3599, 'hr': 71},
      ],
      now: DateTime.fromMillisecondsSinceEpoch(3_600_000),
      window: const Duration(hours: 1),
    );
    expect(merged.map((e) => e.hr), [60, 72]);
  });

  test('downsampling keeps a one-sample peak and a one-sample dip', () {
    final day = List<int>.filled(86400, 60);
    day[12345] = 187;
    day[54321] = 38;
    final points = downsampleHrValues(day);
    expect(points.length, lessThanOrEqualTo(900));
    expect(points, contains(187));
    expect(points, contains(38));
    expect(points.indexOf(187), lessThan(points.indexOf(38)));
  });

  test('the summary counts every reading, not the drawn points', () {
    final values = List<int>.filled(5000, 60)..[4999] = 150;
    final s = summarizeHr(values);
    expect((s.count, s.min, s.max), (5000, 60, 150));
    expect(s.points.length, lessThanOrEqualTo(900));
    final empty = summarizeHr(const []);
    expect((empty.count, empty.min, empty.max), (0, null, null));
  });

  test('live beats extend a loaded window, and the window keeps sliding', () {
    const loaded = [
      (at: 1_000_000, hr: 60),
      (at: 3_000_000, hr: 61),
      (at: 4_000_000, hr: 62),
    ];
    final merged = mergeLiveBeats(
      loaded: loaded,
      live: const [(at: 3_500_000, hr: 70), (at: 4_000_300, hr: 71)],
      // An hour back from here drops the first loaded reading.
      now: DateTime.fromMillisecondsSinceEpoch(4_700_000),
      window: const Duration(hours: 1),
    );
    expect(merged.map((e) => e.hr), [61, 70, 71]);
  });
}
