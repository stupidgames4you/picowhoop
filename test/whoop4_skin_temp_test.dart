// WHOOP 4 skin temperature comes from u16@72 of the v24 record, never from the
// u16@68 beside it, which follows ambient light.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/whoop4_skin_temp.dart';
import 'package:openstrap_edge/compute/derive_prepare.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/models.dart';
import 'package:openstrap_protocol/openstrap_protocol.dart' as proto;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// u16@72 = 0x015e = 350. Record from OpenStrap/edge's own test.
const _v24 =
    '2f1805f13ced01c261d2698848805454016202d802f5010000000000609f0fff80de233d'
    '3dda19be5c87a9be7b14803f0020dc463dda19be5c87a9be7b14803f16028402bc028602'
    '5e01000b010c020c0000000000370001510c000000000000';

// The same record with its first slot number broken: not this layout.
final _otherLayout = _v24.replaceRange(148, 150, '04');

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'whoop4_skin_temp_test.db';
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  });
  tearDownAll(LocalDb.close);

  test('reads the temperature field, and nothing from another layout', () {
    expect(whoop4SkinTemp(proto.hexToBytes(_v24)), 350);
    expect(whoop4SkinTemp(proto.hexToBytes(_otherLayout)), isNull);
    // The second thermometer reads 34.0; at 24.0 the two cannot both be right.
    final disagree = _v24.replaceRange(30, 34, 'f000');
    expect(whoop4SkinTemp(proto.hexToBytes(disagree)), isNull);
    expect(decodeSubstrate([_v24]).skinTemp, [350]);
    expect(decodeSubstrate([_otherLayout]).skinTemp, [0]);
  });

  test('is stored in its own column and read back for the night', () async {
    final r = proto.FirmwareAwareR24Decoder().decode(proto.hexToBytes(_v24))!;
    await LocalDb.insertRecord(
      RawRecord(
        counter: 1,
        packetType: 0x2f,
        hex: _v24,
        capturedAt: r.tsEpoch * 1000,
        recTs: r.tsEpoch,
      ),
      null,
    );
    final rows = await LocalDb.decodedOneHzBatchByRecTsRange(
      limit: 10,
      fromRecTs: r.tsEpoch,
      toRecTs: r.tsEpoch,
    );
    expect(rows.single['skin_temp_cand'], 350);
    expect(substrateFromDecodedPage(rows, const []).skinTemp, [350]);
  });

  test('a second stored before the column existed reads absent', () {
    final sub = substrateFromDecodedPage([
      {'rec_ts': 1000, 'hr': 60, 'skin_temp_raw': 888},
    ], const []);
    expect(sub.skinTemp, [0]);
  });

  test('deviations computed from the old reading are kept but not shown',
      () async {
    Future<void> night(String d, Map<String, double?> series) =>
        LocalDb.putDayResult(
          dayId: d,
          algoVersion: 1,
          payloadJson: '{}',
          windowJson: '{}',
          series: series,
        );
    await night('2026-01-01', {'skin_temp_adc': 888, 'skin_temp_z': 1.5});
    await night('2026-01-02', {'skin_temp_night': 341, 'skin_temp_z': 0.4});
    await night('2026-01-03', {'skin_temp_z': 0.2}); // imported history

    final shown = await LocalDb.metricSeries('skin_temp_z');
    expect([for (final r in shown) r['date']], ['2026-01-02', '2026-01-03']);
    final db = await LocalDb.instance;
    expect(
      await db.query('metric_series',
          where: 'key = ? AND date = ?',
          whereArgs: ['skin_temp_z', '2026-01-01']),
      hasLength(1),
    );
  });
}
