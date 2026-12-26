// The drawn parts the front tabs share: gradient cards, the leaf, the charts.

import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../grammar.dart';
import '../../state/app_state.dart' show ManualSyncPhase;
import 'pico_progress.dart';
import '../screens/home_screen.dart' show go, watchAppOf;
import '../theme.dart';
import 'pico_data.dart';
import 'pico_settings.dart';

const _w5 = FontWeight.w500;
const _w6 = FontWeight.w600;
const _w7 = FontWeight.w700;
const _w8 = FontWeight.w800;

TextStyle picoTitle() =>
    Glow.type(38, _w8, height: 1.15, spacing: -1.2, color: Glow.ink);
TextStyle picoLabel([Color c = C.white]) => Glow.type(16, _w7, color: c);
TextStyle picoSub([Color c = C.white]) => Glow.type(15, _w6, color: c);
TextStyle picoSmall([Color c = C.white]) => Glow.type(13, _w6, color: c);
TextStyle picoBody([Color c = Glow.ink]) => Glow.type(16, _w5, color: c);
TextStyle picoHead([Color c = Glow.ink]) =>
    Glow.type(26, _w8, height: 1.2, spacing: -.5, color: c);

/// Room under a scrolling tab for the floating bar.
double picoBottom(BuildContext c) => 112;

/// Space above a title: clear of the notch, never less than the design's.
double picoTop(BuildContext c) => MediaQuery.paddingOf(c).top + 11;

/// One very large number with its unit on the same baseline. Shrinks rather
/// than breaks when the text size is turned up.
class PicoNumber extends StatelessWidget {
  final String value, unit;
  final double size;
  final double? unitSize;
  const PicoNumber(
    this.value,
    this.unit, {
    super.key,
    this.size = 60,
    this.unitSize,
  });

  @override
  Widget build(BuildContext c) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: value,
            style: Glow.type(
              value == 'No data' ? math.min(size, 18.0) : size,
              _w8,
              height: 1.05,
              spacing: value == 'No data'
                  ? 0
                  : size >= 80
                  ? -4
                  : -size / 30,
            ),
          ),
          // A missing value has no unit.
          if (unit.isNotEmpty && value != 'No data')
            TextSpan(
              text: unit == '%' ? unit : ' $unit',
              style: Glow.type(
                unitSize ?? math.max(15, size / 3),
                _w8,
                height: 1.05,
              ),
            ),
        ],
      ),
      maxLines: 1,
    ),
  );
}

class PicoCard extends StatelessWidget {
  final Glow? glow;
  final Widget child;
  final VoidCallback? onTap;
  final String? label;
  final EdgeInsets pad;
  const PicoCard({
    super.key,
    this.glow,
    required this.child,
    this.onTap,
    this.label,
    this.pad = const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
  });

  @override
  Widget build(BuildContext c) {
    final box = Container(
      width: double.infinity,
      padding: pad,
      decoration: BoxDecoration(
        color: glow == null ? Glow.card : null,
        gradient: glow?.gradient,
        borderRadius: Glow.rCard,
      ),
      child: child,
    );
    return onTap == null
        ? box
        : Pressable(onTap: onTap, semanticLabel: label, child: box);
  }
}

/// "Sleep            23:38 to 07:21 ›"
class PicoCardHead extends StatelessWidget {
  final String title, trailing;
  const PicoCardHead(this.title, this.trailing, {super.key});

  @override
  Widget build(BuildContext c) => Row(
    children: [
      Expanded(child: Text(title, style: picoLabel())),
      const SizedBox(width: S.x3),
      Expanded(
        child: Text(
          trailing,
          textAlign: TextAlign.right,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Glow.type(14, _w6),
        ),
      ),
      const SizedBox(width: 6),
      const Icon(LucideIcons.chevronRight, size: 18, color: C.white),
    ],
  );
}

/// The big title of a tab, with the way into everything else on the right.
class PicoTitle extends StatelessWidget {
  final String title, sub;
  final bool showAction, updating;
  const PicoTitle(
    this.title,
    this.sub, {
    super.key,
    this.showAction = true,
    this.updating = false,
  });

