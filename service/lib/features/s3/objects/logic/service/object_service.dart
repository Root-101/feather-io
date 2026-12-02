import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:service/feather.dart';

/// The objects of the buckets, on disk: upload, copy, read, list, delete
/// (one, many or a folder) and download several in a zip.
class ObjectService {
  final ObjectMetaService objectMeta = di.find();

  /// Deletes every object and folder of [bucketName] (its folder stays) and
  /// their metadata, and returns how many objects it had. The bucket must
  /// exist.
  Future<int> deleteAll(String bucketName) async {
    await for (final entity in Directory(_getBucketPath(bucketName)).list()) {
      await _delete(entity);
    }
    return await objectMeta.forgetBucket(bucketName);
  }

  /// Stores the object with its [headers] (`Content-Type`, `x-amz-meta-*`…) and
  /// returns its ETag (the md5 of the content).
  Future<String> uploadFile({
    required String bucketName,
    required String key,
    required Stream<List<int>> binary,
    Map<String, String> headers = const {},
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (!S3Validator.isValidKey(key)) {
      throw S3Exception.invalidKey(key);
    }

    // As in S3, the bucket must exist; the subfolders are created on the fly
    if (!await Directory(_getBucketPath(bucketName)).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }

    // A key ending in '/' is a folder, as in the S3 console: it is created
    // empty with its marker and the (empty) body is discarded
    if (key.endsWith('/')) {
      await binary.drain<void>();
      final folder = Directory(p.join(_getBucketPath(bucketName), key));
      await _checkNoObjectInPath(
        File(p.join(folder.path, S3Validator.folderMarker)),
        '$key${S3Validator.folderMarker}',
      );
      final marker = File(p.join(folder.path, S3Validator.folderMarker));
      await forKey(bucketName, key, () async {
        await folder.create(recursive: true);
        await marker.create();
        // Its row, like any object's: the table is what the listings read
        await objectMeta.save(
          bucketName: bucketName,
          key: key,
          file: marker,
          etag: ObjectMetaService.emptyEtag,
        );
      });
      return ObjectMetaService.emptyEtag;
    }

    // Counts the bytes as they arrive, to enforce the limit while streaming.
    // BodySizeFilter already rejects a larger Content-Length and Winter cuts
    // any body above it; this also covers a body whose size isn't declared
    final max = env.maxObjectSize;
    int bytesRead = 0;
    final monitoredStream = binary.map((chunk) {
      bytesRead += chunk.length;
      if (bytesRead > max) {
        throw S3Exception(
          S3ErrorCode.entityTooLarge,
          message: intl.errors.s3.objectOverMaximum(max: max),
          resource: key,
        );
      }
      return chunk;
    });

    // Written aside and moved at the end: if the upload fails, the existing
    // object stays intact, and it is never seen half-written
    final temp = await _tempFile();
    final etag = await Md5Tap.write(monitoredStream, temp);
    final file = _getFile(bucketName, key);
    await forKey(bucketName, key, () async {
      final stat = await replaceFile(temp, file, key: key);
      await objectMeta.save(
        bucketName: bucketName,
        key: key,
        file: file,
        stat: stat,
        etag: etag,
        headers: headers,
      );
    });
    return etag;
  }

  static final Map<String, Future<void>> _keyQueues = {};

  /// Runs [body] once every other [forKey] of the same object has finished.
  /// Moving a file into place and saving its metadata go together in it:
  /// otherwise two uploads of a key at once could leave the file of one and
  /// the headers of the other (rename A, rename B, save B, save A). Only within
  /// this process, which is the only one writing the volume.
  static Future<T> forKey<T>(
    String bucketName,
    String key,
    Future<T> Function() body,
  ) {
    final id = '$bucketName/$key';
    final result = (_keyQueues[id] ?? Future<void>.value()).then((_) => body());
    // The queue goes on after a failure, and forgets the key once it is idle
    final done = result.then<void>((_) {}, onError: (_) {});
    _keyQueues[id] = done;
    done.then((_) {
      if (identical(_keyQueues[id], done)) _keyQueues.remove(id);
    });
    return result;
  }

  /// Folder of the files being written. It starts with a dot, so it isn't a
  /// valid bucket and isn't listed.
  static const String tempFolderName = '.tmp';

  static final Random _random = Random.secure();

  /// 32 random hex chars: a temp file's name, a multipart upload id.
  static String randomId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  /// How long replacing an open object is retried (on Windows).
  static const Duration replaceTimeout = Duration(seconds: 5);

  /// Moves [source] (written aside) to [target], replacing any existing object,
  /// and creates its folders. On Windows an open file can't be replaced (a
  /// download of the previous version that hasn't finished): it is retried for
  /// [replaceTimeout] and, if it is still open, [source] is deleted and the
  /// answer is `ServiceUnavailable` (503), which S3 clients retry.
  ///
  /// Returns the stat of [source] taken before the move (a rename keeps its size
  /// and date): the stat of [target] afterwards may already be that of a
  /// parallel upload of the same key, and its metadata would be saved with the
  /// ETag of this one.
  static Future<FileStat> replaceFile(
    File source,
    File target, {
    required String key,
  }) async {
    final stat = await source.stat();
    try {
      // A key and a folder can't share a name on disk (in S3 they can): 409
      // instead of a 500, or of 5 s of retries and a 503 on Windows
      await _checkNoObjectInPath(target, key);
      if (await FileSystemEntity.isDirectory(target.path)) {
        throw S3Exception(
          S3ErrorCode.keyConflict,
          message: intl.errors.s3.keyIsFolder(key: key),
          resource: key,
        );
      }
      await target.parent.create(recursive: true);
      final waited = Stopwatch()..start();
      for (var attempt = 1; ; attempt++) {
        try {
          await source.rename(target.path);
          return stat;
        } on PathAccessException {
          if (Platform.isWindows && waited.elapsed < replaceTimeout) {
            await Future<void>.delayed(
              Duration(milliseconds: min(50 * attempt, 500)),
            );
            continue;
          }
          logger.warning(
            'An object stayed open for ${replaceTimeout.inSeconds} s and was not replaced',
            fields: {'key': key},
          );
          throw S3Exception(
            S3ErrorCode.serviceUnavailable,
            message: intl.errors.s3.objectInUse,
            resource: key,
          );
        }
      }
    } catch (_) {
      // Whatever failed, the file written aside doesn't stay in the volume
      if (await source.exists()) await source.delete();
      rethrow;
    }
  }

  /// Fails with `KeyConflict` when a folder of [key] (`docs` for `docs/readme`)
  /// is an object on disk, so [target] can't be created under it.
  static Future<void> _checkNoObjectInPath(File target, String key) async {
    final segments = key.split('/');
    // A folder is checked through its marker, but answered as the folder
    final shown = key.endsWith('/${S3Validator.folderMarker}')
        ? key.substring(0, key.length - S3Validator.folderMarker.length)
        : key;
    var dir = target.parent;
    for (var i = segments.length - 1; i > 0; i--) {
      if (await FileSystemEntity.isFile(dir.path)) {
        throw S3Exception(
          S3ErrorCode.keyConflict,
          message: intl.errors.s3.keyUnderObject(
            key: shown,
            object: segments.sublist(0, i).join('/'),
          ),
          resource: shown,
        );
      }
      dir = dir.parent;
    }
  }

  Future<File> _tempFile() async {
    final dir = Directory(p.join(env.storageVolumePath, tempFolderName));
    await dir.create(recursive: true);
    return File(p.join(dir.path, '${randomId()}.tmp'));
  }

  /// Age after which a file of [tempFolderName] is left over (a process that
  /// died during an upload): no upload takes that long.
  static const Duration staleTempAge = Duration(days: 1);

  /// Deletes the files of [tempFolderName] older than [olderThan] and returns
  /// how many. One in use is skipped.
  Future<int> deleteStaleTemps({Duration olderThan = staleTempAge}) async {
    final dir = Directory(p.join(env.storageVolumePath, tempFolderName));
    if (!await dir.exists()) return 0;
    final limit = utcNow().subtract(olderThan);
    var deleted = 0;
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      try {
        if ((await entity.stat()).modified.isBefore(limit)) {
          await entity.delete();
          deleted++;
        }
      } on FileSystemException {
        // Open (Windows) or already gone: the next run will see it
      }
    }
    return deleted;
  }

