// A metric screen that says "Calculating" has to notice when it is done, an
// older skin-temperature night has to name its date, and the reset dialog has
// to be true about what it keeps.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Repo extends LocalRepository {
  int reads = 0;
  @override
  Future<Map<String, dynamic>> getChart(String metric,
      {int? from, int? to, Set<String> signals = const {}}) async {
    reads++;
    return const {'points': []};
  }

  @override
  Future<List<String>> availableDays() async => const [];
  @override
  Future<Map<String, dynamic>> getProfile() async => const {};
}

class _App extends AppState {
  _App() : super.forTesting();
  bool busy = false;
  @override
  bool get deriving => busy;
}

Future<void> _until(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_metric_reload_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });
  tearDownAll(() async {
    await LocalDb.close();
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the metric screen stops calculating when the pass ends',
      (t) async {
    t.view.physicalSize = const Size(390 * 2, 2400 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final db = await LocalDb.instance;
      await db.insert('compute_jobs', {
        'id': 'j',
        'type': 'derive_light',
        'scope': 'today',
        'state': 'running',
        'priority': 1,
        'created_at': 1,
        'updated_at': 1,
      });
    });
    final app = _App()..busy = true;
    addTearDown(app.dispose);
    final repo = _Repo();
    app.repo = repo;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const MetricDetail('steps'),
      ),
    ));
    final calculating = find.text('Calculating saved recordings');
    await _until(t, () => calculating.evaluate().isNotEmpty);
    expect(calculating, findsOneWidget);

    // Durable data moved: re-read, though the job is still marked running.
    final before = repo.reads;
    app.bumpInsights();
    await _until(t, () => repo.reads > before);
    expect(repo.reads, greaterThan(before));

    // The job is removed after the last tick. Only the pass ending says so.
    await t.runAsync(() => LocalDb.completeComputeJob('j'));
    app
      ..busy = false
      ..notifyListeners();
    await _until(t, () => calculating.evaluate().isEmpty);
    expect(calculating, findsNothing);
  });

  testWidgets('an older night keeps its date beside the calibration label',
      (t) async {
    t.view.physicalSize = const Size(390 * 2, 2400 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Future<void> show(bool older) => t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: HealthScreen(
              key: ValueKey(older),
              tab: 3,
              vitals: const VitalsData(),
              data: HealthData(today: {
                'status': {
                  'showing_prior_overnight': older,
                  'overnight_day': '2026-05-16',
                },
                'skin_temp': const {
                  'value': 0.4,
                  'confidence': .6,
                  'tier': 'ESTIMATE',
                  'calibration_label': 'Calibrating: 3 more nights needed',
                },
              }),
            ),
          ),
        ));
    await show(true);
    await t.pump();
    expect(find.text('Calibrating: 3 more nights needed · Saturday, 16 May'),
        findsOneWidget);
    await show(false);
    await t.pump();
    expect(find.text('Calibrating: 3 more nights needed'), findsOneWidget);
  });

  test('the reset dialog says backups are kept, in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final body = lookupAppLocalizations(locale).settingsResetBody;
      expect(body.split('\n\n'), hasLength(4), reason: '$locale');
      expect(body, isNot(contains('no copy anywhere')));
    }
    expect(lookupAppLocalizations(const Locale('en')).settingsResetBody,
        contains('Backup files and exports you already saved are kept'));
  });
}
