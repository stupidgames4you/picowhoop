// Home's Ledger scores on a small phone, and its analysis strip at rest.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/fitness/optical_signal_trend.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';

const _data = HomeData(
  dayId: '2026-05-20',
  readiness: Metric(note: 'need_baseline:have=5,need=14'),
  strain: Metric(value: 14.2, confidence: .6, tier: MetricTier.estimate),
  sleepMin: Metric(value: 465, confidence: .8, tier: MetricTier.estimate),
  storedDerivedDays: 12,
);

Future<void> _phone(WidgetTester t, Widget child, {double scale = 1}) async {
  t.view.physicalSize = const Size(375 * 2, 2400 * 2);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    builder: (c, w) => MediaQuery(
      data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
      child: w!,
    ),
    home: Scaffold(body: child),
  ));
  await t.pump();
}

void _onOneLine(WidgetTester t, String text) {
  final box = t.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)));
  final tops = box
      .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length))
      .map((b) => b.top.round())
      .toSet();
  expect(tops, hasLength(1), reason: '"$text" broke across lines');
}

void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('ledger values stay whole at 375 pt, text ${scale}x',
        (t) async {
      await _phone(
        t,
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: S.x4),
          child: SingleChildScrollView(child: LedgerScoreBoard(d: _data)),
        ),
        scale: scale,
      );
      expect(t.takeException(), isNull);
      for (final s in ['7h 45m', '14.2', 'Calibrating', 'RECOVERY']) {
        _onOneLine(t, s);
        final r = t.getRect(find.text(s));
        expect(r.left, greaterThanOrEqualTo(S.x4));
        expect(r.right, lessThanOrEqualTo(375 - S.x4));
      }
      final strain = t.getTopLeft(find.text('14.2'));
      final sleep = t.getTopLeft(find.text('7h 45m'));
      if (scale > 1.3) {
        expect(sleep.dy, greaterThan(strain.dy), reason: 'stacked');
      } else {
        expect(sleep.dx, greaterThan(strain.dx), reason: 'side by side');
      }
    });
  }

  test('analysed days on disk are not a reason to show the strip', () {
    bool show({
      bool deriving = false,
      bool pending = false,
      bool failed = false,
      bool succeeded = false,
      bool computing = false,
    }) =>
        showAnalysisStrip(
          deriving: deriving,
          pending: pending,
          failed: failed,
          succeededRecently: succeeded,
          computing: computing,
        );
    expect(show(), isFalse);
    expect(show(deriving: true), isTrue);
    expect(show(pending: true), isTrue);
    expect(show(failed: true), isTrue);
    expect(show(succeeded: true), isTrue);
    expect(show(computing: true), isTrue);
  });

  Future<void> home(WidgetTester t, AppState app, HomeData d) => _phone(
        t,
        ChangeNotifierProvider<AppState>.value(
          value: app,
          child: HomeScreen(data: d, hour: 9),
        ),
      );

  testWidgets('an idle Home shows no analysis card and no bar', (t) async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    await home(t, app, _data);
    expect(find.text('Preparing scores'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a failure is shown without a running bar', (t) async {
    final app = AppState.forTesting()..deriveLastError = 'It broke';
    addTearDown(app.dispose);
    await home(t, app, _data);
    expect(find.text('Analysis failed'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  test('queued copy does not mention the web on a phone', () {
    for (final days in [0, 3]) {
      final copy = analysisProgressCopy(
        deriving: false,
        pending: true,
        index: 0,
        total: 0,
        day: null,
        heavy: false,
        diag: const {},
        storedDerivedDays: days,
      );
      expect(copy.body, isNot(contains('web')));
    }
  });

  test('Home loads without an optical trend, but not without its day',
      () async {
    final d = await HomeData.load(_Repo());
    expect(d.dayId, '2026-05-20');
    expect(d.opticalTrend.direction, OpticalSignalDirection.unavailable);
    await expectLater(HomeData.load(_Repo(broken: true)), throwsStateError);
  });
}

/// Leaves `getOpticalSignalTrend` on its throwing default.
class _Repo extends LocalRepository {
  _Repo({this.broken = false});
  final bool broken;

  @override
  Future<Map<String, dynamic>> getToday() async => broken
      ? throw StateError('locked')
      : const {
          'status': {'today_day': '2026-05-20'}
        };
  @override
  Future<Map<String, dynamic>> getInsights() async => const {};
  @override
  Future<Map<String, dynamic>> getProfile() async => const {};
}
