import 'package:drift/drift.dart';
import 'package:service/feather.dart';

/// What the service did in a minute or in an hour, for every bucket together
/// (an empty [bucketName]) and for each one. A period without activity has no
/// row; `StatsService` adds to the rows of the current ones every few seconds.
class StatsTable extends Table {
  @override
  String get tableName => 'stats';

  /// Empty for the total, which is not the sum of the buckets: some requests
  /// have none (ListBuckets, the login). No foreign key because of it.
  TextColumn get bucketName => text()();

  TextColumn get resolution => textEnum<StatsResolution>()();

  /// When the period starts, in seconds since the epoch (UTC).
  IntColumn get periodStart => integer()();

  IntColumn get uploads => integer().withDefault(const Constant(0))();

  IntColumn get bytesIn => integer().withDefault(const Constant(0))();

  IntColumn get downloads => integer().withDefault(const Constant(0))();

  IntColumn get bytesOut => integer().withDefault(const Constant(0))();

  IntColumn get deletes => integer().withDefault(const Constant(0))();

  IntColumn get requests => integer().withDefault(const Constant(0))();

  IntColumn get errors => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {bucketName, resolution, periodStart};
}
