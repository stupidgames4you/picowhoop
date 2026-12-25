import 'package:flutter/material.dart';
import '../revision.dart';
import '../screens/home_screen.dart';
import '../theme.dart';
import 'pico_data.dart';
import 'pico_detail.dart';
import 'pico_week.dart';
import 'pico_feature_screens.dart';
import 'pico_load.dart';
import 'pico_parts.dart';

class PicoTrends extends StatefulWidget {
  final PicoData? data;
  const PicoTrends({super.key, this.data});
  @override
  State<PicoTrends> createState() => _PicoTrendsState();
}

class _PicoTrendsState extends State<PicoTrends>
    with RevisionReload<PicoTrends>, PicoLoad<PicoTrends> {
  @override
  bool get revisionReloads => widget.data == null;
  @override
  void initState() {
    super.initState();
    initPico(widget.data);
  }

  @override
  Widget build(BuildContext c) {
    final d = data;
    Widget card(PicoMetric m) => PicoCard(
      glow: m.glow,
      label: [
        m.title,
        '${show(m, d!.value(m))}${d.value(m) == null ? '' : ' ${m.unit}'}',
        if (verdict(m, d).isNotEmpty) verdict(m, d),
      ].join(', '),
      onTap: () => go(c, PicoDetail(m, data: widget.data)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 154),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(m.title, style: Glow.type(15, FontWeight.w700)),
            PicoNumber(show(m, d.value(m)), m.unit, size: 36),
            PicoSpark(d.lastDays(m, 14), m.glow.hi),
            if (verdict(m, d).isNotEmpty)
              Text(verdict(m, d), style: picoSmall()),
          ],
        ),
      ),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, picoTop(c), 16, picoBottom(c)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PicoTitle('Trends', 'Last 14 days'),
          if (loading)
            const Center(child: CircularProgressIndicator())
          else if (failed || d == null) ...[
            Text("Your saved data couldn't be read.", style: picoBody()),
            PicoButton('Try again', onTap: loadPico),
          ] else ...[
            PicoCard(
              onTap: () => go(c, PicoWeek(data: d)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PicoCardHead('This week', ''),
                  Text(weekRange(d.day), style: picoSmall()),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (
              var i = 0;
              i < PicoMetric.values.length;
              i += bigText(c) ? 1 : 2
            ) ...[
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: card(PicoMetric.values[i])),
                    if (!bigText(c) && i + 1 < PicoMetric.values.length) ...[
                      const SizedBox(width: 12),
                      Expanded(child: card(PicoMetric.values[i + 1])),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    );
  }
}