  @override
  Widget build(BuildContext c) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: picoTitle()),
              Text(sub, style: picoSub(Glow.mut)),
            ],
          ),
        ),
        if (showAction)
          PicoUpdating(
            active: updating || watchAppOf(c)?.refreshing == true,
            step: syncWord(watchAppOf(c)),
            failed: const {
              ManualSyncPhase.failed,
              ManualSyncPhase.interrupted,
            }.contains(watchAppOf(c)?.manualSyncPhase),
          ),
        if (showAction)
          Pressable(
            semanticLabel: 'Settings',
            onTap: () => go(c, const PicoSettings()),
            child: Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Glow.card,
                shape: BoxShape.circle,
                border: Border.fromBorderSide(BorderSide(color: Glow.mut)),
              ),
              child: const Icon(LucideIcons.slidersHorizontal, color: Glow.ink),
            ),
          ),
      ],
    ),
  );
}

/// The quiet sign at the top of a tab: it turns and says so while anything is
/// being fetched, worked out or sent, then says how it ended and goes away.
class PicoUpdating extends StatefulWidget {
  final bool active, failed;

  /// One or two words for the step that is running.
  final String step;
  const PicoUpdating({
    super.key,
    required this.active,
    this.failed = false,
    this.step = 'Updating',
  });
  @override
  State<PicoUpdating> createState() => _PicoUpdatingState();
}

