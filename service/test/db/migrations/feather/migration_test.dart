// The schema checks come from `fvm dart run drift_dev make-migrations`; each
// step that touches data gets its own test with data below.
@TestOn('vm')
library;

import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:service/db/database.dart';
import 'package:test/test.dart';

import 'generated/schema.dart';
import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  // Every older version migrated to every newer one ends with the same schema
  // as a new database of that version
  group('Schema of every migration', () {
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('v1 → v2: the buckets keep their data, in alphabetical order', () async {
    const created = 1764000000;
    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.bucket, [
          const v1.BucketData(
            name: 'photos',
            description: 'Store photos',
            color: 0xFF00FF00,
            createdAt: created,
            updatedAt: created,
          ),
          const v1.BucketData(
            name: 'backups',
            createdAt: created,
            updatedAt: created,
          ),
        ]);
      },
      validateItems: (newDb) async {
        final rows = await (newDb.select(
          newDb.bucket,
        )..orderBy([(t) => OrderingTerm(expression: t.name)])).get();
        expect(rows, const [
          v2.BucketData(
            name: 'backups',
            createdAt: created,
            updatedAt: created,
            position: 0,
          ),
          v2.BucketData(
            name: 'photos',
            description: 'Store photos',
            color: 0xFF00FF00,
            createdAt: created,
            updatedAt: created,
            position: 1,
          ),
        ]);
      },
    );
  });
}
