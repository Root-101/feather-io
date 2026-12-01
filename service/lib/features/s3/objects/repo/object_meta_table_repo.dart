import 'package:drift/drift.dart';
import 'package:service/feather.dart';

class ObjectMetaTableRepo {
  final AppDatabase _db;

  ObjectMetaTableRepo(this._db);

  Future<ObjectMetaTableData?> find(String bucketName, String key) {
    return (_db.select(_db.objectMetaTable)..where(
          (tbl) =>
              tbl.bucketName.equals(bucketName) & tbl.objectKey.equals(key),
        ))
        .getSingleOrNull();
  }

  Future<List<ObjectMetaTableData>> findByKeys(
    String bucketName,
    Iterable<String> keys,
  ) {
    return (_db.select(_db.objectMetaTable)..where(
          (tbl) => tbl.bucketName.equals(bucketName) & tbl.objectKey.isIn(keys),
        ))
        .get();
  }

  /// The size and date (microseconds) stored for every key of [bucketName],
  /// without the rest of the row: what the reconciliation compares.
  Future<Map<String, (int, int)>> findIndex(String bucketName) async {
    final t = _db.objectMetaTable;
    final rows =
        await (_db.selectOnly(t)
              ..addColumns([t.objectKey, t.size, t.modified])
              ..where(t.bucketName.equals(bucketName)))
            .get();
    return {
      for (final row in rows)
        row.read(t.objectKey)!: (row.read(t.size)!, row.read(t.modified)!),
    };
  }

  /// The first string after every key that starts with [prefix], in the order
  /// of the table (by code point, as S3): `photos0` for `photos/`. Null when
  /// nothing can come after them (no prefix).
  static String? endOf(String prefix) {
    final runes = prefix.runes.toList();
    while (runes.isNotEmpty) {
      var last = runes.removeLast();
      if (last == 0x10FFFF) continue;
      last++;
      // The surrogates are not characters
      if (last == 0xD800) last = 0xE000;
      return String.fromCharCodes([...runes, last]);
    }
    return null;
  }

  /// Up to [limit] rows of [bucketName] sorted by key, among those that start
  /// with [prefix]: the ones after [after], or from [from] on.
  Future<List<ObjectMetaTableData>> findRange(
    String bucketName, {
    String prefix = '',
    String? after,
    String? from,
    required int limit,
  }) {
    final end = endOf(prefix);
    return (_db.select(_db.objectMetaTable)
          ..where(
            (t) => Expression.and([
              t.bucketName.equals(bucketName),
              if (prefix.isNotEmpty) t.objectKey.isBiggerOrEqualValue(prefix),
              if (end != null) t.objectKey.isSmallerThanValue(end),
              if (after != null) t.objectKey.isBiggerThanValue(after),
              if (from != null) t.objectKey.isBiggerOrEqualValue(from),
            ]),
          )
          ..orderBy([(t) => OrderingTerm(expression: t.objectKey)])
          ..limit(limit))
        .get();
  }

  /// How many entries a listing of [prefix] has in all: its keys, or with a
  /// [delimiter] the keys of its level plus one per group below (the common
  /// prefixes).
  Future<int> countEntries(
    String bucketName, {
    String prefix = '',
    String? delimiter,
  }) async {
    final end = endOf(prefix);
    final grouped = delimiter != null && delimiter.isNotEmpty;
    // SQLite counts characters, Dart's length UTF-16 units (2 for an emoji)
    final rest = 'substr(object_key, ${prefix.runes.length + 1})';
    final entry = grouped
        ? 'DISTINCT CASE WHEN instr($rest, ?) > 0 '
              'THEN substr($rest, 1, instr($rest, ?)) ELSE $rest END'
        : '*';
    final row = await _db
        .customSelect(
          'SELECT COUNT($entry) AS entries FROM object_meta '
          'WHERE bucket_name = ?'
          '${prefix.isEmpty ? '' : ' AND object_key >= ?'}'
          '${end == null ? '' : ' AND object_key < ?'}',
          variables: [
            if (grouped) ...[
              Variable.withString(delimiter),
              Variable.withString(delimiter),
            ],
            Variable.withString(bucketName),
            if (prefix.isNotEmpty) Variable.withString(prefix),
            if (end != null) Variable.withString(end),
          ],
          readsFrom: {_db.objectMetaTable},
        )
        .getSingle();
    return row.read<int>('entries');
  }

  Future<void> save({
    required String bucketName,
    required String key,
    required String etag,
    required int size,
    required DateTime modified,
    required String headers,
  }) async {
    await _db
        .into(_db.objectMetaTable)
        .insertOnConflictUpdate(
          ObjectMetaTableCompanion.insert(
            bucketName: bucketName,
            objectKey: key,
            etag: etag,
            size: size,
            modified: modified.microsecondsSinceEpoch,
            headers: Value(headers),
          ),
        );
  }

  Future<void> delete(String bucketName, String key) async {
    await (_db.delete(_db.objectMetaTable)..where(
          (tbl) =>
              tbl.bucketName.equals(bucketName) & tbl.objectKey.equals(key),
        ))
        .go();
  }

  /// Deletes the rows of every key that starts with [prefix] (a folder).
  Future<void> deleteByPrefix(String bucketName, String prefix) async {
    await (_db.delete(_db.objectMetaTable)..where(
          (tbl) =>
              tbl.bucketName.equals(bucketName) &
              // SQLite counts characters, Dart's length UTF-16 units (2 for an emoji)
              tbl.objectKey.substr(1, prefix.runes.length).equals(prefix),
        ))
        .go();
  }

  Future<void> deleteByBucket(String bucketName) async {
    await (_db.delete(
      _db.objectMetaTable,
    )..where((tbl) => tbl.bucketName.equals(bucketName))).go();
  }
}
