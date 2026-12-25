// The band erases a record once it is acknowledged, and the decoded row is
// pruned within days, so the original bytes have to land in the same commit.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:openstrap_edge/data/raw_history.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _hex(int i) => [
  0x2f,
  0x18,
  for (var k = 0; k < 94; k++) k < 4 ? (i >> (8 * k)) & 255 : k,
].map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_raw_history_test.db';
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });
  tearDownAll(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });

  test('records of different lengths come back byte for byte, in order', () {
    final hexes = ['2f18aabb', '', '2f', _hex(7), _hex(70000)];
    final packed = encodeRawHistory(hexes);
    expect(decodeRawHistory(packed.blob), hexes);
    expect(encodeRawHistory(hexes).digest, packed.digest);
  });

  test('a night of records takes well under half the space', () {
    final hexes = [for (var i = 0; i < 2000; i++) _hex(i)];
    expect(encodeRawHistory(hexes).blob.length, lessThan(2000 * 96 * .4));
  });

  test('a decoded record keeps its original bytes, once', () async {
    final raws = [
      for (var i = 0; i < 5000; i++)
        RawRecord(
          counter: 100 + i,
          packetType: 0x2f,
          hex: _hex(i),
          capturedAt: 1750000000000,
          recTs: 1750000000 + i,
        ),
    ];
    final samples = <Sample?>[
      for (final r in raws)
        Sample(
          tsEpoch: r.recTs!,
          counter: r.counter,
          hr: 60,
          spo2RedRaw: 1,
          spo2IrRaw: 1,
          skinTempRaw: 1,
        ),
    ];
    await LocalDb.commitSyncBatch(raws, samples, trimToken: 'aa');
    // The band sends the same chunk again when it missed the answer.
    await LocalDb.commitSyncBatch(raws, samples, trimToken: 'aa');
    final db = await LocalDb.instance;
    final rows = await db.query('raw_history', orderBy: 'first_ts');
    expect(rows.map((r) => r['records']), [4096, 904]);
    expect(rows.last['last_ts'], 1750000000 + 4999);
    expect(
      [for (final r in rows) ...decodeRawHistory(r['data']! as Uint8List)],
      [for (final r in raws) r.hex],
    );
  });
}
