// Loads a raw WHOOP 4 download (tool/whoop4_download.py) into a fresh app
// database through the app's OWN frame handler and commit path, derives every
// day, and prints the numbers — so a real night can be checked on a computer.
//
//   BAND_RAW=C:/path/band-raw.sqlite OUT_DB=C:/path/app.db \
//     flutter test --no-pub -r expanded tool/load_band_raw_test.dart
//
// Skipped unless both are set. The source is opened read-only; OUT_DB must not
// exist yet. Nothing talks to a band: the link is a stub that swallows writes.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/ble_engine.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final rawPath = Platform.environment['BAND_RAW'];
  final outPath = Platform.environment['OUT_DB'];

  test(
    'load a raw download and derive it',
    () async {
      expect(File(outPath!).existsSync(), isFalse, reason: '$outPath exists');
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await databaseFactory.setDatabasesPath(p.dirname(outPath));
      LocalDb.dbName = p.basename(outPath);

      final src = await databaseFactory.openDatabase(
        rawPath!,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      final rows = await src.query(
        'frame',
        columns: ['type', 'hex'],
        where: 'type IN (47, 48, 49, 50)',
        orderBy: 'id',
      );
      await src.close();

      final engine = BleEngine(
        onRecord: (_, _) async {},
        onState: (_) {},
        log: Platform.environment['VERBOSE'] == null ? (_) {} : print,
      );
      // Every end-of-burst marker is answered once its rows are committed.
      var bursts = 0, answers = 0;
      engine.debugInstallFakeLink(
        onWrite: (_) async {
          answers++;
          return true;
        },
        onCommit: (raws, samples, trimTokenHex, {archives, deviceFamily}) =>
            LocalDb.commitSyncBatch(
          raws,
          samples,
          trimToken: trimTokenHex,
          archives: archives,
          deviceFamily: deviceFamily,
        ),
      );

      var records = 0;
      for (final r in rows) {
        final hex = r['hex'] as String;
        final raw = Uint8List.fromList([
          for (var i = 0; i < hex.length; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ]);
        final frame = parseFrame(raw);
        if (frame == null || !frame.valid) fail('bad stored frame: $hex');
        if (r['type'] == 47) records++;
        engine.debugReceiveFrame(frame, role: 'data');
        if (r['type'] == 49 && raw[6] == 2) {
          bursts++;
          // Commits are real disk work, so wait for the answer, not for a
          // number of event-loop turns: reading early sees an empty night.
          final sw = Stopwatch()..start();
          while (answers < bursts && sw.elapsed.inSeconds < 30) {
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          expect(answers, greaterThanOrEqualTo(bursts),
              reason: 'burst $bursts was never committed');
        }
      }

      final db = await LocalDb.instance;
      Future<List<Map<String, Object?>>> q(String sql) => db.rawQuery(sql);
      final stored = await q(
        "SELECT COUNT(*) n, MIN(rec_ts) lo, MAX(rec_ts) hi, "
        "SUM(hr > 0) with_hr FROM decoded_onehz",
      );
      print('records in download: $records  stored: ${stored.first}');
      // A loader that quietly stores nothing looks exactly like an empty night.
      expect(records == 0 || (stored.first['n'] as int) > 0, isTrue,
          reason: '$records records in the download, none stored');
      print('archived: ${await q('SELECT reason, COUNT(*) n FROM raw_archive GROUP BY reason')}');

      final days = {
        for (final r in await q(
          "SELECT DISTINCT date(rec_ts, 'unixepoch', 'localtime') d "
          'FROM decoded_onehz',
        ))
          r['d'] as String,
      };
      await DerivationEngine().runDays(const Profile(), days, force: true);
      for (final r in await q(
        'SELECT date, key, value FROM metric_series ORDER BY date, key',
      )) {
        print('${r['date']}  ${r['key']}  ${r['value']}');
      }
      await LocalDb.close();
    },
    skip: rawPath == null || outPath == null ? 'BAND_RAW / OUT_DB not set' : null,
    timeout: Timeout.none,
  );
}
