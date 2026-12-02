import 'package:service/feather.dart';

/// A change of the storage, as the recent activity names it.
enum ActivityOperation {
  upload('upload'),
  copy('copy'),
  delete('delete'),
  deleteFolder('delete_folder'),
  bucketCreated('bucket_created'),
  bucketDeleted('bucket_deleted'),
  bucketEmptied('bucket_emptied');

  final String json;

  const ActivityOperation(this.json);
}

/// Who made a change: the console (the JWT of the root key), an S3 client that
/// signs with the root key or with an access key, or nobody (an anonymous
/// rule).
enum ActivityActor {
  console('console'),
  rootKey('root_key'),
  accessKey('access_key'),
  anonymous('anonymous');

  final String json;

  const ActivityActor(this.json);
}

/// One change that ended well. Kept in memory only (the last ones), never a
/// read nor an error.
class ActivityEntry {
  final DateTime at;
  final ActivityOperation operation;
  final String bucket;

  /// The object or the folder; null for what changes a whole bucket and for a
  /// multi-delete.
  final String? key;

  /// The bytes of an upload or a copy.
  final int? size;

  /// The objects deleted, when the operation deletes several.
  final int? objects;
  final ActivityActor actor;

  /// The name of the access key.
  final String? actorName;

  ActivityEntry({
    required this.at,
    required this.operation,
    required this.bucket,
    required this.actor,
    this.key,
    this.size,
    this.objects,
    this.actorName,
  });

  static final ActivityEntry example = ActivityEntry(
    at: DateTime.utc(2026, 12, 1, 10, 22, 31),
    operation: ActivityOperation.upload,
    bucket: 'backups',
    key: 'nas/2026-12-01/db.tar.zst',
    size: 1932735283,
    actor: ActivityActor.accessKey,
    actorName: 'Backups NAS',
  );

  Map<String, Object?> toJson() => {
    'at': at.toJsonDate(),
    'operation': operation.json,
    'bucket': bucket,
    'key': key,
    'size_bytes': size,
    'objects': objects,
    'actor': actor.json,
    'actor_name': actorName,
  };
}
