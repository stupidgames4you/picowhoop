// What the three front tabs read, and the sentences they say about it.
//
// One loader for Today, Trends and every detail screen, so the number on a card
// and the number on the screen behind it cannot differ. Nothing here computes a
// health value: each one is read from the repository. A value that is missing
// stays null, all the way to an empty place on the screen.

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../health/health_export.dart';
import '../../models/metric.dart';
import '../screens/home_screen.dart' show metricOf, overnightMetric;
import '../theme.dart';

enum PicoMetric {
  recovery('Recovery', '%', Glow.recovery, 'readiness', 0),
  sleep('Sleep', 'h', Glow.sleep, 'sleep', 0),
  strain('Strain', '%', Glow.strain, 'strain', 0),
  hrv('HRV', 'ms', Glow.hrv, 'hrv', 0),
  heart('Resting heart', 'bpm', Glow.heart, 'resting_hr', 0),
  skinTemp('Skin temp', '°C', Glow.skinTemp, 'skin_temp_delta_c', 1);

  const PicoMetric(this.title, this.unit, this.glow, this.chartKey, this.dp);

  final String title, unit;
  final Glow glow;

  /// The key `getChart` understands.
  final String chartKey;

  /// Decimals shown.
  final int dp;
}

/// The stored strain is 0 to 21. It is SHOWN as a share of that; what is stored
/// and what is exported stay on the original scale.
const strainMax = 21.0;
double strainPercent(num strain) =>
    (strain / strainMax * 100).clamp(0, 100).toDouble();

typedef DayValue = ({String day, double v});
typedef StageSpan = ({int start, int end, String stage});
typedef HrPoint = ({int t, double v});

class PicoData {
  /// The local day everything here is about, 'YYYY-MM-DD'.
  final String day;

  final Metric recovery, sleepMin, hrv, rhr, strain, calories;
  final double? skinDelta, skinC;
  final int? onset, wake, inBedMin, awakeMin, remMin, lightMin, deepMin;
  final double? efficiency, resp;
  final List<StageSpan> stages;
  final List<HrPoint> hrToday;

  /// Every stored day, oldest first.
  final Map<PicoMetric, List<DayValue>> series;

  /// When Apple Health accepted this day, night included. Null until it has.
  final DateTime? sentAt;

  /// Band data is saved but not fully worked out yet.
  final bool needsScoring;

  const PicoData({
    required this.day,
    this.recovery = Metric.empty,
    this.sleepMin = Metric.empty,
    this.hrv = Metric.empty,
    this.rhr = Metric.empty,
    this.strain = Metric.empty,
    this.calories = Metric.empty,
    this.skinDelta,
    this.skinC,
    this.onset,
    this.wake,
    this.inBedMin,
    this.awakeMin,
    this.remMin,
    this.lightMin,
    this.deepMin,
    this.efficiency,
    this.resp,
    this.stages = const [],
    this.hrToday = const [],
    this.series = const {},
    this.sentAt,
    this.needsScoring = false,
  });

  /// Whether last night produced anything at all.
  bool get hasNight =>
      recovery.value != null ||
      sleepMin.value != null ||
      hrv.value != null ||
      rhr.value != null;

  /// Today's value of [m] in the unit it is shown in, or null.
  double? value(PicoMetric m) => switch (m) {
    PicoMetric.recovery => recovery.value?.toDouble(),
    PicoMetric.sleep => sleepMin.value?.toDouble(),
    PicoMetric.strain =>
      strain.value == null ? null : strainPercent(strain.value!),
    PicoMetric.hrv => hrv.value?.toDouble(),
    PicoMetric.heart => rhr.value?.toDouble(),
    PicoMetric.skinTemp => skinDelta,
  };

  /// The last [n] calendar days ending today; null where nothing was measured.
  List<DayValue?> lastDays(PicoMetric m, int n) {
    final by = {for (final p in series[m] ?? const <DayValue>[]) p.day: p};
    final today = value(m);
    return [
      for (var i = n - 1; i >= 0; i--)
        i == 0
            ? (today == null ? null : (day: day, v: today))
            : by[_shift(day, -i)],
    ];
  }

  /// The mean of up to 30 earlier measured days. Null below three, because two
  /// nights are not a habit. Skin temperature is already a difference from the
  /// wearer's usual, so its own usual is zero.
  double? usual(PicoMetric m) {
    if (m == PicoMetric.skinTemp) return skinDelta == null ? null : 0;
    final before = [
      for (final p in series[m] ?? const <DayValue>[])
        if (p.day.compareTo(day) < 0) p.v,
    ];
    if (before.length < 3) return null;
    final last = before.length > 30
        ? before.sublist(before.length - 30)
        : before;
    return last.reduce((a, b) => a + b) / last.length;
  }

