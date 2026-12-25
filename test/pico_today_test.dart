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
import 'package:openstrap_edge/ui2/pico/pico_workout.dart';
import 'package:openstrap_edge/ui2/screens/log_workout.dart' show Suggestion;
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
  testWidgets('first grid row is above the floating bar', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1170, 2532);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(app(const PicoToday(data: example)));
    final card = find
        .ancestor(of: find.text('HRV').first, matching: find.byType(PicoCard))
        .first;
    expect(tester.getBottomLeft(card).dy, lessThanOrEqualTo(756));
    expect(find.text('45%'), findsNWidgets(2));
    expect(
      tester.widgetList<PicoCard>(find.byType(PicoCard)).last.glow,
      isNull,
    );
  });
  testWidgets('empty day labels older readings and has no collect button', (
    tester,
  ) async {
    const empty = PicoData(
      day: '2026-04-04',
      series: {
        PicoMetric.hrv: [(day: '2026-04-01', v: 51)],
        PicoMetric.sleep: [(day: '2026-04-01', v: 440)],
      },
    );
    await tester.pumpWidget(app(const PicoToday(data: empty)));
    expect(find.text('No data from last night'), findsOneWidget);
    expect(find.text('Collect now'), findsNothing);
    expect(find.text('Last: 51 ms, Wed 1 Apr'), findsOneWidget);
    expect(find.text('No data'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Last: 7:20 h, Wed 1 Apr'), 250);
    expect(find.text('Last: 7:20 h, Wed 1 Apr'), findsOneWidget);
  });
  testWidgets('updating holds then stops and disposes its timer', (
    tester,
  ) async {
    await tester.pumpWidget(app(const PicoUpdating(active: true)));
    expect(
      find.descendant(
        of: find.byType(PicoUpdating),
        matching: find.byType(RotationTransition),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(app(const PicoUpdating(active: false)));
    await tester.pump(const Duration(milliseconds: 1499));
    expect(
      find.descendant(
        of: find.byType(PicoUpdating),
        matching: find.byType(RotationTransition),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 1));
    expect(
      find.descendant(
        of: find.byType(PicoUpdating),
        matching: find.byType(RotationTransition),
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets('updating is still with reduced motion and cancels on disposal', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const PicoUpdating(active: true),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(PicoUpdating),
        matching: find.byType(RotationTransition),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const PicoUpdating(active: false),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  for (final scale in [1.0, 2.0]) {
    for (final screen in <Widget>[
      const PicoToday(data: example),
      const PicoTrends(data: example),
      for (final m in PicoMetric.values) PicoDetail(m, data: example),
      const PicoSync(data: example),
      const PicoAppleHealth(data: example),
      const PicoSettings(),
      const PicoWorkoutPicker(),
      const PicoLiveWorkout(),
      const PicoWorkoutReview(suggestion: Suggestion(id: 'test', startTs: 1700000000, endTs: 1700001800)),
      const PicoSavedWorkout(row: {'id': 'test', 'start_ts': 1700000000, 'end_ts': 1700001800, 'type': 'walking'}),
    ]) {
      testWidgets('${screen.runtimeType} at scale $scale', (tester) async {
        await tester.pumpWidget(app(screen, scale: scale));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
  test('heart reading does not present an older day as today', () {
    final old = DateTime(2026, 4, 3, 10).millisecondsSinceEpoch ~/ 1000;
    final d = PicoData(day: '2026-04-04', hrToday: [(t: old, v: 60)]);
    expect(heartReading(d, null).value, isNull);
  });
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
