import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:service/feather.dart';

/// S3 multipart uploads: one is started, its parts are uploaded (each one to
/// disk as a stream) and on completion they are joined into the final object.
///
/// Pending uploads live in `STORAGE_VOLUME_PATH/.multipart/<uploadId>/` (a
/// bucket name can't start with a dot, so it isn't listed): `upload.json` with
/// the bucket and the key, and for each part `<n>.part` and its md5 in
/// `<n>.etag`.
class MultipartService {
  static const String folderName = '.multipart';

  /// Minimum size of every part but the last one, as in S3 (5 MiB).
  static const int minPartSize = 5 * 1024 * 1024;
  static const int maxPartNumber = 10000;

  static const String _infoFile = 'upload.json';
  static final RegExp _uploadIdPattern = RegExp(r'^[0-9a-f]{32}$');

  final ObjectMetaService _objectMeta = di.find();

  /// Completions in progress by upload id: a client that times out and retries
  /// gets the same result instead of joining the parts again over the first one.
  static final Map<String, Future<CompletedMultipartModel>> _completing = {};

  /// The last write of each part (`<uploadId>/<n>`), so that two uploads of the
  /// same part store the file and the ETag of the same one.
  static final Map<String, Future<void>> _partWrites = {};

  Directory get _root => Directory(p.join(env.storageVolumePath, folderName));

  /// CreateMultipartUpload. The object's [headers] (`Content-Type`,
  /// `x-amz-meta-*`…) are stored with the upload and applied on completion.
  Future<MultipartUploadModel> create({
    required String bucketName,
    required String key,
    Map<String, String> headers = const {},
  }) async {
    _validate(bucketName, key);
    if (!await Directory(p.join(env.storageVolumePath, bucketName)).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }

    final uploadId = ObjectService.randomId();
    final dir = Directory(p.join(_root.path, uploadId));
    await dir.create(recursive: true);
    final initiated = utcNow();
    await File(p.join(dir.path, _infoFile)).writeAsString(
      jsonEncode({
        'bucket': bucketName,
        'key': key,
        'initiated': initiated.toJsonDate(),
        'headers': headers,
      }),
    );
    return MultipartUploadModel(
      bucket: bucketName,
      key: key,
      uploadId: uploadId,
      initiated: initiated,
    );
  }

  /// UploadPart: stores part [partNumber] (replacing it if it already existed)
  /// and returns its ETag (the hex md5).
  Future<String> uploadPart({
    required String bucketName,
    required String key,
    required String uploadId,
    required int partNumber,
    required Stream<List<int>> binary,
  }) async {
    if (partNumber < 1 || partNumber > maxPartNumber) {
      throw S3Exception(
        S3ErrorCode.invalidArgument,
        message: intl.errors.multipart.partNumberRange(max: maxPartNumber),
        resource: key,
      );
    }
    final dir = await _uploadDir(bucketName, key, uploadId);
    final part = File(p.join(dir.path, '$partNumber.part'));
    // Its own temp file: a retry of the same part may be uploading meanwhile
    final temp = File('${part.path}.${ObjectService.randomId()}.tmp');

    final etag = await Md5Tap.write(binary, temp);
    final lock = '$uploadId/$partNumber';
    final write = (_partWrites[lock] ?? Future.value()).then((_) async {
      await temp.rename(part.path);
      await File(p.join(dir.path, '$partNumber.etag')).writeAsString(etag);
    });
    _partWrites[lock] = write.catchError((_) {});
    try {
      await write;
    } finally {
      if (identical(_partWrites[lock], write)) _partWrites.remove(lock);
    }
    return etag;
  }

  /// CompleteMultipartUpload: joins [parts] (in order) into the final object,
  /// which replaces any existing one, and deletes the upload. A Complete of an
  /// upload already being completed waits for that one and answers the same.
  Future<CompletedMultipartModel> complete({
    required String bucketName,
    required String key,
    required String uploadId,
    required List<CompletedPart> parts,
  }) async {
    final dir = await _uploadDir(bucketName, key, uploadId);
    final running = _completing[uploadId];
    if (running != null) return running;
    final completion = _complete(bucketName, key, dir, parts);
    _completing[uploadId] = completion;
    try {
      return await completion;
    } finally {
      _completing.remove(uploadId);
    }
  }

