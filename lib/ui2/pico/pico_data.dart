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

class PicoStress {
  final int? score;
  final int daysHave, daysNeed, stillMin;
  final List<HrPoint> points;
  final bool hasStillMin;
  const PicoStress({
    this.score,
    this.daysHave = 0,
    this.daysNeed = 0,
    this.stillMin = 0,
    this.points = const [],
    this.hasStillMin = false,
  });
}

class PicoData {
  /// The local day everything here is about, 'YYYY-MM-DD'.
  final String day;

  final Metric recovery, sleepMin, hrv, rhr, strain, calories;
  final double? skinDelta, skinC;
  final int? onset, wake, inBedMin, awakeMin, remMin, lightMin, deepMin;
  final double? efficiency, resp;
  final double? needMin,
      bedtimeMin,
      debtMin,
      targetLo,
      targetHi,
      usualStrainNow;
  final List<DayValue> respSeries;
  final PicoStress stress;
  final List<StageSpan> stages;
  final List<HrPoint> hrToday;

  /// Every stored day, oldest first.
  final Map<PicoMetric, List<DayValue>> series;

  /// When Apple Health accepted this day, night included. Null until it has.
  final DateTime? sentAt;

  /// Last night has an HRV reading of the kind Apple Health gets.
  final bool sendsHrv;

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
    this.needMin,
    this.bedtimeMin,
    this.debtMin,
    this.targetLo,
    this.targetHi,
    this.usualStrainNow,
    this.respSeries = const [],
    this.stress = const PicoStress(),
    this.efficiency,
    this.resp,
    this.stages = const [],
    this.hrToday = const [],
    this.series = const {},
    this.sentAt,
    this.sendsHrv = false,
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

  /// The newest value before today, for a line that names its own day.
  DayValue? lastBefore(PicoMetric m) {
    DayValue? latest;
    for (final p in series[m] ?? const <DayValue>[]) {
      if (p.day.compareTo(day) < 0 &&
          (latest == null || p.day.compareTo(latest.day) > 0)) {
        latest = p;
      }
    }
    return latest;
  }

