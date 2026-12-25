import 'dart:math' as math;
import '../../data/day_label.dart';
import 'pico_data.dart';

enum HealthCheckState { noData, learning, usual, unusual }

class HealthCheckItem {
  final String title;
  final double? value, low, high;
  final HealthCheckState state;
  const HealthCheckItem(
    this.title,
    this.value,
    this.low,
    this.high,
    this.state,
  );
}

double _median(List<double> values) {
  final v = [...values]..sort();
  final i = v.length ~/ 2;
  return v.length.isOdd ? v[i] : (v[i - 1] + v[i]) / 2;
}

List<HealthCheckItem> healthCheck(PicoData d) {
  final date = DateTime.parse(d.day);
  final first = dayLabelOf(DateTime(date.year, date.month, date.day - 30));
  HealthCheckItem item(
    String title,
    double? value,
    List<DayValue> series,
    double floor, {
    bool skin = false,
    bool hrv = false,
  }) {
    final byDay = <String, double>{};
    for (final p in series) {
      if (p.day.compareTo(first) >= 0 &&
          p.day.compareTo(d.day) < 0 &&
          p.v.isFinite) {
        byDay[p.day] = p.v;
      }
    }
    if (value == null || !value.isFinite) {
      return HealthCheckItem(title, null, null, null, HealthCheckState.noData);
    }
    if (byDay.length < 7) {
      return HealthCheckItem(
        title,
        value,
        null,
        null,
        HealthCheckState.learning,
      );
    }
    final median = _median(byDay.values.toList());
    final mad = _median(byDay.values.map((v) => (v - median).abs()).toList());
    final width = math.max(2 * 1.4826 * mad, hrv ? median.abs() * .15 : floor);
    final low = skin ? median - width : math.max(0.0, median - width);
    final high = median + width;
    return HealthCheckItem(
      title,
      value,
      low,
      high,
      value < low || value > high
          ? HealthCheckState.unusual
          : HealthCheckState.usual,
    );
  }

  return [
    item('Breathing', d.resp, d.series[PicoMetric.breathing] ?? const [], 1),
    item(
      'Resting heart rate',
      d.rhr.value?.toDouble(),
      d.series[PicoMetric.heart] ?? const [],
      4,
    ),
    item(
      'HRV',
      d.hrv.value?.toDouble(),
      d.series[PicoMetric.hrv] ?? const [],
      0,
      hrv: true,
    ),
    item(
      'Skin temperature',
      d.skinDelta,
      d.series[PicoMetric.skinTemp] ?? const [],
      .6,
      skin: true,
    ),
  ];
}

String healthValue(HealthCheckItem item, double? v) {
  if (v == null) return 'No data';
  if (item.title == 'Skin temperature') {
    return '${v < 0 ? '−' : '+'}${v.abs().toStringAsFixed(1)} °C';
  }
  if (item.title == 'Breathing') return '${v.toStringAsFixed(1)} per min';
  return '${v.round()} ${item.title == 'HRV' ? 'ms' : 'bpm'}';
}