class _PicoUpdatingState extends State<PicoUpdating>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  Timer? timer;
  bool visible = false, done = false;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: Motion.updatingTurn)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            visible &&
            Motion.enabled(context)) {
          controller.forward(from: 0);
        }
      });
    visible = widget.active;
  }

  void syncAnimation() {
    if (visible && Motion.enabled(context)) {
      if (!controller.isAnimating) controller.forward(from: 0);
    } else {
      controller.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncAnimation();
  }

  @override
  void didUpdateWidget(PicoUpdating oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) {
      timer?.cancel();
      visible = true;
      done = false;
      syncAnimation();
    } else if (oldWidget.active) {
      timer?.cancel();
      // A short wait, so one step ending just before the next does not flicker.
      timer = Timer(Motion.updatingHold, () {
        if (!mounted) return;
        setState(() {
          visible = false;
          done = true;
        });
        syncAnimation();
        timer = Timer(Motion.updatingDone, () {
          if (mounted) setState(() => done = false);
        });
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible && !done) return const SizedBox.shrink();
    final bad = done && widget.failed;
    final color = bad ? Glow.heart.hi : Glow.lime;
    final word = visible ? widget.step : (bad ? 'Not finished' : 'Done');
    final Widget icon = visible
        ? RotationTransition(
            turns: controller,
            child: Icon(LucideIcons.refreshCw, size: 19, color: color),
          )
        : Icon(
            bad ? LucideIcons.circleAlert : LucideIcons.check,
            size: 19,
            color: color,
          );
    return Semantics(
      label: word,
      liveRegion: true,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              if (!bigText(context)) ...[
                const SizedBox(width: 6),
                Text(word, style: picoSmall(color)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// How an action is going, right under the thing that was tapped.
enum PicoState { working, done, failed }

class PicoStatus extends StatelessWidget {
  final PicoState state;
  final String text;

  /// Share done, 0 to 1, when it is known.
  final double? value;
  const PicoStatus(this.state, this.text, {super.key, this.value});

  @override
  Widget build(BuildContext c) {
    final color = state == PicoState.failed ? Glow.heart.hi : Glow.lime;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (state != PicoState.working) ...[
                  Icon(
                    state == PicoState.done
                        ? LucideIcons.check
                        : LucideIcons.circleAlert,
                    size: 20,
                    color: color,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(child: Text(text, style: picoBody(Glow.ink))),
              ],
            ),
            if (state == PicoState.working) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: value,
                color: color,
                backgroundColor: Glow.line,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Recovery as a leaf that fills from its stem. Null draws the empty leaf.
class LeafGauge extends StatelessWidget {
  final double? percent;
  final double size;
  final Color? track;
  const LeafGauge(this.percent, {super.key, this.size = 96, this.track});

  @override
  Widget build(BuildContext c) => CustomPaint(
    size: Size.square(size),
    painter: _Leaf((percent ?? 0) / 100, track ?? Glow.veil(.17)),
  );
}

class _Leaf extends CustomPainter {
  final double f;
  final Color track;
  const _Leaf(this.f, this.track);

  @override
  void paint(Canvas k, Size s) {
    k.scale(s.width / 220, s.height / 220);
    final p = Path()
      ..moveTo(14, 190)
      ..lineTo(14, 110)
      ..cubicTo(14, 52, 52, 14, 110, 14)
      ..lineTo(190, 14)
      ..arcToPoint(const Offset(206, 30), radius: const Radius.circular(16))
      ..lineTo(206, 110)
      ..cubicTo(206, 168, 168, 206, 110, 206)
      ..lineTo(30, 206)
      ..arcToPoint(const Offset(14, 190), radius: const Radius.circular(16))
      ..close();
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = track;
    k.drawPath(p, pen);
    if (f <= 0) return;
    final m = p.computeMetrics().first;
    k.drawPath(
      m.extractPath(0, m.length * f.clamp(0, 1)),
      pen..color = Glow.lime,
    );
  }

  @override
  bool shouldRepaint(_Leaf o) => o.f != f || o.track != track;
}

/// A small row of bars with the last one lit. A gap is a missing measurement.
class MiniBars extends StatelessWidget {
  /// Each bar's bottom and top, 0…1.
  final List<({double lo, double hi})?> bars;
  final Color hi;
  final int? lit;
  const MiniBars(this.bars, this.hi, {super.key, this.lit});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(bars.length * 18 - 6, 64),
      painter: _Bars(bars, hi, lit ?? bars.length - 1, 12),
    ),
  );
}

class _Bars extends CustomPainter {
  final List<({double lo, double hi})?> bars;
  final Color hi;
  final int? lit;
  final double maxW;
  final double? base;
  const _Bars(this.bars, this.hi, this.lit, this.maxW, {this.base});

  @override
  void paint(Canvas k, Size s) {
    if (bars.isEmpty) return;
    final slot = (s.width + (maxW == 12 ? 6 : 0)) / bars.length;
    final w = math.min(maxW, slot * .7);
    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      if (b == null) continue;
      final x = maxW == 12 ? i * slot : i * slot + (slot - w) / 2;
      var top = s.height * (1 - b.hi.clamp(0, 1));
      var bot = s.height * (1 - b.lo.clamp(0, 1));
      if (bot - top < 4) {
        final mid = ((top + bot) / 2).clamp(2, s.height - 2);
        top = mid - 2;
        bot = mid + 2;
      }
      k.drawRRect(
        RRect.fromLTRBR(
          x,
          top,
          x + w,
          bot,
          Radius.circular(math.min(4, w / 2)),
        ),
        Paint()..color = i == lit ? hi : Glow.veil(.36),
      );
    }
    final y = base;
    if (y == null) return;
    final pen = Paint()
      ..color = Glow.veil(.65)
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < s.width; x += 9) {
      k.drawLine(
        Offset(x, s.height * (1 - y)),
        Offset(math.min(x + 5, s.width), s.height * (1 - y)),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars o) =>
      o.bars != bars || o.lit != lit || o.base != base || o.hi != hi;
}

/// Where a week of [m] sits between 0 and 1.
({double lo, double hi}) scaleOf(PicoMetric m, Iterable<double> values) {
  if (m == PicoMetric.recovery || m == PicoMetric.strain) {
    return (lo: 0, hi: 100);
  }
  if (values.isEmpty) return (lo: 0, hi: 1);
  if (m == PicoMetric.skinTemp) {
    final a = values.map((v) => v.abs()).reduce(math.max);
    final r = math.max(1.0, a * 1.15);
    return (lo: -r, hi: r);
  }
  return (lo: 0, hi: values.reduce(math.max) * 1.15);
}

List<({double lo, double hi})?> barsOf(
  PicoMetric m,
  List<DayValue?> days,
  ({double lo, double hi}) scale,
) {
  double at(double v) => (v - scale.lo) / (scale.hi - scale.lo);
  return [
    for (final d in days)
      d == null
          ? null
          : m == PicoMetric.skinTemp
          ? (lo: at(math.min(0, d.v)), hi: at(math.max(0, d.v)))
          : (lo: 0, hi: at(d.v)),
  ];
}

/// Week or month of one metric. Touch a day to read it.
class DayChart extends StatefulWidget {
  final PicoMetric metric;
  final PicoData data;
  const DayChart(this.metric, this.data, {super.key});

  @override
  State<DayChart> createState() => _DayChartState();
}

class _DayChartState extends State<DayChart> {
  int _n = 7;

  /// Days back from today.
  int _back = 0;

  @override
  Widget build(BuildContext c) {
    final m = widget.metric, d = widget.data;
    final days = d.lastDays(m, _n);
    final scale = scaleOf(m, [for (final x in days) ?x?.v]);
    final u = d.usual(m);
    final base = u == null ? null : (u - scale.lo) / (scale.hi - scale.lo);
    final t = DateTime.parse(d.day);
    String dayAt(int i) {
      final x = DateTime(t.year, t.month, t.day - (_n - 1 - i));
      return '${x.year}-${'${x.month}'.padLeft(2, '0')}-${'${x.day}'.padLeft(2, '0')}';
    }

    String said(int i) => days[i] == null
        ? 'No data'
        : '${show(m, days[i]!.v)} ${m.unit}'.replaceAll(' %', '%');
    final sel = (_n - 1 - _back).clamp(0, _n - 1);
    Widget seg(String s, int n) => Pressable(
      semanticLabel: '$s${_n == n ? ', selected' : ''}',
      onTap: () => setState(() {
        _n = n;
        _back = math.min(_back, n - 1);
      }),
      child: Container(
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: Glow.veil(_n == n ? .24 : 0),
          borderRadius: R.rLg,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(s, style: Glow.type(14, _w7)),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(said(sel), style: Glow.type(20, _w8, height: 1.2)),
                  Text(shortDay(dayAt(sel)), style: Glow.type(14, _w6)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: Glow.shade(.22),
                borderRadius: R.rXl,
              ),
              child: Row(children: [seg('Week', 7), seg('Month', 30)]),
            ),
          ],
        ),
        const SizedBox(height: S.x3),
        Scrubber(
          label: '${m.title} by day',
          value: _n == 1 ? 0 : sel / (_n - 1),
          step: 1 / (_n - 1),
          describe: (f) {
            final i = (f * (_n - 1)).round();
            return '${shortDay(dayAt(i))}, ${said(i)}';
          },
          onChanged: (f) => setState(
            () => _back = _n - 1 - (f * _n).floor().clamp(0, _n - 1),
          ),
          child: CustomPaint(
            size: const Size(double.infinity, 150),
            painter: _Bars(
              barsOf(m, days, scale),
              m.glow.hi,
              sel,
              26,
              base: base,
            ),
          ),
        ),
        const SizedBox(height: S.x2),
        if (_n == 7)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    weekdayShort(dayAt(i)),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: picoSmall(),
                  ),
                ),
            ],
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(shortDay(dayAt(0)), style: picoSmall()),
              Text(shortDay(dayAt(_n - 1)), style: picoSmall()),
            ],
          ),
        if (u != null) ...[
          const SizedBox(height: 6),
          Text(
            m == PicoMetric.skinTemp
                ? 'Dashed line is your usual'
                : 'Dashed line is your usual, '
                      '${show(m, u)}${m == PicoMetric.strain || m == PicoMetric.recovery ? '%' : ' ${m.unit}'}',
            style: picoSmall(),
          ),
        ],
      ],
    );
  }
}

