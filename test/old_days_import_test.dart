import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory dir;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('old_days');
    await databaseFactory.setDatabasesPath(dir.path);
  });
  tearDown(() async {
    await LocalDb.close();
    await dir.delete(recursive: true);
  });

  Future<void> day(Database db, String id, int version, double rmssd) async {
    await db.insert('day_result', {
      'day_id': id,
      'algo_version': version,
      'computed_at': 1,
      'payload_json': '{}',
      'finalized': 0,
    });
    await db.insert('metric_series', {
      'date': id,
      'key': 'rmssd',
      'value': rmssd,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  test('an old Edge copy only fills the days missing here', () async {
    LocalDb.dbName = 'old.db';
    var db = await LocalDb.instance;
    await day(db, '2026-04-01', 86, 40);
    await day(db, '2026-04-02', 86, 41);
    await day(db, '2026-04-02', kAlgoVersion + 40, 41);
    await day(db, '2026-04-10', 86, 99);
    await LocalDb.setCursor('health_export_through', '2026-02-01');
    await LocalDb.close();

    LocalDb.dbName = 'mine.db';
    db = await LocalDb.instance;
    await day(db, '2026-04-10', kAlgoVersion, 55);
    await LocalDb.setCursor('health_export_through', '2026-04-09');

    final counts = await LocalDb.importFromDbFile(p.join(dir.path, 'old.db'));
    expect(counts['_days'], 2);
    final rows = await db.query('day_result', orderBy: 'day_id');
    expect([for (final r in rows) r['day_id']], [
      '2026-04-01',
      '2026-04-02',
      '2026-04-10',
    ]);
    expect([for (final r in rows) r['finalized']], [1, 1, 0]);
    expect(
      [for (final r in await LocalDb.metricSeries('rmssd')) r['value']],
      [40, 41, 55],
    );
    expect(await LocalDb.getCursor('health_export_through'), '2026-04-09');
    expect(
      await LocalDb.getCursor(LocalDb.healthExportFloorCursor),
      '2026-04-11',
    );
  });
}