  double? get yesterdayStrain => lastDays(PicoMetric.strain, 2).first?.v;

  static Future<PicoData> load(LocalRepository repo) async {
    final today = await repo.getToday();
    final status = today['status'];
    final day =
        (status is Map ? status['today_day']?.toString() : null) ??
        todayLabel();
    Object? sub(String k, String f) {
      final m = today[k];
      return m is Map ? m[f] : null;
    }

    final hrvBlock = today['hrv'];
    final skin = today['skin_temp'];
    // A night that is not last night's comes back from this gate with its value
    // removed and only the reason left.
    Metric night(Object? raw) => overnightMetric(today, raw);
    final sleepMin = night(sub('sleep', 'duration_min'));
    // Everything else about the night follows the same gate.
    final own = sleepMin.value != null;
    final s = own ? await repo.getDaySleepV2(day) : const <String, dynamic>{};
    final skinOk = night({'value': 1, 'confidence': 1}).value != null;
    double? skinField(String k) =>
        skinOk && skin is Map ? (skin[k] as num?)?.toDouble() : null;
    int? i(String k) => (s[k] as num?)?.round();

    final series = <PicoMetric, List<DayValue>>{};
    for (final m in PicoMetric.values) {
      series[m] = [
        for (final p
            in ((await repo.getChart(m.chartKey))['points'] as List? ??
                const []))
          if (p is Map && p['v'] is num && p['t'] is num)
            (
              day: dayLabelOf(
                DateTime.fromMillisecondsSinceEpoch(
                  (p['t'] as num).toInt() * 1000,
                ),
              ),
              v: m == PicoMetric.strain
                  ? strainPercent(p['v'] as num)
                  : (p['v'] as num).toDouble(),
            ),
      ];
    }
    final wake = i('wake_ts');
    final resp = s['resp'];
    final sent = await HealthExporter.sentAt(day);
    return PicoData(
      day: day,
      recovery: night(sub('daily', 'readiness')),
      sleepMin: sleepMin,
      hrv: hrvBlock is Map
          ? night({
              'value': hrvBlock['rmssd'],
              'confidence': hrvBlock['confidence'],
              'unit': 'ms',
            })
          : Metric.empty,
      rhr: night(sub('daily', 'resting_hr')),
      strain: metricOf(sub('daily', 'strain')),
      calories: metricOf(sub('daily', 'calories_total')),
      skinDelta: skinField('delta_c'),
      skinC: skinField('celsius'),
      onset: i('onset_ts'),
      wake: wake,
      inBedMin: i('in_bed_min'),
      awakeMin: i('awake_min'),
      remMin: i('rem_min'),
      lightMin: i('light_min'),
      deepMin: i('deep_min'),
      efficiency: (s['efficiency'] as num?)?.toDouble(),
      resp: resp is Map ? (resp['value'] as num?)?.toDouble() : null,
      stages: stageSpans(s['hypnogram']),
      hrToday: [
        for (final p
            in ((await repo.getChart('hr'))['points'] as List? ?? const []))
          if (p is Map && p['v'] is num && p['t'] is num)
            (t: (p['t'] as num).toInt(), v: (p['v'] as num).toDouble()),
      ],
      series: series,
      // A stamp from before waking was for the day without its night.
      sentAt:
          sent != null &&
              wake != null &&
              sent.millisecondsSinceEpoch >= wake * 1000
          ? sent
          : null,
      needsScoring:
          status is Map &&
          (status['computing'] == true ||
              ((status['stored_derived_days'] as num?) ?? 0) <= 0 ||
              ((status['decoded_onehz'] as num?) ?? 0) > 0),
    );
  }
}

String _shift(String day, int by) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day + by));
}

/// `[{t, stage}]` points to spans; the closing point only ends the last one.
List<StageSpan> stageSpans(Object? raw) {
  final pts = [
    for (final p in raw is List ? raw : const [])
      if (p is Map && p['t'] is num && p['stage'] != null)
        (t: (p['t'] as num).toInt(), stage: p['stage'].toString()),
  ];
  final out = <StageSpan>[];
  for (var i = 0; i + 1 < pts.length; i++) {
    if (pts[i + 1].t <= pts[i].t) continue;
    final last = out.isEmpty ? null : out.last;
    if (last != null && last.stage == pts[i].stage && last.end == pts[i].t) {
      out[out.length - 1] = (
        start: last.start,
        end: pts[i + 1].t,
        stage: last.stage,
      );
    } else {
      out.add((start: pts[i].t, end: pts[i + 1].t, stage: pts[i].stage));
    }
  }
  return out;
}

