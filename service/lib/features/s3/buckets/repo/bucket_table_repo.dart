import 'package:drift/drift.dart';
import 'package:service/feather.dart';

class BucketTableRepo {
  final AppDatabase _db;

  BucketTableRepo(this._db);

  /// Every bucket row in [sort]'s order, then by name. `objects` and `size`
  /// are not in the table: they come by name, and the service sorts them.
  Future<List<BucketTableData>> findAll({BucketSort sort = BucketSort.manual}) {
    final t = _db.bucketTable;
    final mode = sort.ascending ? OrderingMode.asc : OrderingMode.desc;
    return (_db.select(t)..orderBy([
          switch (sort.column) {
            // Rows without a place (folders made by hand) go last either way
            BucketSortColumn.position => (t) => OrderingTerm(
              expression: t.position,
              mode: mode,
              nulls: NullsOrder.last,
            ),
            BucketSortColumn.createdAt => (t) => OrderingTerm(
              expression: t.createdAt,
              mode: mode,
            ),
            BucketSortColumn.name => (t) => OrderingTerm(
              expression: t.name,
              mode: mode,
            ),
            BucketSortColumn.objects ||
            BucketSortColumn.size => (t) => OrderingTerm(expression: t.name),
          },
          (t) => OrderingTerm(expression: t.name),
        ]))
        .get();
  }

  Future<BucketTableData?> findByName(String name) {
    return (_db.select(
      _db.bucketTable,
    )..where((tbl) => tbl.name.equals(name))).getSingleOrNull();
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
      final others = (await findAll()).where((b) => !names.contains(b.name));
      var position = 0;
      for (final name in [...names, ...others.map((b) => b.name)]) {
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
