import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:openstrap_edge/compute/bout_stretch.dart';

void main() {
  // Resting 50, max 190: the edge floor is 92.
  ({List<int> ts, List<int> bpm}) hr(List<(int, int)> blocks) {
    final ts = <int>[], bpm = <int>[];
    var t = 6000;
    for (final (minutes, value) in blocks) {
      for (var i = 0; i < minutes * 60; i++) {
        ts.add(t++);
        bpm.add(value);
      }
    }
    return (ts: ts, bpm: bpm);
  }

  ana.DetectedWorkout bout(int fromMin, int toMin) => ana.DetectedWorkout(
    startSec: 6000 + fromMin * 60,
    endSec: 6000 + toMin * 60,
    avgBpm: 140,
    peakBpm: 150,
    durationMin: toMin - fromMin,
  );

  List<ana.DetectedWorkout> run(
    ({List<int> ts, List<int> bpm}) h,
    List<ana.DetectedWorkout> b, {
    List<ana.SavedWorkoutSpan> saved = const [],
  }) => stretchBouts(
    b,
    hrTs: h.ts,
    hrBpm: h.bpm,
    restingBpm: 50,
    maxBpm: 190,
    savedSpans: saved,
  );

  test('widens over raised minutes and short dips, not into quiet', () {
    final h = hr([
      (10, 70),
      (10, 105),
      (2, 70),
      (5, 105),
      (15, 145),
      (12, 100),
      (20, 70),
    ]);
    final got = run(h, [bout(27, 42)]).single;
    expect((got.startSec - 6000) / 60, 10);
    expect((got.endSec - 6000) / 60, 54);
    expect(got.durationMin, 44);
    expect(got.peakBpm, 150);
    expect(got.avgBpm, inInclusiveRange(105, 125));
  });

  test('joins two parts of one session and stops at a saved one', () {
    final h = hr([(5, 70), (15, 145), (10, 100), (15, 145), (20, 100)]);
    final got = run(
      h,
      [bout(5, 20), bout(30, 45)],
      saved: [const ana.SavedWorkoutSpan(6000 + 50 * 60, 6000 + 60 * 60)],
    );
    expect(got.single.startSec, 6000 + 5 * 60);
    expect(got.single.endSec, 6000 + 50 * 60);
  });

  test('a quiet surround changes nothing', () {
    final h = hr([(10, 70), (15, 145), (10, 70)]);
    final got = run(h, [bout(10, 25)]).single;
    expect((got.startSec, got.endSec), (6000 + 600, 6000 + 1500));
  });
}