  Future<CompletedMultipartModel> _complete(
    String bucketName,
    String key,
    Directory dir,
    List<CompletedPart> parts,
  ) async {
    final info = await _readInfo(dir);
    if (parts.isEmpty) {
      throw S3Exception(
        S3ErrorCode.malformedXML,
        message: intl.errors.multipart.noParts,
        resource: key,
      );
    }

    for (var i = 1; i < parts.length; i++) {
      if (parts[i].partNumber <= parts[i - 1].partNumber) {
        throw S3Exception(
          S3ErrorCode.invalidPartOrder,
          message: intl.errors.multipart.partsOrder,
          resource: key,
        );
      }
    }

    final files = <File>[];
    final digests = <int>[];
    var size = 0;
    for (var i = 0; i < parts.length; i++) {
      final number = parts[i].partNumber;
      final file = File(p.join(dir.path, '$number.part'));
      final etagFile = File(p.join(dir.path, '$number.etag'));
      if (!await file.exists() || !await etagFile.exists()) {
        throw S3Exception(
          S3ErrorCode.invalidPart,
          message: intl.errors.multipart.partNotUploaded(number: number),
          resource: key,
        );
      }
      final stored = (await etagFile.readAsString()).trim();
      final given = parts[i].etag.replaceAll('"', '').trim().toLowerCase();
      if (given.isNotEmpty && given != stored) {
        throw S3Exception(
          S3ErrorCode.invalidPart,
          message: intl.errors.multipart.partEtagMismatch(number: number),
          resource: key,
        );
      }
      final length = await file.length();
      if (i < parts.length - 1 && length < minPartSize) {
        throw S3Exception(
          S3ErrorCode.entityTooSmall,
          message: intl.errors.multipart.partTooSmall(
            number: number,
            size: length,
            min: minPartSize,
          ),
          resource: key,
        );
      }
      size += length;
      files.add(file);
      digests.addAll(_hexToBytes(stored));
    }
    if (size > env.maxObjectSize) {
      throw S3Exception(
        S3ErrorCode.entityTooLarge,
        message: intl.errors.s3.objectSizeOverMaximum(
          size: size,
          max: env.maxObjectSize,
        ),
        resource: key,
      );
    }

    // Joined inside the upload folder and then moved: the object is never seen half-written
    final joined = File(p.join(dir.path, 'object.tmp'));
    final sink = joined.openWrite();
    try {
      for (final file in files) {
        await sink.addStream(file.openRead());
      }
    } finally {
      await sink.close();
    }
    final target = File(p.join(env.storageVolumePath, bucketName, key));
    // If it can't be replaced (an open object on Windows), the upload is still
    // there and the Complete can be retried
    final etag = '${md5.convert(digests)}-${parts.length}';
    await ObjectService.forKey(bucketName, key, () async {
      final stat = await ObjectService.replaceFile(joined, target, key: key);
      await _objectMeta.save(
        bucketName: bucketName,
        key: key,
        file: target,
        stat: stat,
        etag: etag,
        headers: {
          for (final MapEntry(:key, :value)
              in ((info?['headers'] as Map?) ?? const {}).entries)
            '$key': '$value',
        },
      );
    });
    await dir.delete(recursive: true);

    return CompletedMultipartModel(
      bucket: bucketName,
      key: key,
      etag: etag,
      size: size,
    );
  }

  /// ListParts: the parts already uploaded to the upload, in order.
  Future<List<UploadedPartModel>> listParts({
    required String bucketName,
    required String key,
    required String uploadId,
  }) async {
    final dir = await _uploadDir(bucketName, key, uploadId);
    final parts = <UploadedPartModel>[];
    await for (final entity in dir.list()) {
      final name = p.basename(entity.path);
      if (entity is! File || !name.endsWith('.part')) continue;
      final number = int.tryParse(name.substring(0, name.length - 5));
      final etagFile = File(p.join(dir.path, '$number.etag'));
      if (number == null || !await etagFile.exists()) continue;
      final stat = await entity.stat();
      parts.add(
        UploadedPartModel(
          partNumber: number,
          etag: (await etagFile.readAsString()).trim(),
          size: stat.size,
          lastModified: stat.modified,
        ),
      );
    }
    parts.sort((a, b) => a.partNumber.compareTo(b.partNumber));
    return parts;
  }

  /// AbortMultipartUpload: deletes the upload and its parts.
  Future<void> abort({
    required String bucketName,
    required String key,
    required String uploadId,
  }) async {
    final dir = await _uploadDir(bucketName, key, uploadId);
    await dir.delete(recursive: true);
  }

