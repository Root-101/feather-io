import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:service/feather.dart';

/// Object metadata (`object_meta` table), a row per object and per folder with
/// a marker: its size and date, the ETag, which is the md5 of the content (or
/// S3's multipart one, `md5(part md5s)-N`), and the headers it was uploaded
/// with. They are stored when the object is written; if the file changed
/// outside the service, [reconcileBucket] fixes the row and the ETag is
/// computed by reading the file the next time it is asked for.
class ObjectMetaService {
  /// ETag of an empty object (and of folders).
  static final String emptyEtag = md5.convert(const []).toString();

  final ObjectMetaTableRepo repo = di.find();

  /// How many rows [metaOf] keeps in memory.
  static const int cacheSize = 10000;

  /// The rows of the objects read last, by `bucket/key`, the oldest first: a
  /// GET of a hot object doesn't ask SQLite for its row again. Every write of
  /// the table goes through this class and drops its row from here, and a row
  /// is only used while it matches the size and date of its file.
  final Map<String, ObjectMetaTableData> _cache = {};

  /// Grows with every write: a row read before one is not cached after it.
  int _writes = 0;

  void _drop(String bucketName, String key) {
    _writes++;
    _cache.remove('$bucketName/$key');
  }

  void _dropAll() {
    _writes++;
    _cache.clear();
  }

  /// Stores the metadata of [file], just written to [bucketName]/[key].
  Future<void> save({
    required String bucketName,
    required String key,
    required File file,
    required String etag,
    FileStat? stat,
    Map<String, String> headers = const {},
  }) async {
    stat ??= await file.stat();
    await repo.save(
      bucketName: bucketName,
      key: key,
      etag: etag,
      size: stat.size,
      modified: stat.modified,
      headers: jsonEncode(headers),
    );
    _drop(bucketName, key);
  }

  /// The metadata of [file]; the ETag is computed if it isn't stored or is stale.
  Future<ObjectMetaModel> metaOf({
    required String bucketName,
    required String key,
    required File file,
    FileStat? stat,
  }) async {
    final fileStat = stat ?? await file.stat();
    final id = '$bucketName/$key';
    final writes = _writes;
    final stored = _cache.remove(id) ?? await repo.find(bucketName, key);
    final headers = stored == null ? <String, String>{} : _headers(stored);
    if (stored != null && _matches(stored, fileStat)) {
      // Back in as the newest; not if a write went by while it was read
      if (writes == _writes) {
        _cache[id] = stored;
        if (_cache.length > cacheSize) _cache.remove(_cache.keys.first);
      }
      return ObjectMetaModel(etag: stored.etag, headers: headers);
    }
    final etag = await _compute(bucketName, key, file, fileStat, headers);
    return ObjectMetaModel(etag: etag, headers: headers);
  }

  Future<void> forget(String bucketName, String key) async {
    await repo.delete(bucketName, key);
    _drop(bucketName, key);
  }

  /// Forgets everything under the folder [prefix] and returns how many
  /// objects it had.
  Future<int> forgetFolder(String bucketName, String prefix) async {
    final objects = await repo.deleteByPrefix(
      bucketName,
      prefix.endsWith('/') ? prefix : '$prefix/',
    );
    _dropAll();
    return objects;
  }

  /// Forgets the whole bucket and returns how many objects it had.
  Future<int> forgetBucket(String bucketName) async {
    final objects = await repo.deleteByBucket(bucketName);
    _dropAll();
    return objects;
  }

  /// How many files of a bucket go by between two progress lines of
  /// [reconcileBucket].
  static const int reconcileProgressEvery = 10000;

  /// Makes the rows of [bucketName] say what its folder [dir] holds: a file
  /// the table doesn't know gets its row, one that changed its new size and
  /// date, and a row whose file is gone is deleted. It is what the listings
  /// and the statistics of the bucket read, and files change outside the
  /// service (copied or deleted by hand, a process that died halfway).
  ///
  /// The ETag of a new or changed file is left empty: it is computed the first
  /// time the object is read, not here for a whole volume.
  Future<ReconcileResult> reconcileBucket(
    String bucketName,
    Directory dir,
  ) async {
    final result = ReconcileResult();
    final stored = await repo.findIndex(bucketName);
    final seen = <String>{};

    void unreadable(Object error, [String? key]) {
      result.errors++;
      logger.warning(
        'Could not read a file of the volume while reconciling',
        error: error,
        fields: {'bucket': bucketName, 'key': ?key},
      );
    }

    // An unreadable subfolder is an error of the stream: the walk goes on
    final files = dir
        .list(recursive: true)
        .handleError((Object error) => unreadable(error));
    await for (final entity in files) {
      if (entity is! File) continue;
      final relative = p
          .relative(entity.path, from: dir.path)
          .replaceAll('\\', '/');
      // The marker of a folder is the key "folder/"; the bucket has none
      final isFolder = p.posix.basename(relative) == S3Validator.folderMarker;
      if (isFolder && !relative.contains('/')) continue;
      final key = isFolder ? '${p.posix.dirname(relative)}/' : relative;
      if (!S3Validator.isValidKey(key)) {
        result.skipped++;
        continue;
      }

      seen.add(key);
      result.files++;
      if (result.files % reconcileProgressEvery == 0) {
        logger.info(
          'Reconciling a bucket',
          fields: {'bucket': bucketName, 'files': result.files},
        );
      }
      try {
        final stat = await entity.stat();
        if (stored[key] case (final size, final modified)
            when size == stat.size &&
                modified == stat.modified.microsecondsSinceEpoch) {
          continue;
        }
        await _reconcileKey(bucketName, key, entity, result);
      } on FileSystemException catch (e) {
        unreadable(e, key);
      }
    }

    // Rows without a file. Only when the whole folder could be read: a row
    // holds the headers of its object, and a folder that can't be read today
    // (permissions, a disk that fails) is not a deleted one
    if (result.errors == 0) {
      for (final key in stored.keys) {
        if (seen.contains(key)) continue;
        final file = File(
          key.endsWith('/')
              ? p.join(dir.path, key, S3Validator.folderMarker)
              : p.join(dir.path, key),
        );
        await _reconcileKey(bucketName, key, file, result);
      }
    }
    return result;
  }