  /// For the health check: true when a file can be written to and deleted from
  /// the volume (it throws otherwise: a missing, read-only or full volume).
  Future<bool> storageWritable() async {
    final probe = await _tempFile();
    await probe.writeAsString('health');
    await probe.delete();
    return true;
  }

  /// Maximum keys per page in [listFiles], as in S3.
  static const int maxKeysLimit = 1000;

  /// Lists the objects of the bucket sorted by key, from `object_meta`: the
  /// volume is not read. With [delimiter] it groups what is below into common
  /// prefixes. It pages like ListObjects: at most [maxKeys] keys (objects +
  /// prefixes) and, if there are more, a token (and the last key, for V1's
  /// `marker`) to request the next page. [withTotal] also counts the keys of
  /// every page, which costs a query over the whole prefix.
  Future<ListObjectsResponse> listFiles({
    required String bucketName,
    String? prefix,
    String? delimiter,
    int maxKeys = maxKeysLimit,
    String? continuationToken,
    String? startAfter,
    bool withTotal = false,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (maxKeys < 0) {
      throw S3Exception(
        S3ErrorCode.invalidArgument,
        message: intl.errors.s3.maxKeysNegative,
        resource: bucketName,
      );
    }
    // The token takes precedence over start-after/marker, as in ListObjectsV2
    final after = continuationToken == null
        ? startAfter
        : _decodeContinuationToken(continuationToken);

    final bucketPath = _getBucketPath(bucketName);
    if (!await Directory(bucketPath).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }

    final normalizedPrefix = prefix ?? '';
    final limit = min(maxKeys, maxKeysLimit);
    final repo = objectMeta.repo;

    /// The group of [key] below the prefix (`photos/` for `photos/a.jpg`), if
    /// the listing has a delimiter and the key one after the prefix.
    String? commonPrefixOf(String key) {
      if (delimiter == null || delimiter.isEmpty) return null;
      if (!key.startsWith(normalizedPrefix)) return null;
      final index = key.indexOf(delimiter, normalizedPrefix.length);
      return index < 0 ? null : key.substring(0, index + delimiter.length);
    }

    // The rows of object_meta are the keys of the bucket, sorted: a page reads
    // from where the previous one ended, whatever the folder holds. A key and
    // everything grouped under a common prefix are one entry, so the rows of
    // a prefix already listed are jumped over
    final entries = <(String, ObjectMetaTableData?)>[];
    String? from;
    // A page that ended inside a group doesn't list it again
    final afterGroup = after == null ? null : commonPrefixOf(after);
    if (afterGroup != null) from = ObjectMetaTableRepo.endOf(afterGroup);
    var done = limit == 0 || (afterGroup != null && from == null);
    var afterKey = afterGroup == null ? after : null;

    while (!done) {
      final wanted = limit + 1 - entries.length;
      final rows = await repo.findRange(
        bucketName,
        prefix: normalizedPrefix,
        after: afterKey,
        from: from,
        limit: wanted,
      );
      String? group;
      for (final row in rows) {
        if (group != null && row.objectKey.startsWith(group)) continue;
        group = commonPrefixOf(row.objectKey);
        entries.add((group ?? row.objectKey, group == null ? row : null));
        if (entries.length > limit) break;
      }
      if (rows.length < wanted || entries.length > limit) break;

      // More rows may follow: after the last key, or past its whole group
      from = group == null ? null : ObjectMetaTableRepo.endOf(group);
      afterKey = group == null ? rows.last.objectKey : null;
      done = group != null && from == null;
    }

    // One more entry than asked for means there is another page
    final isTruncated = entries.length > limit;
    final page = entries.take(limit).toList();
    final last = page.isEmpty ? null : page.last.$1;

    return ListObjectsResponse(
      bucketName: bucketName,
      prefix: prefix,
      delimiter: delimiter,
      contents: [
        for (final (key, row) in page)
          if (row != null)
            FileModel(
              key: key,
              size: row.size,
              lastModified: DateTime.fromMicrosecondsSinceEpoch(
                row.modified,
                isUtc: true,
              ),
              etag: await _etagOf(bucketName, key, row.etag),
            ),
      ],
      commonPrefixes: [
        for (final (key, row) in page)
          if (row == null) key,
      ],
      maxKeys: limit,
      continuationToken: continuationToken,
      startAfter: startAfter,
      nextMarker: isTruncated ? last : null,
      isTruncated: isTruncated,
      nextContinuationToken: isTruncated && last != null
          ? base64Url.encode(utf8.encode(last))
          : null,
      totalKeys: withTotal
          ? await repo.countEntries(
              bucketName,
              prefix: normalizedPrefix,
              delimiter: delimiter,
            )
          : 0,
    );
  }

  /// The console's view of a folder: the objects and folders right under
  /// [prefix], searched, filtered and sorted as [query] asks, [maxKeys] of them
  /// from its offset. Answered like a listing with the delimiter `/`, with
  /// the folders first and the total of entries; it has no token, the next
  /// page is the next offset.
  Future<ListObjectsResponse> searchFiles({
    required String bucketName,
    String? prefix,
    required ObjectQuery query,
    int maxKeys = maxKeysLimit,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (maxKeys < 0) {
      throw S3Exception(
        S3ErrorCode.invalidArgument,
        message: intl.errors.s3.maxKeysNegative,
        resource: bucketName,
      );
    }
    if (!await Directory(_getBucketPath(bucketName)).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }

    final folder = prefix ?? '';
    final limit = min(maxKeys, maxKeysLimit);
    final (entries, total) = await objectMeta.repo.findLevel(
      bucketName,
      prefix: folder,
      query: query,
      limit: limit,
      now: utcNow(),
    );

    return ListObjectsResponse(
      bucketName: bucketName,
      prefix: prefix,
      delimiter: '/',
      contents: [
        for (final entry in entries)
          if (!entry.isFolder)
            FileModel(
              key: '$folder${entry.name}',
              size: entry.size,
              lastModified: DateTime.fromMicrosecondsSinceEpoch(
                entry.modified,
                isUtc: true,
              ),
              etag: await _etagOf(
                bucketName,
                '$folder${entry.name}',
                entry.etag,
              ),
            ),
      ],
      commonPrefixes: [
        for (final entry in entries)
          if (entry.isFolder) '$folder${entry.name}',
      ],
      maxKeys: limit,
      isTruncated: query.offset + entries.length < total,
      totalKeys: total,
    );
  }

  /// The ETag of a listed object. A row written by the reconciliation has
  /// none yet: it is computed now, by reading the file.
  Future<String> _etagOf(String bucketName, String key, String etag) async {
    if (etag.isNotEmpty) return etag;
    try {
      final meta = await objectMeta.metaOf(
        bucketName: bucketName,
        key: key,
        file: _getFile(bucketName, key),
      );
      return meta.etag;
    } on FileSystemException {
      // Deleted by hand since: the next reconciliation forgets its row
      return ObjectMetaService.emptyEtag;
    }
  }

  String _decodeContinuationToken(String token) {
    try {
      return utf8.decode(base64Url.decode(token));
    } catch (_) {
      throw S3Exception(
        S3ErrorCode.invalidArgument,
        message: intl.errors.s3.continuationTokenInvalid,
        resource: token,
      );
    }
  }

  /// Copies an object (CopyObject). The target is overwritten if it exists and
  /// keeps the source's headers, or [headers] when given.
  ///
  /// The storage class is not copied: it is the request's ([storageClass], null
  /// for the standard one), as in S3.
  Future<FileModel> copyFile({
    required String sourceBucket,
    required String sourceKey,
    required String bucketName,
    required String key,
    Map<String, String>? headers,
    String? storageClass,
    CopyConditions conditions = CopyConditions.none,
  }) async {
    for (final bucket in [sourceBucket, bucketName]) {
      if (!S3Validator.isValidBucketName(bucket)) {
        throw S3Exception.invalidBucketName(bucket);
      }
    }
    for (final k in [sourceKey, key]) {
      if (!S3Validator.isValidKey(k) || k.endsWith('/')) {
        throw S3Exception.invalidKey(k);
      }
    }
    // As in S3, copying an object onto itself is only allowed to change its
    // metadata (REPLACE) or its storage class
    final sameObject = sourceBucket == bucketName && sourceKey == key;
    if (sameObject && headers == null && storageClass == null) {
      throw S3Exception(
        S3ErrorCode.invalidRequest,
        message: intl.errors.copy.ontoItself,
        resource: key,
      );
    }
    if (!await Directory(_getBucketPath(sourceBucket)).exists()) {
      throw S3Exception.noSuchBucket(sourceBucket);
    }
    final source = _getFile(sourceBucket, sourceKey);
    if (!await source.exists()) {
      throw S3Exception.noSuchKey(sourceKey);
    }

    if (!await Directory(_getBucketPath(bucketName)).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }

    final sourceStat = await source.stat();
    final sourceMeta = await objectMeta.metaOf(
      bucketName: sourceBucket,
      key: sourceKey,
      file: source,
      stat: sourceStat,
    );
    conditions.check(
      etag: sourceMeta.etag,
      modified: sourceStat.modified,
      resource: sourceKey,
    );
    final etag = sourceMeta.etag;
    final target = _getFile(bucketName, key);
    FileStat? copied;
    // Like uploads: copied aside and moved at the end
    final temp = sameObject ? null : await _tempFile();
    if (temp != null) await source.copy(temp.path);
    await forKey(bucketName, key, () async {
      if (temp != null) copied = await replaceFile(temp, target, key: key);
      await objectMeta.save(
        bucketName: bucketName,
        key: key,
        file: target,
        stat: copied,
        etag: etag,
        headers: {
          for (final MapEntry(key: name, :value)
              in (headers ?? sourceMeta.headers).entries)
            if (name != 'x-amz-storage-class') name: value,
          'x-amz-storage-class': ?storageClass,
        },
      );
    });

    final stat = copied ?? await target.stat();
    return FileModel(
      key: key,
      size: stat.size,
      lastModified: stat.modified,
      etag: etag,
    );
  }

  /// The content of an object to copy into a part (UploadPartCopy), whole or
  /// only [range] (inclusive positions), if it meets [conditions].
  Future<Stream<List<int>>> readForCopy({
    required String sourceBucket,
    required String sourceKey,
    (int, int)? range,
    CopyConditions conditions = CopyConditions.none,
  }) async {
    final (source, stat) = await statFile(
      bucketName: sourceBucket,
      key: sourceKey,
    );
    final meta = await objectMeta.metaOf(
      bucketName: sourceBucket,
      key: sourceKey,
      file: source,
      stat: stat,
    );
    conditions.check(
      etag: meta.etag,
      modified: stat.modified,
      resource: sourceKey,
    );
    if (range == null) return source.openRead();
    final (start, end) = range;
    if (start > end || end >= stat.size) {
      throw S3Exception(
        S3ErrorCode.invalidRange,
        message: intl.errors.s3.rangeOutsideObject(
          range: '$start-$end',
          size: stat.size,
        ),
        resource: sourceKey,
      );
    }
    return source.openRead(start, end + 1);
  }

  Future<File> getFile({
    required String bucketName,
    required String key,
  }) async => (await statFile(bucketName: bucketName, key: key)).$1;

  /// The file of an object with its stat, which also says it exists: one
  /// call to the disk instead of two. `NoSuchKey` when it doesn't.
  Future<(File, FileStat)> statFile({
    required String bucketName,
    required String key,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (!S3Validator.isValidKey(key)) {
      throw S3Exception.invalidKey(key);
    }

    // A folder (`photos/`) is its marker: an empty object
    final file = key.endsWith('/')
        ? File(
            p.join(_getBucketPath(bucketName), key, S3Validator.folderMarker),
          )
        : _getFile(bucketName, key);

    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      // Deleted outside the service: its row goes too, so the listings stop
      // showing it before the next reconciliation
      if (await objectMeta.repo.find(bucketName, key) != null) {
        await forKey(bucketName, key, () async {
          if (!await file.exists()) await objectMeta.forget(bucketName, key);
        });
      }
      throw S3Exception.noSuchKey(key);
    }

    return (file, stat);
  }

  /// The metadata (ETag and headers) of an object already read with [getFile].
  Future<ObjectMetaModel> metaOf({
    required String bucketName,
    required String key,
    required File file,
    FileStat? stat,
  }) => objectMeta.metaOf(
    bucketName: bucketName,
    key: key,
    file: file,
    stat: stat,
  );

  /// Builds the zip in a temp file (without loading the objects in memory).
  /// Use [openAndDeleteTemp] to serve it and delete it afterwards.
  Future<File> zipObjects({
    required String bucketName,
    required List<String> keys,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    for (final key in keys) {
      if (!S3Validator.isValidKey(key)) {
        throw S3Exception.invalidKey(key);
      }
    }

    final bucketPath = _getBucketPath(bucketName);
    final tempDir = await Directory.systemTemp.createTemp('feather-zip-');
    final zipFile = File(p.join(tempDir.path, 'download.zip'));
    final encoder = ZipFileEncoder()..create(zipFile.path);
    int filesAdded = 0;

    try {
      for (final key in keys) {
        final fullPath = p.join(bucketPath, key);
        final type = await FileSystemEntity.type(fullPath);

        if (type == FileSystemEntityType.file) {
          await encoder.addFile(File(fullPath), key);
          filesAdded++;
        } else if (type == FileSystemEntityType.directory) {
          final entities = await Directory(fullPath)
              .list(recursive: true)
              .toList();
          for (final entity in entities) {
            if (entity is File &&
                p.basename(entity.path) != S3Validator.folderMarker) {
              final relativeKey = p
                  .relative(entity.path, from: bucketPath)
                  .replaceAll('\\', '/');
              await encoder.addFile(entity, relativeKey);
              filesAdded++;
            }
          }
        }
      }
      await encoder.close();
    } catch (_) {
      await tempDir.delete(recursive: true);
      rethrow;
    }

    if (filesAdded == 0) {
      await tempDir.delete(recursive: true);
      throw S3Exception(
        S3ErrorCode.noSuchKey,
        message: intl.errors.s3.nothingToDownload,
        resource: bucketName,
      );
    }

    return zipFile;
  }

  /// Stream of the temp file that deletes it (and its folder) when done.
  Stream<List<int>> openAndDeleteTemp(File file) async* {
    try {
      yield* file.openRead();
    } finally {
      await file.parent.delete(recursive: true);
    }
  }

  Future<bool> deleteFile({
    required String bucketName,
    required String key,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (!S3Validator.isValidKey(key)) {
      throw S3Exception.invalidKey(key);
    }

    final bucketPath = _getBucketPath(bucketName);

    // As in S3, only the object [key] is deleted: a folder (`photos/`) is its
    // marker and its content is left alone (use [deleteFolder] for that).
    // Deleting something that doesn't exist succeeds (idempotency), and a key
    // without `/` that is a directory is not an object
    final file = key.endsWith('/')
        ? File(p.join(bucketPath, key, S3Validator.folderMarker))
        : File(p.join(bucketPath, key));
    // In the queue of the key, like the writes: the file and its row go
    // together, also for a reconciliation that is looking at them
    var existed = false;
    await forKey(bucketName, key, () async {
      if (await FileSystemEntity.type(file.path) == FileSystemEntityType.file) {
        existed = true;
        await _delete(file);
        await _deleteEmptyParents(file.parent, bucketPath);
      }
      await objectMeta.forget(bucketName, key);
    });

    return existed;
  }

  /// Deletes the folder [prefix] (`photos/`) with all its content and returns
  /// how many objects it had. Not an S3 operation: the console uses it to
  /// delete folders.
  Future<int> deleteFolder({
    required String bucketName,
    required String prefix,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (!prefix.endsWith('/') || !S3Validator.isValidKey(prefix)) {
      throw S3Exception.invalidKey(prefix);
    }
    final bucketPath = _getBucketPath(bucketName);
    if (!await Directory(bucketPath).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }

    final dir = Directory(p.join(bucketPath, prefix));
    if (await dir.exists()) {
      await _delete(dir);
      await _deleteEmptyParents(dir.parent, bucketPath);
    }
    final objects = await objectMeta.forgetFolder(bucketName, prefix);
    logger.info(
      'Folder deleted',
      fields: {'bucket': bucketName, 'prefix': prefix, 'objects': objects},
    );
    return objects;
  }

  /// Deletes [entity] (with its content if it is a directory). On Windows an
  /// open file can't be deleted (a download that hasn't closed it yet, the
  /// antivirus scanning a new file): it is retried for a few seconds.
  ///
  /// If it no longer exists (another request deleted it meanwhile) it is not
  /// an error.
  Future<void> _delete(FileSystemEntity entity) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await entity.delete(recursive: true);
        return;
      } on PathNotFoundException {
        return;
      } on PathAccessException {
        if (!Platform.isWindows || attempt == 10) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 50 * attempt));
      }
    }
  }

