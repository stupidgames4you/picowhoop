import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:openstrap_edge/compute/strain_so_far.dart';

List<double> _run(List<double> hr, {double? rest = 50, double? max = 190}) =>
    strainSoFar(hr, restingHr: rest, maxHr: max, female: false);

List<double> _day(double effort, int minutes) => [
  ...List.filled(120, 60.0),
  ...List.filled(minutes, effort),
  ...List.filled(600, 55.0),
];

void main() {
  test('quiet hours after effort take nothing back', () {
    final day = _run(_day(140, 45));
    for (var i = 1; i < day.length; i++) {
      expect(day[i], greaterThanOrEqualTo(day[i - 1]));
    }
    expect(day.last, day[164]);
    expect(day.last, greaterThan(3));
  });

  test('the peak is the score of the effort when it ended', () {
    final hr = _day(140, 45).sublist(0, 165);
    final trimp = ana.banisterTrimp(
      hr,
      restingHr: 50,
      maxHr: 190,
      sex: ana.Sex.male,
    );
    expect(
      _run(hr).last,
      closeTo(
        ana.strainScore(
          trimp.value!,
          wakeMinutes: 165,
          quietHrr: ana.quietWakingHrr,
          female: false,
        ),
        1e-6,
      ),
    );
  });

  test('more effort scores more, and a quiet day stays near zero', () {
    final light = _run(_day(110, 45)).last, hard = _run(_day(160, 45)).last;
    expect(_run(_day(140, 45)).last, inExclusiveRange(light, hard));
    expect(_run(List.filled(900, 55)).last, lessThan(.5));
  });

  test('no resting or highest heart rate means no strain', () {
    expect(_run([100], rest: null), isEmpty);
    expect(_run([100], max: null), isEmpty);
    expect(_run([100], max: 50), isEmpty);
  });
}