  String? get lastNight {
    String? latest;
    for (final m in [
      PicoMetric.recovery,
      PicoMetric.sleep,
      PicoMetric.hrv,
      PicoMetric.heart,
    ]) {
      final date = lastBefore(m)?.day;
      if (date != null && (latest == null || date.compareTo(latest) > 0)) {
        latest = date;
      }
    }
    return latest;
  }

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
    final insights = await repo.getInsights();
    Object? field(Object? map, String key) => map is Map ? map[key] : null;
    Object? envelope(Object? map) => field(map, 'value');
    final coach = field(insights, 'sleep_coach');
    final need = field(envelope(field(coach, 'need')), 'need_sec');
    final bedtime = field(
      envelope(field(coach, 'bedtime')),
      'bedtime_min_of_day',
    );
    final debt = field(envelope(field(insights, 'sleep_debt')), 'debt_hours');
    final target = field(field(today, 'coach'), 'strain_target');
    final lo = field(target, 'low'), hi = field(target, 'high');
    final earlier = (await repo.strainByNow()).where((v) => v.isFinite).toList()
      ..sort();
    final middle = earlier.length ~/ 2;
    final median = earlier.length < 5
        ? null
        : earlier.length.isOdd
        ? earlier[middle]
        : (earlier[middle - 1] + earlier[middle]) / 2;
    final stressMap = await repo.getStillStress();
    final respChart = await repo.getChart('resp_rate');
    final wake = i('wake_ts');
    final resp = s['resp'];
    final sent = await HealthExporter.sentAt(day);
    final stages = stageSpans(s['hypnogram']);
    return PicoData(
      day: day,
      needMin: need is num ? need.toDouble() / 60 : null,
      bedtimeMin: bedtime is num ? bedtime.toDouble() : null,
      debtMin: debt is num
          ? (debt.toDouble() * 60).clamp(0, double.infinity).toDouble()
          : null,
      targetLo: lo is num ? strainPercent(lo) : null,
      targetHi: hi is num ? strainPercent(hi) : null,
      usualStrainNow: median == null ? null : strainPercent(median),
      respSeries: [
        for (final p
            in (respChart['points'] is List
                ? respChart['points'] as List
                : const []))
          if (p is Map && p['v'] is num && p['t'] is num)
            (
              day: dayLabelOf(
                DateTime.fromMillisecondsSinceEpoch(
                  (p['t'] as num).toInt() * 1000,
                ),
              ),
              v: (p['v'] as num).toDouble(),
            ),
      ],
      stress: PicoStress(
        score: (stressMap['score'] as num?)?.toInt(),
        daysHave: (stressMap['days_have'] as num?)?.toInt() ?? 0,
        daysNeed: (stressMap['days_need'] as num?)?.toInt() ?? 0,
        stillMin: (stressMap['still_min'] as num?)?.toInt() ?? 0,
        hasStillMin: stressMap['still_min'] is num,
        points: List.unmodifiable([
          for (final p
              in (stressMap['points'] is List
                  ? stressMap['points'] as List
                  : const []))
            if (p is Map && p['t'] is num && p['v'] is num)
              (t: (p['t'] as num).toInt(), v: (p['v'] as num).toDouble()),
        ]),
      ),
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
      onset: sleepStart(stages) ?? i('onset_ts'),
      wake: wake,
      inBedMin: i('in_bed_min'),
      awakeMin: i('awake_min'),
      remMin: i('rem_min'),
      lightMin: i('light_min'),
      deepMin: i('deep_min'),
      efficiency: (s['efficiency'] as num?)?.toDouble(),
      resp: resp is Map ? (resp['value'] as num?)?.toDouble() : null,
      stages: stages,
      hrToday: [
        for (final p
            in ((await repo.getChart('hr'))['points'] as List? ?? const []))
          if (p is Map && p['v'] is num && p['t'] is num)
            (t: (p['t'] as num).toInt(), v: (p['v'] as num).toDouble()),
      ],
      series: series,
      sendsHrv: own && await HealthExporter.sendsHrv(day),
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

/// When sleep began: the window opens at lights out, which can be well before.
int? sleepStart(List<StageSpan> stages) {
  for (final s in stages) {
    if ((stageLane(s.stage) ?? 0) > 0) return s.start;
  }
  return null;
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

/// A value of [m] as it is printed, without its unit.
String show(PicoMetric m, double? v) {
  if (v == null) return 'No data';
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
    // Strain is worked out from heart rate, age and sex, so say what to add.
    if (m == PicoMetric.strain) {
      final need = d.strain.note ?? '';
      if (need.contains('name=age')) return 'Add your age in Settings';
      if (need.contains('name=sex')) return 'Add your sex in Settings';
    }
    final note = switch (m) {
      PicoMetric.recovery => d.recovery.note,
      PicoMetric.strain => d.strain.note,
      _ => null,
    };
    final need = Metric(note: note).needMoreNights;
    if (need != null) {
      return need == 1 ? 'Needs 1 more night' : 'Needs $need more nights';
    }
    return m == PicoMetric.skinTemp && d.skinC != null
        ? 'Learning your usual'
        : '';
  }
  if (m == PicoMetric.strain) {
    if (d.usualStrainNow != null) {
      final diff = v - d.usualStrainNow!;
      if (diff.abs() <= 5) return 'About your usual by now';
      return '${diff.abs().round()} points ${diff > 0 ? 'above' : 'below'} your usual by now';
    }
    // Strain only grows through the day, so a part of today can already be
    // more than all of yesterday but can never fairly be called lighter.
    final y = d.yesterdayStrain;
    return y != null && v.round() > y.round() + 3
        ? 'Already above yesterday'
        : 'So far today';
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

/// What today means, in one line, and the measured reason for it.
({String title, String body}) todayLine(PicoData d) {
  if (!d.hasNight) {
    return (
      title: 'No data from last night',
      body: d.lastNight == null
          ? 'Wear your band tonight and it will show up here.'
          : 'The last night here is ${shortDay(d.lastNight!)}.',
    );
  }
  final v = d.value(PicoMetric.recovery);
  if (v == null) {
    return (
      title: "Learning what's normal for you",
      body: '${verdict(PicoMetric.recovery, d)}.',
    );
  }
  final usual = d.usual(PicoMetric.recovery);
  final low = v < 34 || (usual != null && v <= usual - 10);
  final high = !low && v >= 67;
  final title = low
      ? 'Take it easy today'
      : high
      ? 'Good day to push'
      : 'A normal day';
  String? reason(bool bad) {
    final h = d.value(PicoMetric.hrv), hu = d.usual(PicoMetric.hrv);
    if (h != null &&
        hu != null &&
        hu > 0 &&
        (bad ? h <= hu * .9 : h >= hu * 1.1)) {
      return 'Your HRV is ${(h - hu).abs().round()} ms ${bad ? 'below' : 'above'} usual.';
    }
    final r = d.value(PicoMetric.heart), ru = d.usual(PicoMetric.heart);
    if (r != null && ru != null && (bad ? r - ru >= 3 : ru - r >= 3)) {
      return 'Your resting heart rate is ${(r - ru).abs().round()} bpm ${bad ? 'above' : 'below'} usual.';
    }
    final sleep = d.value(PicoMetric.sleep), su = d.usual(PicoMetric.sleep);
    if (sleep != null &&
        su != null &&
        (bad ? su - sleep >= 30 : sleep - su >= 30)) {
      return 'You slept ${hoursMinWords((sleep - su).abs())} ${bad ? 'less' : 'more'} than usual.';
    }
    return null;
  }

  final measured = low
      ? reason(true)
      : high
      ? reason(false)
      : reason(true) ?? reason(false);
  final diff = usual == null ? null : v - usual;
  final fallback = diff == null
      ? 'Still learning your usual.'
      : diff.abs() <= 3
      ? 'Recovery is close to your usual.'
      : 'Recovery is ${diff.abs().round()} points ${diff < 0 ? 'below' : 'above'} your usual.';
  return (title: title, body: measured ?? fallback);
}