/// Lowest to highest per two hours, midnight to midnight.
class HeartRangeChart extends StatelessWidget {
  final List<({double lo, double hi})?> ranges;
  const HeartRangeChart(this.ranges, {super.key});

  @override
  Widget build(BuildContext c) {
    final got = [for (final r in ranges) ?r];
    if (got.isEmpty) {
      return Text('No heart rate recorded yet today', style: picoSub());
    }
    final last = ranges.lastIndexWhere((r) => r != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label:
              'Heart rate by two hours, lowest '
              '${got.map((r) => r.lo).reduce(math.min).round()}, highest '
              '${got.map((r) => r.hi).reduce(math.max).round()}',
          child: CustomPaint(
            size: const Size(double.infinity, 150),
            painter: _Bars(heartBars(ranges), Glow.heart.hi, last, 26),
          ),
        ),
        const SizedBox(height: S.x2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final t in const ['00', '06', '12', '18', '24'])
              Text(t, style: picoSmall()),
          ],
        ),
        const SizedBox(height: 6),
        Text('Lowest to highest in each two hours', style: picoSmall()),
      ],
    );
  }
}

/// Two-hour ranges on one shared scale with a little air at both ends.
List<({double lo, double hi})?> heartBars(
  List<({double lo, double hi})?> ranges,
) {
  final got = [for (final r in ranges) ?r];
  if (got.isEmpty) return ranges;
  final lo = got.map((r) => r.lo).reduce(math.min) - 8;
  final hi = got.map((r) => r.hi).reduce(math.max) + 4;
  return [
    for (final r in ranges)
      r == null
          ? null
          : (lo: (r.lo - lo) / (hi - lo), hi: (r.hi - lo) / (hi - lo)),
  ];
}

