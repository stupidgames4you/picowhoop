import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../state/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../revision.dart';
import '../grammar.dart';
import '../screens/home_screen.dart';
import '../theme.dart';
import 'pico_data.dart';
import 'pico_detail.dart';
import 'pico_load.dart';
import 'pico_parts.dart';

({double? value, String label}) heartReading(PicoData d, AppState? app) {
  if (app?.liveHrDeviceId != null) {
    final samples = app!.liveHrTraceSamples();
    if (samples.isNotEmpty) {
      return (value: samples.last.hr.toDouble(), label: 'Live');
    }
  }
  if (d.hrToday.isEmpty) return (value: null, label: 'Not measured');
  final p = d.hrToday.last;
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
  const PicoToday({super.key, this.data, this.onOpenSync});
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
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, picoTop(c), 16, picoBottom(c)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PicoTitle('Today', d == null ? '' : longDay(d.day)),
          if (rebuilt != null) ...[rebuilt, const SizedBox(height: 12)],
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (failed || d == null) ...[
            Text("Your saved data couldn't be read.", style: picoBody()),
            const SizedBox(height: 12),
            PicoButton('Try again', onTap: loadPico),
          ] else ...[
            if (d.hasNight) ...[
              PicoCard(
                glow: Glow.recovery,
                label:
                    'Recovery, ${show(PicoMetric.recovery, d.value(PicoMetric.recovery))}${d.value(PicoMetric.recovery) == null ? '' : '%'}, ${verdict(PicoMetric.recovery, d)}',
                onTap: () => go(c, detail(PicoMetric.recovery)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Recovery', style: picoLabel()),
                              PicoNumber(
                                show(
                                  PicoMetric.recovery,
                                  d.value(PicoMetric.recovery),
                                ),
                                '%',
                                size: 62,
                              ),
                              Text(
                                verdict(PicoMetric.recovery, d),
                                style: Glow.type(17, FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                        LeafGauge(d.value(PicoMetric.recovery), size: 96),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(color: Glow.veil(.3), height: 1),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final m in [
                          PicoMetric.hrv,
                          PicoMetric.heart,
                          PicoMetric.skinTemp,
                        ])
                          Expanded(
                            child: PressableMetric(
                              m: m,
                              data: d,
                              onTap: () => go(c, detail(m)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              PicoCard(
                glow: Glow.sleep,
                label:
                    'Sleep, ${show(PicoMetric.sleep, d.value(PicoMetric.sleep))}, ${verdict(PicoMetric.sleep, d)}',
                onTap: () => go(c, detail(PicoMetric.sleep)),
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
                                show(
                                  PicoMetric.sleep,
                                  d.value(PicoMetric.sleep),
                                ),
                                'h',
                                size: 44,
                              ),
                              Text(
                                verdict(PicoMetric.sleep, d),
                                style: picoSmall(),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 140, child: NightLanes(d.stages)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              TodayWaiting(app: app, onOpenSync: widget.onOpenSync),
              const SizedBox(height: 12),
            ],
            if (d.hasNight || d.value(PicoMetric.strain) != null) ...[
              PicoCard(
                glow: Glow.strain,
                label:
                    'Strain, ${show(PicoMetric.strain, d.value(PicoMetric.strain))}${d.value(PicoMetric.strain) == null ? '' : '%'}, ${verdict(PicoMetric.strain, d)}',
                onTap: () => go(c, detail(PicoMetric.strain)),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Strain', style: picoLabel()),
                          Text('So far today', style: picoSmall()),
                          PicoNumber(
                            show(PicoMetric.strain, d.value(PicoMetric.strain)),
                            '%',
                            size: 44,
                          ),
                          Text(
                            verdict(PicoMetric.strain, d),
                            style: picoSmall(),
                          ),
                        ],
                      ),
                    ),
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
            ],
            if (d.hasNight || heartReading(d, app).value != null) ...[
              Builder(
                builder: (c) {
                  final reading = heartReading(d, app);
                  final ranges = twoHourRanges(d.hrToday, d.day);
                  final got = [for (final r in ranges) ?r];
                  final bars = heartBars(heartWindow(ranges));
                  return PicoCard(
                    glow: Glow.heart,
                    label:
                        'Heart rate, ${reading.value?.round().toString() ?? 'not measured'}, ${reading.label}',
                    onTap: () => go(c, detail(PicoMetric.heart)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Heart rate', style: picoLabel()),
                              PicoNumber(
                                reading.value?.round().toString() ?? '–',
                                'bpm',
                                size: 44,
                              ),
                              Text(reading.label, style: picoSmall()),
                              if (got.isNotEmpty)
                                Text(
                                  '${got.map((x) => x.lo).reduce(math.min).round()} to ${got.map((x) => x.hi).reduce(math.max).round()} today',
                                  style: picoSmall(),
                                ),
                            ],
                          ),
                        ),
                        MiniBars(bars, Glow.heart.hi),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
            PicoCard(
              label: d.hasNight
                  ? 'Where last night is, collected'
                  : 'Where last night is, not collected yet',
              onTap: widget.onOpenSync,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PicoCardHead(
                    !d.hasNight
                        ? 'Not collected yet'
                        : app?.healthSyncEnabled != true
                        ? 'Apple Health is off'
                        : d.sentAt == null
                        ? 'Not in Apple Health yet'
                        : 'Ready for Bevel',
                    !d.hasNight
                        ? (app?.lastDataAt == null
                              ? ''
                              : 'Band seen ${hhmm(app!.lastDataAt!)}')
                        : app?.healthSyncEnabled != true
                        ? 'Turn on'
                        : d.sentAt == null
                        ? ''
                        : 'Sent ${hhmm(d.sentAt!)}',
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

class PressableMetric extends StatelessWidget {
  final PicoMetric m;
  final PicoData data;
  final VoidCallback onTap;
  const PressableMetric({
    super.key,
    required this.m,
    required this.data,
    required this.onTap,
  });
  @override
  Widget build(BuildContext c) => Pressable(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: 44,
        minWidth: double.infinity,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            m == PicoMetric.heart ? 'Resting' : m.title,
            style: Glow.type(14, FontWeight.w600),
          ),
          PicoNumber(show(m, data.value(m)), '', size: 26),
          Text(
            usualLine(m, data),
            maxLines: 2,
            style: Glow.type(13, FontWeight.w600, color: C.white),
          ),
        ],
      ),
    ),
  );
}

class TodayWaiting extends StatelessWidget {
  final AppState? app;
  final VoidCallback? onOpenSync;
  const TodayWaiting({super.key, this.app, this.onOpenSync});
  @override
  Widget build(BuildContext c) {
    final active =
        app?.syncingNow == true || app?.syncSnapshot['active'] == true;
    final working = app?.deriving == true || app?.derivePending == true;
    return PicoCard(
      child: Column(
        children: [
          const LeafGauge(null, size: 132, track: Glow.line),
          const SizedBox(height: 16),
          Text(
            active
                ? 'Copying last night from your band'
                : working
                ? 'Working out last night'
                : "Last night isn't here yet",
            textAlign: TextAlign.center,
            style: picoHead(),
          ),
          const SizedBox(height: 8),
          Text(
            active
                ? 'Keep your band close while the data is copied.'
                : working
                ? 'Your data is being worked out.'
                : 'Bring your band close and collect your latest data.',
            textAlign: TextAlign.center,
            style: picoBody(Glow.mut),
          ),
          const SizedBox(height: 16),
          PicoButton(
            'Collect now',
            onTap: active || working
                ? null
                : () {
                    syncOf(c)?.call();
                    onOpenSync?.call();
                  },
          ),
        ],
      ),
    );
  }
}