  Future<DeleteObjectsResponse> deleteObjects({
    required String bucketName,
    required DeleteObjectsRequest request,
  }) async {
    final deleted = <String>[];
    final errors = <DeleteError>[];
    var existed = 0;

    for (final key in request.keys) {
      try {
        if (await deleteFile(bucketName: bucketName, key: key)) existed++;
        deleted.add(key);
      } on S3Exception catch (e) {
        errors.add(
          DeleteError(key: key, code: e.code.code, message: e.message),
        );
      } catch (e, stackTrace) {
        // The cause only in the log: it may hold paths of the server
        logger.error(
          'Could not delete an object of a multi-delete',
          error: e,
          stackTrace: stackTrace,
          fields: {'bucket': bucketName, 'key': key},
        );
        errors.add(
          DeleteError(
            key: key,
            code: S3ErrorCode.internalError.code,
            message: intl.errors.s3.objectNotDeleted,
          ),
        );
      }
    }

    return DeleteObjectsResponse(
      deleted: deleted,
      errors: errors,
      quiet: request.quiet,
      existed: existed,
    );
  }

  Future<void> _deleteEmptyParents(Directory dir, String bucketPath) async {
    final currentPath = p.canonicalize(dir.path);
    final rootPath = p.canonicalize(bucketPath);

    // Stops at the bucket itself or outside it
    if (!currentPath.startsWith(rootPath) || currentPath == rootPath) {
      return;
    }

    // Just cleanup (an empty folder without a marker isn't listed): if it
    // fails, the object is already deleted and the folder stays. Not
    // `recursive`, so it never takes what another request has just uploaded.
    // With parallel deletes another request may have removed it already or be
    // removing it (on Windows: access denied meanwhile, and "not empty" while
    // its files finish being deleted)
    for (var attempt = 1; ; attempt++) {
      try {
        await dir.delete();
        break;
      } on PathAccessException {
        if (!Platform.isWindows || attempt == 10 || !await dir.exists()) {
          return;
        }
        await Future<void>.delayed(Duration(milliseconds: 20 * attempt));
      } on FileSystemException {
        return;
      }
    }
    // Then tries the parent
    await _deleteEmptyParents(dir.parent, bucketPath);
  }

  String _getBucketPath(String bucketName) {
    return p.join(env.storageVolumePath, bucketName);
  }

  File _getFile(String bucketName, String key) {
    final folderPath = _getBucketPath(bucketName);
    return File(p.join(folderPath, key));
  }
}
