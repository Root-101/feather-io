import 'package:drift/drift.dart';

class BucketTable extends Table {
  @override
  String get tableName => 'bucket';

  TextColumn get name => text()();

  TextColumn get description => text().nullable()();

  IntColumn get color => integer().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  /// Place in the manual order of the bucket list (0 first). Null for a bucket
  /// whose folder was created by hand before it got a row: it goes last.
  IntColumn get position => integer().nullable()();

  @override
  Set<Column> get primaryKey => {name};
}
