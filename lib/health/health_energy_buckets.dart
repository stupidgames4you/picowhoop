// Hour-by-hour placement of a day's energy totals for the health store.
//
// The day's TOTAL is the derivation engine's and is never changed here. Only
// WHEN it lands is decided: energy written flat across midnight-to-midnight
// says a person burned the same while asleep as during a run, and it also puts
// samples in hours that have not happened yet when the day is today.

/// One energy sample for the health store.
typedef EnergyBucket = ({DateTime start, DateTime end, double kcal});

/// Split [totalKcal] over the elapsed clock-hours of `[dayStart, dayEnd)`.
///
/// [hourlyHr] is the day's 24 local-hour mean heart rates (null where an hour
/// was not covered). With it and a [restingHr], each hour's share is
/// proportional to how far its mean HR sat above resting, times the minutes of
/// that hour that have elapsed. With neither — or when no hour rose above
/// resting — the split is even over elapsed time, because there is then no
/// evidence for any other shape.
///
/// Nothing is ever placed after [now]. The buckets sum to [totalKcal].
List<EnergyBucket> energyBuckets({
  required double totalKcal,
  required DateTime dayStart,
  required DateTime dayEnd,
  required DateTime now,
  List<double?>? hourlyHr,
  double? restingHr,
}) {
  final stop = now.isBefore(dayEnd) ? now : dayEnd;
  if (totalKcal <= 0 || !dayStart.isBefore(stop)) return const [];

  // Real elapsed clock-hours, so a 23- or 25-hour DST day gets 23 or 25.
  final spans = <({DateTime start, DateTime end})>[];
  var cursor = dayStart;
  while (cursor.isBefore(stop)) {
    final next = cursor.add(const Duration(hours: 1));
    final end = next.isAfter(stop) ? stop : next;
    spans.add((start: cursor, end: end));
    cursor = next;
  }

  double seconds(({DateTime start, DateTime end}) s) =>
      s.end.difference(s.start).inMilliseconds / 1000.0;

  var weights = <double>[
    for (final s in spans)
      if (restingHr != null &&
          hourlyHr != null &&
          hourlyHr.length == 24 &&
          (hourlyHr[s.start.hour] ?? 0) > restingHr)
        (hourlyHr[s.start.hour]! - restingHr) * seconds(s)
      else
        0.0,
  ];
  var sum = weights.fold<double>(0, (a, b) => a + b);
  if (sum <= 0) {
    weights = [for (final s in spans) seconds(s)];
    sum = weights.fold<double>(0, (a, b) => a + b);
  }
  if (sum <= 0) return const [];
  return [
    for (var i = 0; i < spans.length; i++)
      if (weights[i] > 0)
        (
          start: spans[i].start,
          end: spans[i].end,
          kcal: totalKcal * weights[i] / sum,
        ),
  ];
}
