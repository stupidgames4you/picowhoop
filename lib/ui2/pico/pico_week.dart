import '../../data/day_label.dart';
import 'pico_data.dart';

class WeekValue {
  final double? average, previous;
  final int count;
  const WeekValue(this.average, this.previous, this.count);
  String change(PicoMetric m) {
    if (average == null || previous == null) return 'No comparison';
    final diff = (average! - previous!).round();
    if (diff == 0) return 'Same as the week before';
    final by = m == PicoMetric.sleep
        ? hoursMinWords(diff.abs())
        : '${diff.abs()}';
    return '$by ${diff > 0 ? 'above' : 'below'} the week before';
  }
}

String weekShift(String day, int offset) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + offset));
}

WeekValue weekValue(PicoData d, PicoMetric m) {
  final end = m == PicoMetric.strain ? weekShift(d.day, -1) : d.day;
  final by = <String, double>{
    for (final p in d.series[m] ?? const <DayValue>[]) p.day: p.v,
  };
  if (m != PicoMetric.strain) {
    by.remove(d.day);
    if (d.value(m) != null) by[d.day] = d.value(m)!;
  }
  List<double> values(int start) => [
    for (var i = start; i < start + 7; i++)
      if (by[weekShift(end, -i)] != null) by[weekShift(end, -i)]!,
  ];
  double? average(List<double> v) =>
      v.length < 3 ? null : v.reduce((a, b) => a + b) / v.length;
  final current = values(0), previous = values(7);
  return WeekValue(average(current), average(previous), current.length);
}

String weekRange(String day) {
  final start = DateTime.parse(weekShift(day, -6));
  final end = DateTime.parse(day);
  final a = shortDay(dayLabelOf(start));
  final b = shortDay(dayLabelOf(end));
  return start.month == end.month && start.year == end.year
      ? '${weekdayShort(dayLabelOf(start))} ${start.day} to $b'
      : '$a to $b';
}