  /// ListMultipartUploads: the pending uploads of [bucketName] whose key starts
  /// with [prefix], sorted by key and by start date.
  Future<List<MultipartUploadModel>> list({
    required String bucketName,
    String? prefix,
  }) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    if (!await Directory(p.join(env.storageVolumePath, bucketName)).exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }
    final uploads = <MultipartUploadModel>[];
    if (!await _root.exists()) return uploads;
    await for (final entity in _root.list()) {
      if (entity is! Directory) continue;
      final info = await _readInfo(entity);
      final key = info?['key'];
      if (info?['bucket'] != bucketName || key is! String) continue;
      if (prefix != null && !key.startsWith(prefix)) continue;
      uploads.add(
        MultipartUploadModel(
          bucket: bucketName,
          key: key,
          uploadId: p.basename(entity.path),
          initiated:
              DateTime.tryParse('${info?['initiated']}') ??
              (await entity.stat()).changed.toUtc(),
        ),
      );
    }
    uploads.sort(
      (a, b) => a.key != b.key
          ? a.key.compareTo(b.key)
          : a.initiated.compareTo(b.initiated),
    );
    return uploads;
  }

  /// How many uploads are pending: of [bucketName] (which must exist) or, by
  /// default, of every bucket.
  Future<int> pendingCount({String? bucketName}) async {
    if (bucketName != null) {
      return (await list(bucketName: bucketName)).length;
    }
    if (!await _root.exists()) return 0;
    return _root.list().where((entity) => entity is Directory).length;
  }

  /// Age after which a pending upload is abandoned, like S3's lifecycle rule
  /// `AbortIncompleteMultipartUpload`: its parts would stay in the volume forever.
  static const Duration staleUploadAge = Duration(days: 7);

  /// Aborts the uploads started more than [olderThan] ago (but one being
  /// completed) and returns how many.
  Future<int> abortStale({Duration olderThan = staleUploadAge}) async {
    if (!await _root.exists()) return 0;
    final limit = utcNow().subtract(olderThan);
    var aborted = 0;
    await for (final entity in _root.list()) {
      if (entity is! Directory) continue;
      final uploadId = p.basename(entity.path);
      if (_completing.containsKey(uploadId)) continue;
      final initiated =
          DateTime.tryParse('${(await _readInfo(entity))?['initiated']}') ??
          (await entity.stat()).modified.toUtc();
      if (initiated.isAfter(limit)) continue;
      try {
        await entity.delete(recursive: true);
        aborted++;
      } on FileSystemException {
        // A part still open (Windows): the next run will see it
      }
    }
    return aborted;
  }

  /// Deletes the pending uploads of [bucketName] (when the bucket is deleted).
  Future<void> abortAll(String bucketName) async {
    if (!await _root.exists()) return;
    await for (final entity in _root.list()) {
      if (entity is! Directory) continue;
      final info = await _readInfo(entity);
      if (info?['bucket'] == bucketName) await entity.delete(recursive: true);
    }
  }

  void _validate(String bucketName, String key) {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    // A folder is never uploaded in parts
    if (!S3Validator.isValidKey(key) || key.endsWith('/')) {
      throw S3Exception.invalidKey(key);
    }
  }

  /// The upload folder, if it exists and belongs to [bucketName]/[key].
  Future<Directory> _uploadDir(
    String bucketName,
    String key,
    String uploadId,
  ) async {
    _validate(bucketName, key);
    // The id is part of the path: hex only, no `..` nor slashes
    final noSuchUpload = S3Exception(
      S3ErrorCode.noSuchUpload,
      message: intl.errors.multipart.noSuchUpload(uploadId: uploadId),
      resource: key,
    );
    if (!_uploadIdPattern.hasMatch(uploadId)) throw noSuchUpload;
    final dir = Directory(p.join(_root.path, uploadId));
    final info = await _readInfo(dir);
    if (info == null || info['bucket'] != bucketName || info['key'] != key) {
      throw noSuchUpload;
    }
    return dir;
  }

  Future<Map<String, dynamic>?> _readInfo(Directory dir) async {
    final file = File(p.join(dir.path, _infoFile));
    if (!await file.exists()) return null;
    try {
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  List<int> _hexToBytes(String hex) => [
    for (var i = 0; i + 1 < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
}
