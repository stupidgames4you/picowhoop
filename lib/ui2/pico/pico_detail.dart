import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../activity/day_strain.dart';
import '../revision.dart';
import '../screens/home_screen.dart';
import '../screens/metric_detail.dart';
import '../screens/readiness_detail.dart';
import '../screens/sleep_detail.dart';
import '../theme.dart';
import 'pico_data.dart';
import 'pico_load.dart';
import 'pico_parts.dart';
import 'pico_today.dart';

class PicoDetail extends StatefulWidget {
  final PicoMetric metric;
  final PicoData? data;
  const PicoDetail(this.metric, {super.key, this.data});
  @override
  State<PicoDetail> createState() => _PicoDetailState();
}

class _PicoDetailState extends State<PicoDetail>
    with RevisionReload<PicoDetail>, PicoLoad<PicoDetail> {
  @override
  bool get revisionReloads => widget.data == null;
  @override
  void initState() {
    super.initState();
    initPico(widget.data);
  }

  @override
  Widget build(BuildContext c) {
    final m = widget.metric, d = data, app = watchAppOf(c);
    final reading = d == null ? null : heartReading(d, app);
    Widget destination() => switch (m) {
      PicoMetric.recovery => const ReadinessDetail(),
      PicoMetric.strain => const DayStrainDetail(),
      PicoMetric.hrv => const MetricDetail('hrv'),
      PicoMetric.heart => const MetricDetail('resting_hr'),
      PicoMetric.sleep => const SleepDetail(),
      PicoMetric.breathing => const MetricDetail('resp_rate'),
      PicoMetric.skinTemp => const MetricDetail('skin_temp'),
    };
    final ranges = d == null
        ? <({double lo, double hi})?>[]
        : twoHourRanges(d.hrToday, d.day);
    final got = [for (final r in ranges) ?r];
    final facts = <(String, String)>[];
    void fact(String name, String? value) {
      if (value != null) facts.add((name, value));
    }

    if (d != null) {
      String? metric(PicoMetric x) =>
          d.value(x) == null ? null : '${show(x, d.value(x))} ${x.unit}';
      switch (m) {
        case PicoMetric.recovery:
          fact('HRV', metric(PicoMetric.hrv));
          fact('Resting heart rate', metric(PicoMetric.heart));
          fact('Sleep', metric(PicoMetric.sleep));
        case PicoMetric.strain:
          fact(
            'Target today',
            d.targetLo == null || d.targetHi == null
                ? null
                : '${d.targetLo!.round()} to ${d.targetHi!.round()}%',
          );
          fact(
            'Usual by now',
            d.usualStrainNow == null ? null : '${d.usualStrainNow!.round()}%',
          );
          fact(
            'Highest heart rate',
            got.isEmpty
                ? null
                : '${got.map((x) => x.hi).reduce(math.max).round()} bpm',
          );
          fact(
            'Calories estimated',
            d.calories.value == null
                ? null
                : '${d.calories.value!.round()} kcal',
          );
        case PicoMetric.hrv:
          fact(
            'Your usual',
            d.usual(m) == null ? null : '${d.usual(m)!.round()} ms',
          );
          if (d.hrv.value != null) fact('Measured', 'While asleep');
          fact('Resting heart rate', metric(PicoMetric.heart));
        case PicoMetric.heart:
          fact('Resting', metric(PicoMetric.heart));
          fact(
            'Lowest today',
            got.isEmpty
                ? null
                : '${got.map((x) => x.lo).reduce(math.min).round()} bpm',
          );
          fact(
            'Highest today',
            got.isEmpty
                ? null
                : '${got.map((x) => x.hi).reduce(math.max).round()} bpm',
          );
        case PicoMetric.sleep:
          fact(
            'You need',
            d.needMin == null ? null : '${hoursMin(d.needMin!)} h',
          );
          fact(
            'Sleep debt',
            d.debtMin == null ? null : hoursMinWords(d.debtMin!),
          );
          fact(
            'In bed',
            d.inBedMin == null ? null : hoursMinWords(d.inBedMin!),
          );
          fact(
            'Asleep while in bed',
            d.efficiency == null ? null : '${(d.efficiency! * 100).round()}%',
          );
          fact(
            'Breathing rate',
            d.resp == null ? null : '${d.resp!.toStringAsFixed(1)} per min',
          );
        case PicoMetric.breathing:
          fact(
            'Your usual',
            d.usual(m) == null ? null : '${show(m, d.usual(m))} per min',
          );
          if (d.resp != null) fact('Measured', 'While asleep');
        case PicoMetric.skinTemp:
          fact(
            'Last night',
            d.skinC == null
                ? null
                : '${d.skinC!.toStringAsFixed(1)} °C, estimated',
          );
          fact(
            'Your usual',
            d.skinC == null || d.skinDelta == null
                ? null
                : '${(d.skinC! - d.skinDelta!).toStringAsFixed(1)} °C',
          );
      }
    }
    final sent =
        m == PicoMetric.sleep ||
        m == PicoMetric.hrv ||
        m == PicoMetric.heart ||
        m == PicoMetric.breathing ||
        m == PicoMetric.strain;
    final infoTitle = sent
        ? (app?.healthSyncEnabled == false
              ? 'Apple Health is off'
              : d?.sentAt == null
              ? 'Goes to Apple Health'
              : 'Sent to Apple Health, ${hhmm(d!.sentAt!)}')
        : 'Stays in PicoWhoop';
    final info = switch (m) {
      PicoMetric.recovery =>
        'Bevel works out its own recovery from your HRV, heart rate and sleep.',
      PicoMetric.strain =>
        d?.targetLo == null
            ? 'Bevel works out its own strain.'
            : 'The target follows this morning’s recovery. Bevel works out its own strain.',
      PicoMetric.sleep =>
        'Stages come from your wrist and can differ from your Apple Watch.'
            '${d?.needMin == null ? '' : ' What you need is worked out from your own nights when nothing cut them short, plus sleep debt and today’s strain.'}',
      PicoMetric.skinTemp =>
        'This is wrist skin temperature. It can’t tell you whether you have a fever.',
      _ => '',
    };
    return Scaffold(
      backgroundColor: Glow.bg,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(24, picoTop(c), 24, 24),
              decoration: BoxDecoration(
                gradient: m.glow.gradient,
                borderRadius: Glow.rHero,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PicoBack(m == PicoMetric.heart ? 'Heart rate' : m.title),
                  const SizedBox(height: 20),
                  if (loading)
                    const PicoStatus(
                      PicoState.working,
                      'Reading your saved data',
                    )
                  else if (failed || d == null) ...[
                    Text("Your saved data couldn't be read.", style: picoSub()),
                    PicoButton('Try again', onTap: loadPico),
                  ] else ...[
                    PicoNumber(
                      m == PicoMetric.heart
                          ? (reading?.value?.round().toString() ?? 'No data')
                          : show(m, d.value(m)),
                      m == PicoMetric.sleep ? 'hours' : m.unit,
                      size: 88,
                      unitSize: 28,
                    ),
                    if ((m == PicoMetric.heart ? reading!.label : verdict(m, d))
                        .isNotEmpty)
                      Text(
                        m == PicoMetric.heart ? reading!.label : verdict(m, d),
                        style: Glow.type(18, FontWeight.w700),
                      ),
                    const SizedBox(height: 24),
                    if (m == PicoMetric.heart)
                      HeartRangeChart(ranges)
                    else if (m == PicoMetric.sleep) ...[
                      Text('Sleep stages, estimated', style: picoSub()),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final item in [
                                ('Awake', d.awakeMin),
                                ('REM', d.remMin),
                                ('Light', d.lightMin),
                                ('Deep', d.deepMin),
                              ])
                                SizedBox(
                                  height: 42,
                                  child: Text(
                                    '${item.$1}${item.$2 == null ? '' : ' ${item.$2} min'}',
                                    style: picoSmall(),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: NightLanes(d.stages, height: 168, block: 24),
                          ),
                        ],
                      ),
                      if (d.onset != null && d.wake != null)
                        Text(
                          '${hhmmSec(d.onset!)} to ${hhmmSec(d.wake!)}',
                          style: picoSmall(),
                        ),
                    ] else
                      DayChart(m, d),
                  ],
                ],
              ),
            ),
            if (d != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final f in facts) PicoRow(f.$1, value: f.$2),
                    const SizedBox(height: 20),
                    Text(
                      m == PicoMetric.strain
                          ? 'Heart rate and calories go to Apple Health'
                          : m == PicoMetric.sleep
                          ? 'Sleep and awake times go to Apple Health'
                          : infoTitle,
                      style: picoLabel(Glow.ink),
                    ),
                    if (info.isNotEmpty) Text(info, style: picoBody(Glow.mut)),
                    if (m == PicoMetric.strain || m == PicoMetric.sleep)
                      Text(infoTitle, style: picoSmall(Glow.mut)),
                    const SizedBox(height: 20),
                    PicoRow(
                      'All the numbers',
                      onTap: () => go(c, destination()),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
