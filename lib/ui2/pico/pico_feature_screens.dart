import 'package:flutter/material.dart';
import '../theme.dart';
import 'pico_data.dart';
import 'pico_health.dart';
import 'pico_parts.dart';
import 'pico_week.dart';

String stressLine(PicoStress s) {
  final v = s.score;
  if (v == null) {
    return s.daysHave < s.daysNeed
        ? 'Learning your usual, ${s.daysHave} of ${s.daysNeed} days'
        : 'No data';
  }
  return v < 40
      ? 'Lower than usual'
      : v <= 60
      ? 'About usual'
      : 'Higher than usual';
}

String healthSummary(List<HealthCheckItem> items) {
  final unusual = items
      .where((i) => i.state == HealthCheckState.unusual)
      .toList();
  if (unusual.isNotEmpty) return '${unusual.length} unusual';
  if (items.every((i) => i.state == HealthCheckState.noData)) return 'No data';
  if (items.any((i) => i.state == HealthCheckState.learning)) {
    return 'Learning your usual';
  }
  return items.any((i) => i.state == HealthCheckState.noData)
      ? 'Everything measured is in your usual range'
      : 'Everything in your usual range';
}

String healthDirection(HealthCheckItem i) =>
    '${i.title} is ${i.value! > i.high! ? 'higher' : 'lower'} than usual';

class PicoHealthCheck extends StatelessWidget {
  final PicoData data;
  const PicoHealthCheck({super.key, required this.data});
  @override
  Widget build(BuildContext c) {
    final items = healthCheck(data)
      ..sort(
        (a, b) => (a.state == HealthCheckState.unusual ? 0 : 1).compareTo(
          b.state == HealthCheckState.unusual ? 0 : 1,
        ),
      );
    return Scaffold(
      backgroundColor: Glow.bg,
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, picoTop(c), 20, 32),
        children: [
          const PicoBack('Health check'),
          const SizedBox(height: 20),
          for (final item in items) ...[
            PicoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: picoLabel()),
                  PicoNumber(healthValue(item, item.value), '', size: 36),
                  Text(
                    item.state == HealthCheckState.unusual
                        ? 'Unusual'
                        : item.state == HealthCheckState.learning
                        ? 'Learning your usual'
                        : item.state == HealthCheckState.noData
                        ? 'No data'
                        : 'Usual',
                    style: picoSmall(),
                  ),
                  if (item.low != null && item.high != null) ...[
                    Text(
                      'Usual ${healthValue(item, item.low)} to ${healthValue(item, item.high)}',
                      style: picoSmall(),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 24,
                      width: double.infinity,
                      child: CustomPaint(painter: _RangePainter(item)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            "This compares last night with your own last 30 days. It can't tell you whether you are ill.",
            style: picoBody(Glow.mut),
          ),
        ],
      ),
    );
  }
}

class _RangePainter extends CustomPainter {
  final HealthCheckItem item;
  const _RangePainter(this.item);
  @override
  void paint(Canvas canvas, Size size) {
    final low = item.low!, high = item.high!, value = item.value!;
    final span = high == low ? 1.0 : high - low;
    final min = low - span, max = high + span;
    double x(double v) =>
        ((v - min) / (max - min)).clamp(0.0, 1.0) * size.width;
    final pen = Paint()
      ..strokeWidth = 5
      ..color = Glow.line;
    canvas.drawLine(Offset(0, 12), Offset(size.width, 12), pen);
    canvas.drawLine(
      Offset(x(low), 12),
      Offset(x(high), 12),
      pen..color = Glow.sleep.hi,
    );
    canvas.drawCircle(
      Offset(x(value), 12),
      6,
      Paint()
        ..color = item.state == HealthCheckState.unusual
            ? Glow.strain.hi
            : Glow.sleep.hi,
    );
  }

  @override
  bool shouldRepaint(_RangePainter old) => old.item != item;
}

