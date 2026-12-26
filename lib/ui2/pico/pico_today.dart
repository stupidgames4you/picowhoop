import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../state/app_state.dart';
import '../../data/day_label.dart';
import '../../l10n/app_localizations.dart';
import '../revision.dart';
import '../grammar.dart';
import '../screens/home_screen.dart';
import '../theme.dart';
import 'pico_data.dart';
import 'pico_detail.dart';
import 'pico_health.dart';
import 'pico_feature_screens.dart';
import 'pico_load.dart';
import 'pico_parts.dart';
import 'pico_workout.dart';

({double? value, String label}) heartReading(PicoData d, AppState? app) {
  if (app?.liveHrDeviceId != null) {
    final samples = app!.liveHrTraceSamples();
    if (samples.isNotEmpty) {
      return (value: samples.last.hr.toDouble(), label: 'Live');
    }
  }
  final today = d.hrToday.where(
    (p) => dayLabelOf(DateTime.fromMillisecondsSinceEpoch(p.t * 1000)) == d.day,
  );
  if (today.isEmpty) return (value: null, label: '');
  final p = today.reduce((a, b) => a.t > b.t ? a : b);
  return (value: p.v, label: hhmmSec(p.t));
}

/// The latest seven two-hour slots, with empty slots padded on the left.
List<({double lo, double hi})?> heartWindow(
  List<({double lo, double hi})?> ranges,
) {
  final last = ranges.lastIndexWhere((r) => r != null);
  if (last < 0) return List.filled(7, null);
  return [
    for (var i = last - 6; i <= last; i++)
      if (i < 0) null else ranges[i],
  ];
}

class PicoToday extends StatefulWidget {
  final PicoData? data;
  final VoidCallback? onOpenSync;
  final PicoWorkoutData? workoutData;
  const PicoToday({super.key, this.data, this.onOpenSync, this.workoutData});
  @override
  State<PicoToday> createState() => _PicoTodayState();
}