  /// Fixes the row of [key] from its [file] as it is now, in the queue of the
  /// key: an upload or a delete of it that ran meanwhile already left the row
  /// right, and is not overwritten with what the walk saw before.
  Future<void> _reconcileKey(
    String bucketName,
    String key,
    File file,
    ReconcileResult result,
  ) => ObjectService.forKey(bucketName, key, () async {
    final stat = await file.stat();
    final row = await repo.find(bucketName, key);
    if (stat.type != FileSystemEntityType.file) {
      if (row != null) {
        await repo.delete(bucketName, key);
        _drop(bucketName, key);
        result.removed++;
      }
      return;
    }
    if (row != null &&
        row.size == stat.size &&
        row.modified == stat.modified.microsecondsSinceEpoch) {
      return;
    }
    await repo.save(
      bucketName: bucketName,
      key: key,
      // A folder is an empty object; the md5 of a file waits for its first read
      etag: key.endsWith('/') ? emptyEtag : '',
      size: stat.size,
      modified: stat.modified,
      headers: row?.headers ?? '{}',
    );
    _drop(bucketName, key);
    row == null ? result.added++ : result.updated++;
  });

  /// False when the file changed since its row was written, or when its ETag
  /// is still to be computed (a row made by [reconcileBucket]).
  bool _matches(ObjectMetaTableData row, FileStat stat) =>
      row.etag.isNotEmpty &&
      row.size == stat.size &&
      row.modified == stat.modified.microsecondsSinceEpoch;

  Map<String, String> _headers(ObjectMetaTableData row) {
    try {
      return (jsonDecode(row.headers) as Map<String, dynamic>).map(
        (name, value) => MapEntry(name, value.toString()),
      );
    } catch (_) {
      return {};
    }
  }

  Future<String> _compute(
    String bucketName,
    String key,
    File file,
    FileStat stat,
    Map<String, String> headers,
  ) async {
    final etag = (await md5.bind(file.openRead()).first).toString();
    await repo.save(
      bucketName: bucketName,
      key: key,
      etag: etag,
      size: stat.size,
      modified: stat.modified,
      headers: jsonEncode(headers),
    );
    _drop(bucketName, key);
    return etag;
  }
}

/// Writes an upload to disk while computing its md5.
class Md5Tap {
  /// How much of an upload is kept to write it at once. The body arrives in
  /// pieces of a few KiB, and a call to the disk per piece cost as much as the
  /// md5; with bigger blocks the disk also writes one while the next is hashed.
  /// Not bigger: hashing a block keeps every other request waiting (~1 ms).
  static const int blockSize = 256 * 1024;

  /// Writes [binary] to [file] and returns its md5, without holding more than
  /// a block of it. If the stream fails, it closes the file (on Windows an
  /// open file can't be deleted), deletes it and rethrows the error.
  static Future<String> write(Stream<List<int>> binary, File file) async {
    final digest = _DigestSink();
    final hasher = md5.startChunkedConversion(digest);
    final output = await file.open(mode: FileMode.write);
    // The pieces of the block, joined when it is written: a small upload
    // never pays for a whole block
    final block = BytesBuilder(copy: false);

    // The disk writes the block while its md5 is computed
    Future<void> flush() async {
      final bytes = block.takeBytes();
      final written = output.writeFrom(bytes);
      hasher.add(bytes);
      await written;
    }

    try {
      await for (final chunk in binary) {
        block.add(chunk);
        if (block.length >= blockSize) await flush();
      }
      if (block.isNotEmpty) await flush();
      await output.close();
    } catch (_) {
      try {
        await output.close();
      } catch (_) {}
      if (await file.exists()) await file.delete();
      rethrow;
    }
    hasher.close();
    return digest.value.toString();
  }
}

/// Collects the result of a chunked hash.
class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
