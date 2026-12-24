import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/pico/pico_data.dart';

void main() {
  const day = '2026-04-04';
  test('strain converts to percent and absent stays absent', () {
    const d = PicoData(day: day, strain: Metric(value: 9.45));
    expect(show(PicoMetric.strain, d.value(PicoMetric.strain)), '45');
    expect(d.value(PicoMetric.hrv), isNull);
    expect(verdict(PicoMetric.hrv, d), 'Not measured');
  });
  test('usual needs three earlier days and gaps stay empty', () {
    const d = PicoData(
      day: day,
      hrv: Metric(value: 50),
      series: {
        PicoMetric.hrv: [
          (day: '2026-04-01', v: 40),
          (day: '2026-04-03', v: 60),
        ],
      },
    );
    expect(d.usual(PicoMetric.hrv), isNull);
    expect(d.lastDays(PicoMetric.hrv, 4)[1], isNull);
    const e = PicoData(
      day: day,
      series: {
        PicoMetric.hrv: [
          (day: '2026-04-01', v: 40),
          (day: '2026-04-02', v: 50),
          (day: '2026-04-03', v: 60),
        ],
      },
    );
    expect(e.usual(PicoMetric.hrv), 50);
  });
  test('stages merge and skin sign is retained', () {
    expect(
      stageSpans([
        {'t': 1, 'stage': 'rem'},
        {'t': 2, 'stage': 'rem'},
        {'t': 3, 'stage': 'deep'},
      ]),
      [(start: 1, end: 3, stage: 'rem')],
    );
    expect(show(PicoMetric.skinTemp, -.4), '−0.4');
    expect(show(PicoMetric.skinTemp, .4), '+0.4');
  });
  test('heart ranges group local times without filling gaps', () {
    final t = DateTime(2026, 4, 4, 4).millisecondsSinceEpoch ~/ 1000;
    final ranges = twoHourRanges([(t: t, v: 60), (t: t + 60, v: 80)], day);
    expect(ranges[2], (lo: 60.0, hi: 80.0));
    expect(ranges[3], isNull);
  });
}
