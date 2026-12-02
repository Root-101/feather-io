import 'package:drift/drift.dart';
import 'package:service/feather.dart';

class StatsTableRepo {
  final AppDatabase _db;

  StatsTableRepo(this._db);

  /// Adds [counters] (by bucket, the total under `''`, and by the start of
  /// their minute) to the row of each minute and of its hour, in one
  /// transaction.
  Future<void> add(Map<String, Map<int, StatsCounters>> counters) async {
    final t = _db.statsTable;
    await _db.batch((batch) {
      for (final MapEntry(key: bucket, value: minutes) in counters.entries) {
        final hours = <int, StatsCounters>{};
        for (final MapEntry(key: minute, value: sum) in minutes.entries) {
          final hour = minute - minute % StatsResolution.hour.seconds;
          hours.putIfAbsent(hour, StatsCounters.new).add(sum);
        }
        for (final (resolution, periods) in [
          (StatsResolution.minute, minutes),
          (StatsResolution.hour, hours),
        ]) {
          for (final MapEntry(key: start, value: sum) in periods.entries) {
            batch.insert(
              t,
              StatsTableCompanion.insert(
                bucketName: bucket,
                resolution: resolution,
                periodStart: start,
                uploads: Value(sum.uploads),
                bytesIn: Value(sum.bytesIn),
                downloads: Value(sum.downloads),
                bytesOut: Value(sum.bytesOut),
                deletes: Value(sum.deletes),
                requests: Value(sum.requests),
                errors: Value(sum.errors),
              ),
              onConflict: DoUpdate<$StatsTableTable, StatsTableData>(
                (old) => StatsTableCompanion.custom(
                  uploads: old.uploads + Constant(sum.uploads),
                  bytesIn: old.bytesIn + Constant(sum.bytesIn),
                  downloads: old.downloads + Constant(sum.downloads),
                  bytesOut: old.bytesOut + Constant(sum.bytesOut),
                  deletes: old.deletes + Constant(sum.deletes),
                  requests: old.requests + Constant(sum.requests),
                  errors: old.errors + Constant(sum.errors),
                ),
              ),
            );
          }
        }
      }
    });
  }

  /// The rows of [bucket] (`''` for the total) at [resolution] that start at
  /// [from] or later, oldest first.
  Future<List<StatsTableData>> find({
    required String bucket,
    required StatsResolution resolution,
    required int from,
  }) {
    return (_db.select(_db.statsTable)
          ..where(
            (tbl) =>
                tbl.bucketName.equals(bucket) &
                tbl.resolution.equalsValue(resolution) &
                tbl.periodStart.isBiggerOrEqualValue(from),
          )
          ..orderBy([(tbl) => OrderingTerm.asc(tbl.periodStart)]))
        .get();
  }

  /// Deletes the rows at [resolution] that start before [before] and returns
  /// how many.
  Future<int> deleteBefore(StatsResolution resolution, int before) {
    return (_db.delete(_db.statsTable)..where(
          (tbl) =>
              tbl.resolution.equalsValue(resolution) &
              tbl.periodStart.isSmallerThanValue(before),
        ))
        .go();
  }

  Future<void> deleteByBucket(String bucketName) async {
    await (_db.delete(
      _db.statsTable,
    )..where((tbl) => tbl.bucketName.equals(bucketName))).go();
  }
}