class PicoStressDetail extends StatelessWidget {
  final PicoData data;
  const PicoStressDetail({super.key, required this.data});
  @override
  Widget build(BuildContext c) => Scaffold(
    backgroundColor: Glow.bg,
    body: ListView(
      padding: EdgeInsets.fromLTRB(20, picoTop(c), 20, 32),
      children: [
        const PicoBack('Stress'),
        const SizedBox(height: 20),
        PicoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PicoNumber(
                data.stress.score?.toString() ?? 'No data',
                '',
                size: 60,
              ),
              Text(stressLine(data.stress), style: picoSmall()),
              const SizedBox(height: 20),
              SizedBox(
                height: 120,
                width: double.infinity,
                child: CustomPaint(
                  painter: _StressPainter(data.stress.points, data.day),
                ),
              ),
              if (data.stress.points.isNotEmpty)
                Text(
                  'Midnight to midnight. The line in the middle is your usual.',
                  style: picoSmall(),
                ),
              if (data.stress.hasStillMin)
                Text(
                  'Sitting quietly today: ${hoursMinWords(data.stress.stillMin)}',
                  style: picoSmall(),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Based on your heart rate while you sit quietly, compared with your own usual. Coffee, a meal or a warm room can raise it too.',
          style: picoBody(Glow.mut),
        ),
      ],
    ),
  );
}

class _StressPainter extends CustomPainter {
  final List<HrPoint> points;
  final String day;
  const _StressPainter(this.points, this.day);
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = Glow.line
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      pen,
    );
    final date = DateTime.parse(day);
    final start =
        DateTime(date.year, date.month, date.day).millisecondsSinceEpoch ~/
        1000;
    final end =
        DateTime(date.year, date.month, date.day + 1).millisecondsSinceEpoch ~/
        1000;
    final sorted = points.where((p) => p.t >= start && p.t < end).toList()
      ..sort((a, b) => a.t.compareTo(b.t));
    Offset at(HrPoint p) => Offset(
      (p.t - start) / (end - start) * size.width,
      (1 - p.v.clamp(0, 100) / 100) * size.height,
    );
    pen
      ..color = Glow.strain.hi
      ..strokeWidth = 2;
    for (var i = 1; i < sorted.length; i++) {
      canvas.drawLine(at(sorted[i - 1]), at(sorted[i]), pen);
    }
    if (sorted.length == 1) canvas.drawCircle(at(sorted.first), 3, pen);
  }

  @override
  bool shouldRepaint(_StressPainter old) =>
      old.points != points || old.day != day;
}

class PicoWeek extends StatelessWidget {
  final PicoData data;
  const PicoWeek({super.key, required this.data});
  @override
  Widget build(BuildContext c) {
    final recovery = <DayValue>[];
    for (var i = 0; i < 7; i++) {
      final day = weekShift(data.day, -i);
      if (i == 0 && data.value(PicoMetric.recovery) != null) {
        recovery.add((day: day, v: data.value(PicoMetric.recovery)!));
      } else if (i != 0) {
        for (final p
            in data.series[PicoMetric.recovery] ?? const <DayValue>[]) {
          if (p.day == day) {
            recovery.add(p);
            break;
          }
        }
      }
    }
    recovery.sort((a, b) => a.v.compareTo(b.v));
    return Scaffold(
      backgroundColor: Glow.bg,
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, picoTop(c), 20, 32),
        children: [
          const PicoBack('This week'),
          const SizedBox(height: 12),
          Text(weekRange(data.day), style: picoBody(Glow.ink)),
          const SizedBox(height: 16),
          for (final m in [
            PicoMetric.recovery,
            PicoMetric.sleep,
            PicoMetric.strain,
            PicoMetric.hrv,
            PicoMetric.heart,
          ]) ...[
            PicoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, style: picoLabel()),
                  PicoNumber(
                    show(m, weekValue(data, m).average),
                    m.unit,
                    size: 36,
                  ),
                  Text(weekValue(data, m).change(m), style: picoSmall()),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            '${weekValue(data, PicoMetric.sleep).count} of 7 nights',
            style: picoBody(Glow.ink),
          ),
          if (recovery.length >= 4) ...[
            Text(
              'Best recovery: ${weekdayShort(recovery.last.day)}',
              style: picoBody(Glow.ink),
            ),
            Text(
              'Lowest recovery: ${weekdayShort(recovery.first.day)}',
              style: picoBody(Glow.ink),
            ),
          ],
        ],
      ),
    );
  }
}
