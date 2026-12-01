import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:service/feather.dart';

/// The buckets: their folder on disk under `STORAGE_VOLUME_PATH`, their
/// metadata in the database, and what goes away with them (rules, grants,
/// pending uploads).
class BucketService {
  final BucketTableRepo bucketRepo = di.find();
  final ObjectService objectService = di.find();

  // Reading and clearing what other features keep about a bucket
  final AnonymousRuleTableRepo ruleRepo = di.find();
  final AccessKeyTableRepo accessKeyRepo = di.find();
  final StatsService stats = di.find();

  Future<bool> createBucket({
    required String bucketName,
    String? description,
    int? color,
  }) async {
    // 1. Its folder (409 if it exists, so the name was free)
    await _createFolder(bucketName);

    // 2. Rules, grants and statistics left by a bucket of the same name whose
    // delete failed after removing its folder (or whose folder was removed by
    // hand) must not open the new one nor count for it
    await _deleteAccess(bucketName);

    // 3. Persistence via Repo
    await bucketRepo.save(
      name: bucketName,
      description: description,
      color: color,
    );
    logger.info('Bucket created', fields: {'bucket': bucketName});

    return true;
  }

  Future<void> deleteBucket({required String bucketName}) async {
    // 1. Its folder (only if it is empty)
    await _deleteFolder(bucketName);

    // 2. Its pending multipart uploads
    await MultipartService().abortAll(bucketName);

    // 3. Database delete (its anonymous access rules, the access keys' grants
    // and its statistics first)
    await _deleteAccess(bucketName);
    await bucketRepo.delete(bucketName);
    logger.info('Bucket deleted', fields: {'bucket': bucketName});
  }

  /// What the other features keep about [bucketName]: its anonymous rules,
  /// the access keys' grants and its statistics.
  Future<void> _deleteAccess(String bucketName) async {
    await ruleRepo.deleteByBucket(bucketName);
    await accessKeyRepo.deleteGrantsByBucket(bucketName);
    await stats.forgetBucket(bucketName);
  }

  Future<BucketModel> getBucket({required String bucketName}) async {
    final dir = await _existingBucketDir(bucketName);
    // A folder made by hand has no row until it is asked for
    await bucketRepo.ensure({bucketName: (await dir.stat()).changed.toUtc()});
    return _toModel((await bucketRepo.findByName(bucketName))!);
  }

  /// Deletes every object and returns how many; the bucket, its metadata and
  /// its rules stay.
  Future<int> emptyBucket({required String bucketName}) async {
    await _existingBucketDir(bucketName);
    final objects = await objectService.deleteAll(bucketName);
    logger.info(
      'Bucket emptied',
      fields: {'bucket': bucketName, 'objects': objects},
    );
    return objects;
  }

  /// Replaces the description and color of an existing bucket.
  Future<BucketModel> updateBucket({
    required String bucketName,
    String? description,
    int? color,
  }) async {
    await _existingBucketDir(bucketName);

    await bucketRepo.save(
      name: bucketName,
      description: description,
      color: color,
    );

    return _toModel((await bucketRepo.findByName(bucketName))!);
  }

  /// The buckets in [sort]'s order. The `bucket` table gives the list and its
  /// order, and the rows of `object_meta` their statistics: the volume is not
  /// walked.
  Future<List<BucketModel>> listBuckets({
    BucketSort sort = BucketSort.manual,
  }) async {
    final folders = await _folders();
    return [
      // A row whose folder is gone is not a bucket (its delete may be halfway)
      for (final row in await bucketRepo.findAll(sort: sort))
        if (folders.containsKey(row.bucket.name)) _toModel(row),
    ];
  }