/// The night, four lanes deep.
class NightLanes extends StatelessWidget {
  final List<StageSpan> stages;
  final double height, block;
  const NightLanes(this.stages, {super.key, this.height = 68, this.block = 11});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(double.infinity, height),
      painter: _Lanes(stages, block),
    ),
  );
}

class _Lanes extends CustomPainter {
  final List<StageSpan> stages;
  final double block;
  const _Lanes(this.stages, this.block);

  static const _ink = [Glow.awake, Glow.rem, Glow.light, Glow.deep];

  @override
  void paint(Canvas k, Size s) {
    if (stages.isEmpty) return;
    final t0 = stages.first.start, span = stages.last.end - t0;
    if (span <= 0) return;
    final lane = s.height / 4;
    double x(int t) => (t - t0) / span * s.width;
    double y(int l) => lane * l + (lane - block) / 2;
    final link = Paint()
      ..color = Glow.sleep.hi.withValues(alpha: .6)
      ..strokeWidth = 1.5;
    int? prev;
    for (final g in stages) {
      final l = stageLane(g.stage);
      if (l == null) {
        prev = null;
        continue;
      }
      if (prev != null && prev != l) {
        k.drawLine(
          Offset(x(g.start), y(prev) + block / 2),
          Offset(x(g.start), y(l) + block / 2),
          link,
        );
      }
      prev = l;
    }
    for (final g in stages) {
      final l = stageLane(g.stage);
      if (l == null) continue;
      final a = x(g.start), b = math.max(x(g.end), a + 2);
      k.drawRRect(
        RRect.fromLTRBR(
          a,
          y(l),
          b,
          y(l) + block,
          Radius.circular(math.min(4, (b - a) / 2)),
        ),
        Paint()..color = _ink[l],
      );
    }
  }

  @override
  bool shouldRepaint(_Lanes o) => o.stages != stages;
}

/// A quiet line of history for a Trends card. Breaks where days are missing.
class PicoSpark extends StatelessWidget {
  final List<DayValue?> days;
  final Color color;
  const PicoSpark(this.days, this.color, {super.key});

  @override
  Widget build(BuildContext c) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(double.infinity, 44),
      painter: _Spark(days, color),
    ),
  );
}

class _Spark extends CustomPainter {
  final List<DayValue?> days;
  final Color color;
  const _Spark(this.days, this.color);

  @override
  void paint(Canvas k, Size s) {
    final v = [for (final d in days) ?d?.v];
    if (v.isEmpty) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    Offset at(int i) => Offset(
      4 + (s.width - 8) * (days.length < 2 ? 1 : i / (days.length - 1)),
      hi == lo
          ? s.height / 2
          : 4 + (s.height - 8) * (1 - (days[i]!.v - lo) / (hi - lo)),
    );
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    int? last;
    for (var i = 0; i < days.length; i++) {
      if (days[i] == null) continue;
      final alone =
          (i == 0 || days[i - 1] == null) &&
          (i == days.length - 1 || days[i + 1] == null);
      if (i > 0 && days[i - 1] != null) k.drawLine(at(i - 1), at(i), pen);
      if (alone) k.drawCircle(at(i), 2, pen);
      last = i;
    }
    // The dot means today, so it is only drawn when today was measured.
    if (last == days.length - 1) k.drawCircle(at(last!), 4, pen);
  }

