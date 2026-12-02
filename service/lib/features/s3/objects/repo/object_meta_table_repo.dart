import 'package:drift/drift.dart';
import 'package:service/feather.dart';

/// An entry of one level of a bucket: an object, or a folder (the group of
/// the keys below it), whose [name] ends in `/`.
typedef LevelEntry = ({
  String name,
  bool isFolder,
  int size,
  int modified,
  String etag,
});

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

  /// One level of [bucketName], what is right under [prefix] (its objects and
  /// a folder per group of keys below), as [query] asks: searched, filtered
  /// and sorted, with folders first. Returns [limit] entries from the offset
  /// of the query, and how many there are in all.
  Future<(List<LevelEntry>, int)> findLevel(
    String bucketName, {
    required String prefix,
    required ObjectQuery query,
    required int limit,
    required DateTime now,
  }) async {
    final end = endOf(prefix);
    // SQLite counts characters, Dart's length UTF-16 units (2 for an emoji)
    final rest = 'substr(object_key, ${prefix.runes.length + 1})';
    // shortcut: reads every row under the prefix to tell its level from what
    // is deeper (the whole bucket from its root); a `parent` column with an
    // index makes it the level only, if a search of a big bucket gets slow
    final entries =
        'WITH below AS ('
        'SELECT $rest AS rest, size, modified, etag FROM object_meta '
        'WHERE bucket_name = ?'
        '${prefix.isEmpty ? '' : ' AND object_key >= ?'}'
        '${end == null ? '' : ' AND object_key < ?'}'
        '), entries AS ('
        "SELECT substr(rest, 1, instr(rest, '/')) AS name, 1 AS is_folder, "
        "0 AS size, 0 AS modified, '' AS etag "
        "FROM below WHERE instr(rest, '/') > 0 GROUP BY name "
        'UNION ALL '
        'SELECT rest, 0, size, modified, etag '
        "FROM below WHERE instr(rest, '/') = 0 AND rest != ''"
        ')';
    final variables = [
      Variable.withString(bucketName),
      if (prefix.isNotEmpty) Variable.withString(prefix),
      if (end != null) Variable.withString(end),
    ];

    // Only the search text is a variable: the rest are constants of the enums
    final where = <String>[];
    if (query.search case final search?) {
      where.add(r"name LIKE ? ESCAPE '\'");
      final literal = search.replaceAllMapped(
        RegExp(r'[\\%_]'),
        (match) => '\\${match[0]}',
      );
      variables.add(Variable.withString('%$literal%'));
    }
    if (query.hasFilters) where.add('is_folder = 0');
    if (query.types.isNotEmpty) {
      String anyOf(Iterable<String> extensions) =>
          extensions.map((e) => "name LIKE '%.$e'").join(' OR ');
      final known = anyOf(ObjectType.values.expand((type) => type.extensions));
      where.add(
        _any([
          for (final type in query.types)
            type == ObjectType.other ? 'NOT ($known)' : anyOf(type.extensions),
        ]),
      );
    }
    if (query.sizes.isNotEmpty) {
      const mib = ObjectSizeRange.mib;
      where.add(
        _any([
          for (final size in query.sizes)
            switch (size) {
              ObjectSizeRange.small => 'size < $mib',
              ObjectSizeRange.medium => 'size BETWEEN $mib AND ${100 * mib}',
              ObjectSizeRange.large => 'size > ${100 * mib}',
            },
        ]),
      );
    }
    if (query.ages.isNotEmpty) {
      where.add(
        _any([
          for (final age in query.ages)
            'modified ${age == ObjectAge.older ? '<' : '>='} '
                '${now.subtract(age.age).microsecondsSinceEpoch}',
        ]),
      );
    }
    final filter = where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}';

    final total = await _db
        .customSelect(
          '$entries SELECT COUNT(*) AS total FROM entries$filter',
          variables: variables,
          readsFrom: {_db.objectMetaTable},
        )
        .getSingle();
    final rows = await _db
        .customSelect(
          '$entries SELECT * FROM entries$filter '
          'ORDER BY is_folder DESC, ${query.sort.name} '
          '${query.ascending ? 'ASC' : 'DESC'}, name LIMIT ? OFFSET ?',
          variables: [
            ...variables,
            Variable.withInt(limit),
            Variable.withInt(query.offset),
          ],
          readsFrom: {_db.objectMetaTable},
        )
        .get();
    return (
      [
        for (final row in rows)
          (
            name: row.read<String>('name'),
            isFolder: row.read<int>('is_folder') == 1,
            size: row.read<int>('size'),
            modified: row.read<int>('modified'),
            etag: row.read<String>('etag'),
          ),
      ],
      total.read<int>('total'),
    );
  }

  /// `(a OR b)`: one of [conditions] is enough.
  static String _any(List<String> conditions) =>
      '(${conditions.map((c) => '($c)').join(' OR ')})';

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

  /// Deletes the rows of every key that starts with [prefix] (a folder) and
  /// returns how many were objects.
  Future<int> deleteByPrefix(String bucketName, String prefix) {
    return _deleteCounting(
      (tbl) =>
          tbl.bucketName.equals(bucketName) &
          // SQLite counts characters, Dart's length UTF-16 units (2 for an emoji)
          tbl.objectKey.substr(1, prefix.runes.length).equals(prefix),
    );
  }

  /// Deletes the rows of [bucketName] and returns how many were objects.
  Future<int> deleteByBucket(String bucketName) {
    return _deleteCounting((tbl) => tbl.bucketName.equals(bucketName));
  }

  /// Deletes the rows of [where] and returns how many were objects: a key
  /// ending in `/` is a folder.
  Future<int> _deleteCounting(
    Expression<bool> Function($ObjectMetaTableTable tbl) where,
  ) {
    return _db.transaction(() async {
      final objects = await (_db.delete(
        _db.objectMetaTable,
      )..where((tbl) => where(tbl) & tbl.objectKey.like('%/').not())).go();
      await (_db.delete(_db.objectMetaTable)..where(where)).go();
      return objects;
    });
  }
}
