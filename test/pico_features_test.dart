import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/pico/pico_data.dart';
import 'package:openstrap_edge/ui2/pico/pico_feature_screens.dart';
import 'package:openstrap_edge/ui2/pico/pico_health.dart';
import 'package:openstrap_edge/ui2/pico/pico_week.dart';
import 'package:openstrap_edge/ui2/theme.dart';

class FakeRepo extends LocalRepository {
  final bool full;
  FakeRepo(this.full);
  @override
  Future<Map<String, dynamic>> getToday() async => full
      ? {
          'status': {'today_day': '2026-04-12'},
          'coach': {
            'strain_target': {'low': 9, 'high': 14},
          },
        }
      : {
          'status': {'today_day': '2026-04-12'},
        };
  @override
  Future<Map<String, dynamic>> getInsights() async => full
      ? {
          'sleep_coach': {
            'need': {
              'value': {'need_sec': 28800},
            },
            'bedtime': {
              'value': {'bedtime_min_of_day': 1390},
            },
          },
          'sleep_debt': {
            'value': {'debt_hours': -.5},
          },
        }
      : {'stale': true};
  @override
  Future<List<double>> strainByNow({DateTime? now}) async =>
      full ? [1, 2, 3, 4, 5] : [];
  @override
  Future<Map<String, dynamic>> getChart(
    String metric, {
    int? from,
    int? to,
    Set<String> signals = const {},
  }) async => full && metric == 'resp_rate'
      ? {
          'points': [
            {
              't': DateTime(2026, 4, 11, 12).millisecondsSinceEpoch ~/ 1000,
              'v': 14.5,
            },
          ],
        }
      : {};
  @override
  Future<Map<String, dynamic>> getStillStress() async => full
      ? {
          'score': 52,
          'days_have': 7,
          'days_need': 7,
          'still_min': 320,
          'points': [
            {'t': 100, 'v': 52},
          ],
        }
      : {};
}

class FewRepo extends FakeRepo {
  FewRepo() : super(true);
  @override
  Future<List<double>> strainByNow({DateTime? now}) async => [1, 2, 3, 4];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'pico_features_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(path.join(dir, LocalDb.dbName));
  });
  tearDownAll(() async {
    await LocalDb.close();
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(path.join(dir, LocalDb.dbName));
  });
  List<DayValue> history(int n, double v) => [
    for (var i = 1; i <= n; i++) (day: weekShift('2026-04-12', -i), v: v),
  ];
  test('health range, missing data, learning and skin sign', () {
    PicoData sample(int n, double? breathing) => PicoData(
      day: '2026-04-12',
      resp: breathing,
      skinDelta: -.4,
      series: {
        PicoMetric.breathing: history(n, 14),
        PicoMetric.skinTemp: history(n, 0),
      },
    );
    expect(healthCheck(sample(7, 14)).first.state, HealthCheckState.usual);
    expect(healthCheck(sample(7, 15.1)).first.state, HealthCheckState.unusual);
    expect(healthCheck(sample(6, 14)).first.state, HealthCheckState.learning);
    expect(healthCheck(sample(7, null)).first.state, HealthCheckState.noData);
    expect(healthValue(healthCheck(sample(7, 14)).last, -.4), '−0.4 °C');
  });
  test('week handles gaps, thresholds and excludes today for strain', () {
    final d = PicoData(
      day: '2026-04-12',
      strain: const Metric(value: 21),
      series: {
        PicoMetric.strain: history(3, 20),
        PicoMetric.hrv: history(2, 50),
      },
    );
    expect(weekValue(d, PicoMetric.strain).average, 20);
    expect(weekValue(d, PicoMetric.strain).previous, isNull);
    expect(weekValue(d, PicoMetric.hrv).average, isNull);
    final compared = PicoData(
      day: '2026-04-12',
      series: {
        PicoMetric.hrv: [
          for (var i = 1; i <= 14; i++)
            (day: weekShift('2026-04-12', -i), v: i <= 6 ? 54 : 50),
        ],
      },
    );
    expect(
      weekValue(compared, PicoMetric.hrv).change(PicoMetric.hrv),
      '4 above the week before',
    );
    expect(weekRange(d.day), 'Mon 6 to Sun 12 Apr');
  });
  test(
    'load reads envelopes, targets and median; missing remains null',
    () async {
      final d = await PicoData.load(FakeRepo(true));
      expect(d.needMin, 480);
      expect(d.bedtimeMin, 1390);
      expect(d.debtMin, 0);
      expect(d.targetLo, closeTo(strainPercent(9), .001));
      expect(d.targetHi, closeTo(strainPercent(14), .001));
      expect(d.usualStrainNow, closeTo(strainPercent(3), .001));
      expect(d.series[PicoMetric.breathing], [(day: '2026-04-11', v: 14.5)]);
      expect(d.stress.score, 52);
      expect(d.stress.points.single.v, 52);
      expect(d.stress.hasStillMin, isTrue);
      expect((await PicoData.load(FewRepo())).usualStrainNow, isNull);
      final missing = await PicoData.load(FakeRepo(false));
      expect([
        missing.needMin,
        missing.bedtimeMin,
        missing.debtMin,
        missing.targetLo,
        missing.targetHi,
        missing.usualStrainNow,
      ], everyElement(isNull));
    },
  );
  test('strain wording compares the same time of day', () {
    PicoData d(double usual) => PicoData(
      day: '2026-04-12',
      strain: const Metric(value: 10.5),
      usualStrainNow: usual,
    );
    expect(verdict(PicoMetric.strain, d(48)), 'About your usual by now');
    expect(
      verdict(PicoMetric.strain, d(40)),
      '10 points above your usual by now',
    );
    expect(
      verdict(PicoMetric.strain, d(60)),
      '10 points below your usual by now',
    );
  });
  for (final scale in [1.0, 2.0]) {
    for (final full in [false, true]) {
      final d = PicoData(
        day: '2026-04-12',
        resp: full ? 14 : null,
        hrv: full ? const Metric(value: 55) : Metric.empty,
        rhr: full ? const Metric(value: 58) : Metric.empty,
        sleepMin: full ? const Metric(value: 450) : Metric.empty,
        recovery: full ? const Metric(value: 70) : Metric.empty,
        strain: full ? const Metric(value: 10) : Metric.empty,
        skinDelta: full ? .2 : null,
        series: full
            ? {
                PicoMetric.hrv: history(14, 50),
                PicoMetric.heart: history(14, 58),
                PicoMetric.sleep: history(14, 420),
                PicoMetric.recovery: history(14, 70),
                PicoMetric.strain: history(14, 40),
                PicoMetric.breathing: history(8, 14),
                PicoMetric.skinTemp: history(8, 0),
              }
            : {},
        stress: full
            ? PicoStress(
                score: 50,
                stillMin: 320,
                hasStillMin: true,
                points: [
                  (
                    t: DateTime(2026, 4, 12, 12).millisecondsSinceEpoch ~/ 1000,
                    v: 50,
                  ),
                ],
              )
            : const PicoStress(),
      );
      for (final screen in [
        PicoHealthCheck(data: d),
        PicoStressDetail(data: d),
        PicoWeek(data: d),
      ]) {
        testWidgets('${screen.runtimeType} scale $scale full $full', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 844);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.dark),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(390, 844),
                  textScaler: TextScaler.linear(scale),
                ),
                child: screen,
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.drag(find.byType(ListView), const Offset(0, -600));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