  @override
  bool shouldRepaint(_Spark o) => o.days != days;
}

/// A plain full-width row with a hairline under it.
class PicoRow extends StatelessWidget {
  final String title;
  final String? sub, value;
  final VoidCallback? onTap;
  const PicoRow(this.title, {super.key, this.sub, this.value, this.onTap});

  @override
  Widget build(BuildContext c) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Glow.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Glow.type(16, _w6, color: Glow.ink)),
                if (sub != null)
                  Text(sub!, style: Glow.type(14, _w5, color: Glow.mut)),
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: S.x3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: Text(
                value!,
                textAlign: TextAlign.right,
                style: Glow.type(
                  onTap == null ? 18 : 14,
                  _w7,
                  color: onTap == null ? Glow.ink : Glow.mut,
                ),
              ),
            ),
          ],
          if (onTap != null)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(LucideIcons.chevronRight, size: 18, color: Glow.mut),
            ),
        ],
      ),
    );
    return onTap == null ? row : Pressable(onTap: onTap, child: row);
  }
}

class PicoButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const PicoButton(this.label, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 54),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(S.x2),
      decoration: const BoxDecoration(
        color: Glow.lime,
        borderRadius: Glow.rLeaf,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Glow.type(17, _w8, color: Glow.onLime),
      ),
    ),
  );
}

/// The round back button that sits on a gradient.
class PicoBack extends StatelessWidget {
  final String title;
  const PicoBack(this.title, {super.key});

  @override
  Widget build(BuildContext c) => Row(
    children: [
      Pressable(
        semanticLabel: 'Back',
        onTap: () => Navigator.of(c).maybePop(),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Glow.shade(.25),
            shape: BoxShape.circle,
            border: Border.all(color: Glow.veil(.18)),
          ),
          child: const Icon(LucideIcons.chevronLeft, size: 24, color: C.white),
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Text(
          title,
          style: Glow.type(28, _w8, height: 1.2, spacing: -.6),
        ),
      ),
    ],
  );
}

/// Band, iPhone, Apple Health, Bevel. Bevel is never ticked: the app cannot see
/// it read anything.
class RouteDots extends StatelessWidget {
  final bool band, phone, health;
  const RouteDots({
    super.key,
    required this.band,
    required this.phone,
    required this.health,
  });

  @override
  Widget build(BuildContext c) {
    final stops = [
      ('Band', band),
      ('iPhone', phone),
      ('Health', health),
      ('Bevel', false),
    ];
    Widget half(bool? on) => Expanded(
      child: on == null
          ? const SizedBox()
          : CustomPaint(
              size: const Size(double.infinity, 2),
              painter: _Link(on),
            ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < 4; i++)
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    half(i == 0 ? null : stops[i].$2),
                    PicoTick(stops[i].$2),
                    half(i == 3 ? null : stops[i + 1].$2),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  stops[i].$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: picoSmall(Glow.ink),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class PicoTick extends StatelessWidget {
  final bool on;
  final double size;
  const PicoTick(this.on, {super.key, this.size = 22});

  @override
  Widget build(BuildContext c) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? Glow.lime : null,
      border: on ? null : Border.all(color: Glow.mut, width: 2),
    ),
    child: on
        ? Icon(LucideIcons.check, size: size * .65, color: Glow.onLime)
        : null,
  );
}

class _Link extends CustomPainter {
  final bool on;
  const _Link(this.on);

  @override
  void paint(Canvas k, Size s) {
    final pen = Paint()
      ..color = on ? Glow.lime : Glow.mut
      ..strokeWidth = 2;
    if (on) {
      k.drawLine(Offset(0, s.height / 2), Offset(s.width, s.height / 2), pen);
      return;
    }
    for (var x = 2.0; x < s.width; x += 8) {
      k.drawLine(
        Offset(x, s.height / 2),
        Offset(math.min(x + 4, s.width), s.height / 2),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Link o) => o.on != on;
}
