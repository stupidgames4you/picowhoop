import 'dart:io' show Directory, Platform;

import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Uses a native SQLite file on desktop platforms. [LocalDb] obtains its path
/// through `getDatabasesPath()`, which the FFI factory resolves to a durable
/// machine-local directory rather than browser IndexedDB.
Future<void> configureDatabaseFactory() async {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final support = await getApplicationSupportDirectory();
    final ledgerDirectory = Directory('${support.path}${Platform.pathSeparator}ledger');
    await ledgerDirectory.create(recursive: true);
    await databaseFactory.setDatabasesPath(ledgerDirectory.path);
  }
}