/// 0 awake, 1 REM, 2 light, 3 deep; null for a stage that is none of them.
int? stageLane(String stage) => switch (stage) {
  'wake' || 'awake' => 0,
  'rem' => 1,
  'light' || 'nrem' || 'core' => 2,
  'deep' => 3,
  _ => null,
};

/// Lowest and highest minute in each two hours since midnight, null where the
/// band recorded nothing.
List<({double lo, double hi})?> twoHourRanges(
  List<HrPoint> points,
  String day,
) {
  final out = List<({double lo, double hi})?>.filled(12, null);
  for (final p in points) {
    final d = DateTime.fromMillisecondsSinceEpoch(p.t * 1000);
    if (dayLabelOf(d) != day) continue;
    final b = out[d.hour ~/ 2];
    out[d.hour ~/ 2] = b == null
        ? (lo: p.v, hi: p.v)
        : (lo: p.v < b.lo ? p.v : b.lo, hi: p.v > b.hi ? p.v : b.hi);
  }
  return out;
}

// ── words ───────────────────────────────────────────────────────────────────

const _days = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String longDay(String day) {
  final d = DateTime.parse(day);
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String shortDay(String day) {
  final d = DateTime.parse(day);
  return '${_days[d.weekday - 1].substring(0, 3)} ${d.day} '
      '${_months[d.month - 1].substring(0, 3)}';
}

String weekdayShort(String day) =>
    _days[DateTime.parse(day).weekday - 1].substring(0, 3);

String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

String hhmmSec(int epochSec) =>
    hhmm(DateTime.fromMillisecondsSinceEpoch(epochSec * 1000));

String hoursMin(num minutes) {
  final m = minutes.round();
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
}

String hoursMinWords(num minutes) {
  final m = minutes.round();
  return m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
}

/// A value of [m] as it is printed, without its unit. Missing is a dash.
String show(PicoMetric m, double? v) {
  if (v == null) return '–';
  if (m == PicoMetric.sleep) return hoursMin(v);
  if (m == PicoMetric.skinTemp) {
    final s = v.abs().toStringAsFixed(1);
    return s == '0.0' ? s : '${v < 0 ? '−' : '+'}$s';
  }
  return v.toStringAsFixed(m.dp);
}

/// The one short line under a number.
String verdict(PicoMetric m, PicoData d) {
  final v = d.value(m);
  if (v == null) {
    final note = switch (m) {
      PicoMetric.recovery => d.recovery.note,
      PicoMetric.strain => d.strain.note,
      _ => null,
    };
    final need = Metric(note: note).needMoreNights;
    if (need != null) {
      return need == 1 ? 'Needs 1 more night' : 'Needs $need more nights';
    }
    if (m == PicoMetric.strain) return 'Nothing measured yet today';
    return m == PicoMetric.skinTemp && d.skinC != null
        ? 'Learning your usual'
        : 'Not measured';
  }
  if (m == PicoMetric.strain) {
    final y = d.yesterdayStrain;
    if (y == null) return 'So far today';
    final diff = v.round() - y.round();
    if (diff.abs() <= 3) return 'Close to yesterday';
    return diff < 0 ? 'Lighter than yesterday' : 'Harder than yesterday';
  }
  if (m == PicoMetric.skinTemp) {
    if (v.abs() < .3) return 'Close to your usual';
    return v > 0 ? 'Warmer than usual' : 'Cooler than usual';
  }
  if (m == PicoMetric.recovery) {
    final week = [
      for (final p in d.lastDays(m, 7))
        if (p != null) p.v,
    ];
    if (week.length >= 4 &&
        week.take(week.length - 1).every((x) => x.round() < v.round())) {
      return 'Your best this week';
    }
  }
  final u = d.usual(m);
  if (u == null) return 'Learning your usual';
  final diff = v.round() - u.round();
  switch (m) {
    case PicoMetric.sleep:
      if (diff.abs() < 5) return 'About your usual';
      final t = hoursMinWords(diff.abs());
      return diff > 0 ? '$t more than usual' : '$t less than usual';
    case PicoMetric.recovery:
      if (diff.abs() <= 3) return 'About your usual';
      return diff > 0 ? 'Above your usual' : 'Below your usual';
    default:
      if (diff == 0) return 'Right at your usual';
      return '${diff.abs()} ${m.unit} ${diff > 0 ? 'above' : 'below'} usual';
  }
}

/// The small third line of the three numbers inside the Recovery card.
String usualLine(PicoMetric m, PicoData d) {
  if (d.value(m) == null) return verdict(m, d);
  if (m == PicoMetric.skinTemp) return 'vs usual';
  final u = d.usual(m);
  return u == null ? 'Learning' : 'Usual ${u.round()}';
}