class _PicoTodayState extends State<PicoToday>
    with RevisionReload<PicoToday>, PicoLoad<PicoToday> {
  @override
  bool get revisionReloads => widget.data == null;
  @override
  bool get scoreAfterLoad => true;
  @override
  void initState() {
    super.initState();
    initPico(widget.data);
  }

  @override
  Widget build(BuildContext c) {
    final app = watchAppOf(c), d = data;
    final rebuilt = dbRebuiltCard(dbRebuildOf(c), AppLocalizations.of(c));
    Widget detail(PicoMetric m) => PicoDetail(m, data: widget.data);
    void open(PicoMetric m) => go(c, detail(m));
    String last(PicoMetric m) {
      final p = d!.lastBefore(m);
      return p == null
          ? ''
          : 'Last: ${show(m, p.v)}${m.unit == '%' ? '%' : ' ${m.unit}'}, ${shortDay(p.day)}';
    }

    Widget gauge(PicoMetric m, double size) {
      final v = d!.value(m);
      final usual = d.usual(PicoMetric.sleep);
      final fraction = m == PicoMetric.sleep
          ? (v != null && usual != null && usual > 0
                ? (v / usual).clamp(0.0, 1.0).toDouble()
                : 0.0)
          : ((v ?? 0) / 100).clamp(0.0, 1.0).toDouble();
      return Expanded(
        child: Pressable(
          onTap: () => open(m),
          semanticLabel:
              '${m.title}, ${show(m, v)}${v != null && m != PicoMetric.sleep ? '%' : ''}',
          child: Column(
            children: [
              SizedBox(
                width: size,
                height: 86,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (m == PicoMetric.recovery)
                      LeafGauge(v, size: size, track: Glow.line)
                    else
                      CustomPaint(
                        size: Size.square(size),
                        painter: _Ring(
                          fraction,
                          m.glow.hi,
                          m == PicoMetric.strain ? d.targetLo : null,
                          m == PicoMetric.strain ? d.targetHi : null,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: FittedBox(
                        child: Text(
                          '${show(m, v)}${v != null && m != PicoMetric.sleep ? '%' : ''}',
                          style: Glow.type(
                            v == null ? 13 : 18,
                            FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(child: Text(m.title, style: picoSmall(Glow.mut))),
            ],
          ),
        ),
      );
    }

    Widget metric(PicoMetric m, {bool now = false}) {
      final reading = now ? heartReading(d!, app) : null;
      final value = now ? reading!.value : d!.value(m);
      final label = now ? 'Heart rate now' : m.title;
      String oldHeart() {
        final earlier = d!.hrToday.where(
          (p) =>
              dayLabelOf(
                DateTime.fromMillisecondsSinceEpoch(p.t * 1000),
              ).compareTo(d.day) <
              0,
        );
        if (earlier.isEmpty) return '';
        final p = earlier.reduce((a, b) => a.t > b.t ? a : b);
        final date = dayLabelOf(
          DateTime.fromMillisecondsSinceEpoch(p.t * 1000),
        );
        return 'Last: ${p.v.round()} bpm, ${shortDay(date)}';
      }

      final sub = value == null
          ? (now ? oldHeart() : last(m))
          : now
          ? reading!.label
          : usualLine(m, d!);
      return Expanded(
        child: PicoCard(
          // No colour without a number, so a missing one is plain to see.
          glow: value == null ? null : m.glow,
          pad: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          label: [
            label,
            '${show(m, value)}${value == null ? '' : ' ${m.unit}'}',
            if (sub.isNotEmpty) sub,
          ].join(', '),
          onTap: () => open(m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: picoSmall()),
              const SizedBox(height: 4),
              PicoNumber(show(m, value), m.unit, size: 32),
              if (sub.isNotEmpty) Text(sub, style: picoSmall(), maxLines: 2),
            ],
          ),
        ),
      );
    }

    final line = d == null ? null : todayLine(d);
    final health = d == null ? const <HealthCheckItem>[] : healthCheck(d);
    Widget half(String title, String big, String small, VoidCallback onTap) =>
        Expanded(
          child: PicoCard(
            pad: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: picoSmall()),
                const SizedBox(height: 4),
                Text(
                  big,
                  style: Glow.type(
                    double.tryParse(big) == null ? 17 : 32,
                    FontWeight.w800,
                  ),
                ),
                if (small.isNotEmpty) Text(small, style: picoSmall()),
              ],
            ),
          ),
        );
    final lastRecord = app?.lastRecordAt;
    final recordText = lastRecord == null
        ? ''
        : 'Band data to ${dayLabelOf(lastRecord.toLocal()) == d?.day ? hhmm(lastRecord) : shortDay(dayLabelOf(lastRecord.toLocal()))}';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, picoTop(c), 16, picoBottom(c)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicoTitle(
            'Today',
            d == null ? '' : longDay(d.day),
            updating: app?.refreshing == true,
          ),
          if (rebuilt != null) ...[rebuilt, const SizedBox(height: 12)],
          if (loading)
            const PicoStatus(PicoState.working, 'Reading your saved data')
          else if (failed || d == null) ...[
            Text("Your saved data couldn't be read.", style: picoBody()),
            const SizedBox(height: 12),
            PicoButton('Try again', onTap: loadPico),
          ] else ...[
            PicoCard(
              pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  gauge(PicoMetric.strain, 76),
                  gauge(PicoMetric.recovery, 86),
                  gauge(PicoMetric.sleep, 76),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PicoCard(
              pad: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line!.title, style: Glow.type(19, FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(line.body, style: picoSmall(Glow.mut)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  metric(PicoMetric.hrv),
                  const SizedBox(width: 12),
                  metric(PicoMetric.heart),
                ],
              ),
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  metric(PicoMetric.breathing),
                  const SizedBox(width: 12),
                  metric(PicoMetric.skinTemp),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [metric(PicoMetric.heart, now: true)]),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  half(
                    'Health check',
                    healthSummary(health),
                    [
                      for (final item in health)
                        if (item.state == HealthCheckState.unusual)
                          healthDirection(item),
                    ].join('. '),
                    () => go(c, PicoHealthCheck(data: d)),
                  ),
                  const SizedBox(width: 12),
                  half(
                    'Stress',
                    d.stress.score?.toString() ?? 'No data',
                    stressLine(d.stress) == 'No data'
                        ? ''
                        : stressLine(d.stress),
                    () => go(c, PicoStressDetail(data: d)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PicoCard(
              glow: d.value(PicoMetric.sleep) == null ? null : Glow.sleep,
              onTap: () => open(PicoMetric.sleep),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PicoCardHead(
                    'Sleep',
                    d.onset != null && d.wake != null
                        ? '${hhmmSec(d.onset!)} to ${hhmmSec(d.wake!)}'
                        : '',
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            PicoNumber(
                              show(PicoMetric.sleep, d.value(PicoMetric.sleep)),
                              'h',
                              size: 44,
                            ),
                            if (d.value(PicoMetric.sleep) == null &&
                                last(PicoMetric.sleep).isNotEmpty)
                              Text(last(PicoMetric.sleep), style: picoSmall()),
                            if (verdict(PicoMetric.sleep, d).isNotEmpty)
                              Text(
                                verdict(PicoMetric.sleep, d),
                                style: picoSmall(),
                              ),
                          ],
                        ),
                      ),
                      if (d.hasNight && !bigText(c))
                        SizedBox(width: 120, child: NightLanes(d.stages)),
                    ],
                  ),
                  if (d.hasNight && bigText(c)) NightLanes(d.stages),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PicoWorkoutsCard(
              data:
                  widget.workoutData ??
                  (widget.data == null ? null : const PicoWorkoutData()),
            ),
            const SizedBox(height: 12),
            PicoCard(
              glow: d.needMin == null ? null : Glow.sleep,
              onTap: () => open(PicoMetric.sleep),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PicoCardHead('Tonight', ''),
                  PicoNumber(
                    d.needMin == null ? 'No data' : hoursMin(d.needMin!),
                    'h',
                    size: 44,
                  ),
                  if (d.needMin == null)
                    Text('Needs a few more nights', style: picoSmall())
                  else ...[
                    if (d.bedtimeMin != null)
                      Text(
                        'In bed by ${((d.bedtimeMin!.round() ~/ 60) % 24).toString().padLeft(2, '0')}:${(d.bedtimeMin!.round() % 60).toString().padLeft(2, '0')}',
                        style: picoSmall(),
                      ),
                    if (d.debtMin != null)
                      Text(
                        d.debtMin! >= 10
                            ? 'Sleep debt ${d.debtMin!.round()} min'
                            : 'No sleep debt',
                        style: picoSmall(),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            PicoCard(
              glow: d.value(PicoMetric.strain) == null ? null : Glow.strain,
              onTap: () => open(PicoMetric.strain),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Strain', style: picoLabel()),
                        if (d.targetLo != null && d.targetHi != null)
                          Text(
                            'Target ${d.targetLo!.round()} to ${d.targetHi!.round()}%',
                            style: picoSmall(),
                          ),
                        PicoNumber(
                          show(PicoMetric.strain, d.value(PicoMetric.strain)),
                          '%',
                          size: 44,
                        ),
                        if (verdict(PicoMetric.strain, d).isNotEmpty)
                          Text(
                            verdict(PicoMetric.strain, d),
                            style: picoSmall(),
                          ),
                      ],
                    ),
                  ),
                  if (!bigText(c))
                    MiniBars(
                      barsOf(
                        PicoMetric.strain,
                        d.lastDays(PicoMetric.strain, 7),
                        (lo: 0, hi: 100),
                      ),
                      Glow.strain.hi,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PicoCard(
              onTap: widget.onOpenSync,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PicoCardHead(
                    app?.healthSyncEnabled != true
                        ? 'Apple Health is off'
                        : !d.hasNight
                        ? 'Waiting for last night'
                        : d.sentAt != null
                        ? 'Up to date'
                        : 'Not in Apple Health yet',
                    app?.healthSyncEnabled != true
                        ? 'Turn on'
                        : d.sentAt != null
                        ? 'Sent ${hhmm(d.sentAt!)}'
                        : recordText,
                  ),
                  const SizedBox(height: 12),
                  RouteDots(
                    band: app?.isPaired ?? false,
                    phone: d.hasNight,
                    health: d.sentAt != null,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Ring extends CustomPainter {
  final double fraction;
  final Color color;
  final double? targetLo, targetHi;
  const _Ring(this.fraction, this.color, this.targetLo, this.targetHi);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(5);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, pen..color = Glow.line);
    if (targetLo != null && targetHi != null && targetHi! >= targetLo!) {
      canvas.drawArc(
        (Offset.zero & size).deflate(1),
        -math.pi / 2 + math.pi * 2 * targetLo! / 100,
        math.pi * 2 * (targetHi! - targetLo!) / 100,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color,
      );
    }
    if (fraction > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        pen..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_Ring old) =>
      fraction != old.fraction ||
      color != old.color ||
      targetLo != old.targetLo ||
      targetHi != old.targetHi;
}
