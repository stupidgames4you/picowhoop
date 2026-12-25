import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/pico/pico_data.dart';

void main() {
  const day = '2026-04-04';
  test('strain converts to percent and absent stays absent', () {
    const d = PicoData(day: day, strain: Metric(value: 9.45));
    expect(show(PicoMetric.strain, d.value(PicoMetric.strain)), '45');
    expect(d.value(PicoMetric.hrv), isNull);
    expect(verdict(PicoMetric.hrv, d), '');
    expect(show(PicoMetric.hrv, null), 'No data');
  });
  test('part of a day is never called lighter than a whole one', () {
    PicoData at(double strain) => PicoData(
      day: day,
      strain: Metric(value: strain),
      series: const {
        PicoMetric.strain: [(day: '2026-04-03', v: 40)],
      },
    );
    expect(verdict(PicoMetric.strain, at(2)), 'So far today');
    expect(verdict(PicoMetric.strain, at(12)), 'Already above yesterday');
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
  test('sleep starts at the first sleeping stage, not at lights out', () {
    expect(
      sleepStart([
        (start: 100, end: 400, stage: 'unobserved'),
        (start: 400, end: 900, stage: 'wake'),
        (start: 900, end: 1200, stage: 'light'),
      ]),
      900,
    );
    expect(sleepStart([(start: 1, end: 9, stage: 'wake')]), isNull);
  });
  test('heart ranges group local times without filling gaps', () {
    final t = DateTime(2026, 4, 4, 4).millisecondsSinceEpoch ~/ 1000;
    final ranges = twoHourRanges([(t: t, v: 60), (t: t + 60, v: 80)], day);
    expect(ranges[2], (lo: 60.0, hi: 80.0));
    expect(ranges[3], isNull);
  });
  test('lastBefore and lastNight use the newest earlier day', () {
    const d = PicoData(
      day: day,
      series: {
        PicoMetric.hrv: [
          (day: '2026-04-03', v: 51),
          (day: '2026-04-01', v: 40),
          (day: day, v: 70),
        ],
        PicoMetric.sleep: [(day: '2026-04-02', v: 400)],
      },
    );
    expect(d.lastBefore(PicoMetric.hrv), (day: '2026-04-03', v: 51.0));
    expect(d.lastBefore(PicoMetric.strain), isNull);
    expect(d.lastNight, '2026-04-03');
  });
  test('todayLine classifies and chooses measured reasons', () {
    expect(
      todayLine(const PicoData(day: day)).body,
      'Wear your band tonight and it will show up here.',
    );
    const old = PicoData(
      day: day,
      series: {
        PicoMetric.hrv: [(day: '2026-04-01', v: 51)],
      },
    );
    expect(todayLine(old).body, 'The last night here is Wed 1 Apr.');
    expect(
      todayLine(const PicoData(day: day, hrv: Metric(value: 51))).title,
      "Learning what's normal for you",
    );
    const history = <PicoMetric, List<DayValue>>{
      PicoMetric.recovery: [
        (day: '2026-04-01', v: 70),
        (day: '2026-04-02', v: 70),
        (day: '2026-04-03', v: 70),
      ],
      PicoMetric.hrv: [
        (day: '2026-04-01', v: 100),
        (day: '2026-04-02', v: 100),
        (day: '2026-04-03', v: 100),
      ],
      PicoMetric.heart: [
        (day: '2026-04-01', v: 60),
        (day: '2026-04-02', v: 60),
        (day: '2026-04-03', v: 60),
      ],
      PicoMetric.sleep: [
        (day: '2026-04-01', v: 420),
        (day: '2026-04-02', v: 420),
        (day: '2026-04-03', v: 420),
      ],
    };
    PicoData sample(int recovery, {int? hrv, int? heart, int? sleep}) =>
        PicoData(
          day: day,
          recovery: Metric(value: recovery),
          hrv: Metric(value: hrv),
          rhr: Metric(value: heart),
          sleepMin: Metric(value: sleep),
          series: history,
        );
    expect(todayLine(sample(33, hrv: 88)).title, 'Take it easy today');
    expect(
      todayLine(sample(33, hrv: 88)).body,
      'Your HRV is 12 ms below usual.',
    );
    expect(todayLine(sample(60, heart: 64)).title, 'Take it easy today');
    expect(
      todayLine(sample(60, heart: 64)).body,
      'Your resting heart rate is 4 bpm above usual.',
    );
    expect(
      todayLine(sample(72, sleep: 465)).body,
      'You slept 45 min more than usual.',
    );
    expect(todayLine(sample(72)).title, 'Good day to push');
    expect(
      todayLine(sample(65, sleep: 375)).body,
      'You slept 45 min less than usual.',
    );
    expect(
      todayLine(sample(65, hrv: 111)).body,
      'Your HRV is 11 ms above usual.',
    );
    expect(
      todayLine(sample(65, hrv: 89, heart: 56)).body,
      'Your HRV is 11 ms below usual.',
    );
    expect(
      todayLine(sample(72, hrv: 88)).body,
      'Recovery is close to your usual.',
    );
    expect(
      todayLine(sample(60, hrv: 111)).body,
      'Recovery is 10 points below your usual.',
    );
    expect(
      todayLine(sample(65, heart: 56)).body,
      'Your resting heart rate is 4 bpm below usual.',
    );
    expect(todayLine(sample(65)).title, 'A normal day');
    expect(
      todayLine(sample(65)).body,
      'Recovery is 5 points below your usual.',
    );
    expect(todayLine(sample(72)).body, 'Recovery is close to your usual.');
    expect(
      todayLine(sample(80)).body,
      'Recovery is 10 points above your usual.',
    );
    expect(
      todayLine(const PicoData(day: day, recovery: Metric(value: 50))).body,
      'Still learning your usual.',
    );
  });

  test('breathing is told against the usual in tenths', () {
    PicoData d(double v) => PicoData(
      day: '2026-04-14',
      resp: v,
      series: const {
        PicoMetric.breathing: [
          (day: '2026-04-11', v: 14.0),
          (day: '2026-04-12', v: 14.2),
          (day: '2026-04-13', v: 14.4),
        ],
      },
    );
    expect(verdict(PicoMetric.breathing, d(14.3)), 'About your usual');
    expect(verdict(PicoMetric.breathing, d(15.4)), '1.2 above usual');
    expect(verdict(PicoMetric.breathing, d(13.2)), '1.0 below usual');
    expect(usualLine(PicoMetric.breathing, d(14.3)), 'Usual 14.2');
  });
}
