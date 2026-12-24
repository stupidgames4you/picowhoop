import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/pico/pico_data.dart';
import 'package:openstrap_edge/ui2/pico/pico_detail.dart';
import 'package:openstrap_edge/ui2/pico/pico_settings.dart';
import 'package:openstrap_edge/ui2/pico/pico_parts.dart';
import 'package:openstrap_edge/ui2/pico/pico_sync.dart';
import 'package:openstrap_edge/ui2/pico/pico_today.dart';
import 'package:openstrap_edge/ui2/pico/pico_trends.dart';
import 'package:openstrap_edge/ui2/theme.dart';

const example = PicoData(
  day: '2026-04-04',
  recovery: Metric(value: 72),
  sleepMin: Metric(value: 440),
  strain: Metric(value: 9.45),
  hrv: Metric(value: 51),
  rhr: Metric(value: 56),
);
Widget app(Widget child, {double scale = 1}) => MaterialApp(
  theme: buildTheme(Brightness.dark),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 47),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(body: child),
  ),
);
void main() {
  testWidgets('strain is above the floating bar and connection comes last', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1170, 2532);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app(const PicoToday(data: example)));
    final strain = find
        .ancestor(
          of: find.text('Strain').first,
          matching: find.byType(PicoCard),
        )
        .first;
    expect(tester.getBottomLeft(strain).dy, lessThanOrEqualTo(756));
    expect(find.textContaining('45%', findRichText: true), findsOneWidget);
    final cards = tester.widgetList<PicoCard>(find.byType(PicoCard)).toList();
    expect(cards.last.glow, isNull);
  });
  testWidgets('an empty day waits without invented readings', (tester) async {
    await tester.pumpWidget(
      app(const PicoToday(data: PicoData(day: '2026-04-04'))),
    );
    expect(find.text("Last night isn't here yet"), findsOneWidget);
    expect(find.text('Collect now'), findsOneWidget);
    expect(find.byType(PicoNumber), findsNothing);
  });
  for (final scale in [1.0, 2.0]) {
    for (final screen in <Widget>[
      const PicoToday(data: example),
      const PicoTrends(data: example),
      for (final m in PicoMetric.values) PicoDetail(m, data: example),
      const PicoSync(data: example),
      const PicoAppleHealth(data: example),
      const PicoSettings(),
    ]) {
      testWidgets('${screen.runtimeType} at scale $scale', (tester) async {
        await tester.pumpWidget(app(screen, scale: scale));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
  test('heart window ends at the last measured range', () {
    final ranges = <({double lo, double hi})?>[
      null,
      (lo: 60, hi: 80),
      null,
      (lo: 70, hi: 90),
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ];
    final window = heartWindow(ranges);
    expect(window, hasLength(7));
    expect(window.last, (lo: 70, hi: 90));
    expect(window[4], (lo: 60, hi: 80));
    expect(heartWindow(List.filled(12, null)), everyElement(isNull));
  });
  test('gradient contrast', () {
    for (final g in Glow.all) {
      for (final end in [g.start, g.end]) {
        expect(P.contrast(C.white, end), greaterThanOrEqualTo(4.5));
        expect(P.contrast(g.hi, end), greaterThanOrEqualTo(3));
      }
    }
  });
}
