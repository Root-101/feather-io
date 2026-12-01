import 'package:drift/drift.dart';
import 'package:service/feather.dart';

/// A row of the `bucket` table with the statistics of its objects, which are
/// the rows of `object_meta` (folders left out).
typedef BucketWithStats = ({
  BucketTableData bucket,
  int objects,
  int size,
  DateTime? lastModified,
});

class BucketTableRepo {
  final AppDatabase _db;

  BucketTableRepo(this._db);

  /// Every bucket in [sort]'s order, then by name.
  Future<List<BucketWithStats>> findAll({
    BucketSort sort = BucketSort.manual,
  }) => _withStats(sort: sort);

  Future<BucketWithStats?> findByName(String name) async =>
      (await _withStats(name: name)).firstOrNull;

  Future<List<BucketWithStats>> _withStats({
    BucketSort sort = BucketSort.manual,
    String? name,
  }) {
    final t = _db.bucketTable;
    final m = _db.objectMetaTable;
    final objects = m.objectKey.count();
    final size = m.size.sum();
    final modified = m.modified.max();
    final mode = sort.ascending ? OrderingMode.asc : OrderingMode.desc;

    final query =
        _db.select(t).join([
            leftOuterJoin(
              m,
              // A key ending in `/` is a folder, not an object
              m.bucketName.equalsExp(t.name) & m.objectKey.like('%/').not(),
              useColumns: false,
            ),
          ])
          ..addColumns([objects, size, modified])
          ..groupBy([t.name])
          ..orderBy([
            switch (sort.column) {
              // Rows without a place (folders made by hand) go last either way
              BucketSortColumn.position => OrderingTerm(
                expression: t.position,
                mode: mode,
                nulls: NullsOrder.last,
              ),
              BucketSortColumn.createdAt => OrderingTerm(
                expression: t.createdAt,
                mode: mode,
              ),
              BucketSortColumn.name => OrderingTerm(
                expression: t.name,
                mode: mode,
              ),
              BucketSortColumn.objects => OrderingTerm(
                expression: objects,
                mode: mode,
              ),
              // No rows, no sum: an empty bucket weighs 0
              BucketSortColumn.size => OrderingTerm(
                expression: coalesce([size, const Constant(0)]),
                mode: mode,
              ),
            },
            OrderingTerm(expression: t.name),
          ]);
    if (name != null) query.where(t.name.equals(name));

    return query.map((row) {
      final last = row.read(modified);
      return (
        bucket: row.readTable(t),
        objects: row.read(objects) ?? 0,
        size: row.read(size) ?? 0,
        lastModified: last == null
            ? null
            : DateTime.fromMicrosecondsSinceEpoch(last, isUtc: true),
      );
    }).get();
  }

  /// Creates the row of a bucket, last in the manual order, or replaces the
  /// description and color of an existing one (its place stays).
  Future save({required String name, String? description, int? color}) async {
    await _db
        .into(_db.bucketTable)
        .insert(
          BucketTableCompanion.insert(
            name: name,
            description: Value(description),
            color: Value(color),
            createdAt: Value(utcNow()),
            updatedAt: Value(utcNow()),
            position: Value(await _nextPosition()),
          ),
          onConflict: DoUpdate(
            (old) => BucketTableCompanion.custom(
              description: Variable(description),
              color: Variable(color),
              updatedAt: Variable(utcNow()),
            ),
          ),
        );
  }

  /// Gives a row to the buckets that have a folder and none (made by hand, or
  /// before the service kept them), last in the manual order. [createdAt]
  /// gives each one's date.
  Future<void> ensure(Map<String, DateTime> createdAt) async {
    if (createdAt.isEmpty) return;
    final t = _db.bucketTable;
    final known = await (_db.selectOnly(
      t,
    )..addColumns([t.name])).map((row) => row.read(t.name)!).get();
    final missing = createdAt.keys.toSet().difference(known.toSet()).toList()
      ..sort();
    if (missing.isEmpty) return;

    var position = await _nextPosition();
    await _db.batch((batch) {
      for (final name in missing) {
        batch.insert(
          t,
          BucketTableCompanion.insert(
            name: name,
            createdAt: Value(createdAt[name]!),
            updatedAt: Value(createdAt[name]!),
            position: Value(position++),
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    });
  }

  /// The manual order: [names] get the places 0, 1, 2…; rows left out keep
  /// theirs, after them. Every name must have a row.
  Future<void> savePositions(List<String> names) async {
    final t = _db.bucketTable;
    await _db.transaction(() async {
      // The others go after the list, in the order they had
      final others = (await findAll())
          .map((b) => b.bucket.name)
          .where((name) => !names.contains(name));
      var position = 0;
      for (final name in [...names, ...others]) {
        await (_db.update(t)..where((tbl) => tbl.name.equals(name))).write(
          BucketTableCompanion(position: Value(position++)),
        );
      }
    });
  }

  Future delete(String name) async {
    await (_db.delete(
      _db.bucketTable,
    )..where((tbl) => tbl.name.equals(name))).go();
  }

  Future<int> _nextPosition() async {
    final t = _db.bucketTable;
    final max = t.position.max();
    final row = await (_db.selectOnly(t)..addColumns([max])).getSingle();
    return (row.read(max) ?? -1) + 1;
  }
}
