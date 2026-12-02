import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:service/feather.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

import 'database.steps.dart';

part 'database.g.dart';

// Generate the code with: fvm dart run build_runner build. A change of the
// tables bumps [schemaVersion], runs `fvm dart run drift_dev make-migrations`
// (a snapshot per version in drift_schemas/, database.steps.dart and the tests
// in test/db/migrations/) and adds its step to [migration].

@DriftDatabase(
  tables: [
    AccessKeyGrantTable,
    AccessKeyTable,
    AnonymousRuleTable,
    BucketTable,
    ObjectMetaTable,
    StatsTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 3;

  /// One step per version, run in order from the version of the file
  /// (`PRAGMA user_version`). A published step is never edited: a mistake is
  /// fixed by a new step. Each step only sees the schema of its own version.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: stepByStep(
      // 1.2.0 → the manual order of the buckets
      from1To2: (m, schema) async {
        await m.addColumn(schema.bucket, schema.bucket.position);
        // The existing buckets keep the alphabetical order
        await m.database.customStatement(
          'UPDATE bucket SET position = '
          '(SELECT COUNT(*) FROM bucket b2 WHERE b2.name < bucket.name)',
        );
      },
      // 1.4.0 → the statistics of the Overview
      from2To3: (m, schema) async {
        await m.createTable(schema.stats);
      },
    ),
  );

  /// For the health check: true when SQLite answers a query (it throws
  /// otherwise).
  Future<bool> ping() async {
    await customSelect('SELECT 1').get();
    return true;
  }

  /// Folder of the database inside `STORAGE_VOLUME_PATH`. It starts with a
  /// dot, so it isn't a valid bucket and isn't listed.
  static const String folderName = '.db';

  static const String fileName = 'feather-io.sqlite';

  /// `STORAGE_VOLUME_PATH/.db/feather-io.sqlite`: the metadata lives in the
  /// same volume as the objects it describes.
  static String get defaultPath =>
      p.join(env.storageVolumePath, folderName, fileName);

  static QueryExecutor _openConnection() {
    final file = File(defaultPath);
    // SQLite creates the file but not its folder
    file.parent.createSync(recursive: true);
    return NativeDatabase.createInBackground(file, setup: _setUp);
  }

  /// WAL with `synchronous=NORMAL`: a write goes to the log without waiting
  /// for several fsyncs (the default rollback journal with `synchronous=FULL`
  /// made small uploads 5x slower, see `service/tool/benchmark/RESULTS.md`).
  /// A crash of the process loses nothing; a power loss may lose the last
  /// writes, never corrupt the database. Readers don't wait for a writer.
  static void _setUp(Database database) {
    database
      ..execute('PRAGMA journal_mode = WAL')
      ..execute('PRAGMA synchronous = NORMAL');
  }
}
