// Re-derives days of an exported Edge database with the CURRENT code, so stored
// numbers can be compared with what this build would say. Works on a copy.
//
//   APP_DB=C:/path/copy.db DAYS=2026-09-15,2026-09-17 \
//     flutter test --no-pub -r expanded tool/rederive_export_test.dart
//
// Skipped unless both are set. APP_DB is MODIFIED (migrated and re-derived):
// point it at a copy, never at the only export.
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final path = Platform.environment['APP_DB'];
  final days = Platform.environment['DAYS'];
  test(
    're-derive exported days',
    () async {
      expect(File(path!).existsSync(), isTrue);
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await databaseFactory.setDatabasesPath(p.dirname(path));
      LocalDb.dbName = p.basename(path);
      final n = await DerivationEngine(log: print)
          .runDays(const Profile(), days!.split(',').toSet(), force: true);
      print('derived $n day(s) at v$kAlgoVersion');
      await LocalDb.close();
    },
    skip: path == null || days == null ? 'APP_DB / DAYS not set' : null,
    timeout: Timeout.none,
  );
}