  /// Makes `object_meta` say what the volume holds, bucket by bucket (see
  /// [ObjectMetaService.reconcileBucket]), and logs what it found: files
  /// copied, changed or deleted outside the service only show up after it.
  Future<ReconcileResult> reconcile() async {
    final watch = Stopwatch()..start();
    final folders = await _folders();
    logger.info(
      'Reconciling the object index with the volume',
      fields: {'buckets': folders.length},
    );

    final total = ReconcileResult();
    for (final MapEntry(key: name, value: dir) in folders.entries) {
      final bucketWatch = Stopwatch()..start();
      try {
        final result = await objectService.objectMeta.reconcileBucket(
          name,
          dir,
        );
        total.add(result);
        logger.info(
          'Bucket reconciled',
          fields: {
            'bucket': name,
            ...result.fields,
            'ms': bucketWatch.elapsedMilliseconds,
          },
        );
      } catch (e, stackTrace) {
        total.errors++;
        logger.error(
          'Could not reconcile a bucket',
          error: e,
          stackTrace: stackTrace,
          fields: {'bucket': name},
        );
      }
    }

    final fields = {
      'buckets': folders.length,
      ...total.fields,
      'ms': watch.elapsedMilliseconds,
    };
    if (total.errors == 0) {
      logger.info('Object index reconciled', fields: fields);
    } else {
      logger.warning('Object index reconciled with errors', fields: fields);
    }
    return total;
  }

  /// Saves the manual order: [names] first to last. Names that are not
  /// buckets are ignored, and the buckets left out go after them.
  Future<void> reorder(List<String> names) async {
    for (final name in names) {
      if (!S3Validator.isValidBucketName(name)) {
        throw S3Exception.invalidBucketName(name);
      }
    }
    final folders = await _folders();
    await bucketRepo.savePositions(names.where(folders.containsKey).toList());
    logger.info('Buckets reordered', fields: {'buckets': names.length});
  }

  /// The bucket folders of the volume (one level, no stats), each with its
  /// row in the `bucket` table: a folder made by hand gets one, last in the
  /// manual order.
  Future<Map<String, Directory>> _folders() async {
    final storageDir = Directory(env.storageVolumePath);
    if (!await storageDir.exists()) return {};

    final folders = <String, Directory>{
      await for (final entity in storageDir.list())
        if (entity is Directory &&
            S3Validator.isValidBucketName(p.basename(entity.path)))
          p.basename(entity.path): entity,
    };
    await bucketRepo.ensure({
      for (final MapEntry(:key, :value) in folders.entries)
        key: (await value.stat()).changed.toUtc(),
    });
    return folders;
  }

  Future<bool> bucketExists(String bucketName) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    return Directory(_bucketPath(bucketName)).exists();
  }

  Future<void> _createFolder(String bucketName) async {
    // Bucket name with the S3 rules
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception(
        S3ErrorCode.invalidBucketName,
        message: intl.errors.s3.invalidBucketNameRules(bucket: bucketName),
        resource: bucketName,
      );
    }

    // As in S3, creating a bucket that already exists is a 409
    final bucketDir = Directory(_bucketPath(bucketName));
    if (await bucketDir.exists()) {
      throw S3Exception(
        S3ErrorCode.bucketAlreadyOwnedByYou,
        message: intl.errors.s3.bucketAlreadyExists(bucket: bucketName),
        resource: bucketName,
      );
    }
    await bucketDir.create(recursive: true);
  }

  Future<void> _deleteFolder(String bucketName) async {
    final dir = await _existingBucketDir(bucketName);

    // S3 requires the bucket to be empty. Empty folders (with only their
    // marker) are not objects and don't prevent it
    final hasObjects = await dir
        .list(recursive: true)
        .any(
          (entity) =>
              entity is File &&
              p.basename(entity.path) != S3Validator.folderMarker,
        );
    if (hasObjects) {
      throw S3Exception(
        S3ErrorCode.bucketNotEmpty,
        message: intl.errors.s3.bucketNotEmpty(bucket: bucketName),
        resource: bucketName,
      );
    }

    await dir.delete(recursive: true);
    await objectService.objectMeta.forgetBucket(bucketName);
  }

  String _bucketPath(String bucketName) =>
      p.join(env.storageVolumePath, bucketName);

  Future<Directory> _existingBucketDir(String bucketName) async {
    if (!S3Validator.isValidBucketName(bucketName)) {
      throw S3Exception.invalidBucketName(bucketName);
    }
    final dir = Directory(_bucketPath(bucketName));
    if (!await dir.exists()) {
      throw S3Exception.noSuchBucket(bucketName);
    }
    return dir;
  }

  BucketModel _toModel(BucketWithStats row) => BucketModel(
    name: row.bucket.name,
    objectCount: row.objects,
    size: row.size,
    creationDate: row.bucket.createdAt,
    lastModified: row.lastModified,
    description: row.bucket.description,
    color: row.bucket.color,
  );
}
