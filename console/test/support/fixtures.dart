import 'package:console/app_exporter.dart';
import 'package:dio/dio.dart';

/// An access key with sensible defaults; each test changes only what it checks
AccessKeyModel accessKey({
  String id = 'FIOKAAAAAAAAAAAAAAAA',
  String name = 'Key',
  bool enabled = true,
  bool expired = false,
  AccessKeyLevel? allBuckets,
  List<AccessKeyGrantModel> grants = const [],
  DateTime? expiresAt,
  DateTime? lastUsedAt,
  String? secret,
}) {
  return AccessKeyModel(
    id: id,
    name: name,
    enabled: enabled,
    expired: expired,
    allBuckets: allBuckets,
    grants: grants,
    expiresAt: expiresAt,
    createdAt: DateTime(2026, 10, 1),
    lastUsedAt: lastUsedAt,
    secret: secret,
  );
}

AccessKeyGrantModel grant(String bucket, AccessKeyLevel access) =>
    AccessKeyGrantModel(bucket: bucket, access: access);

/// A bucket with sensible defaults
BucketModel bucket(String name, {int objectCount = 0, int sizeBytes = 0}) =>
    BucketModel(
      name: name,
      objectCount: objectCount,
      sizeBytes: sizeBytes,
      creationDate: DateTime(2026, 10, 1),
    );

/// The session every cubit reads its token from
AuthModel session() => AuthModel(accessToken: 'jwt', expireAt: DateTime(2100));

/// An error as the repos throw it (already converted)
GlobalException apiError([String message = 'boom']) =>
    GlobalException(type: GlobalExceptionType.general, message: message);

/// What Dio throws for an error response of the service
DioException httpError(int status, Object? data) {
  final options = RequestOptions(path: '/');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: options, statusCode: status, data: data),
  );
}

/// Lets the listeners of the global bus run
Future<void> busDelivered() => Future<void>.delayed(Duration.zero);

/// What the service is doing now, with sensible defaults
OverviewStatsModel overviewStats({
  List<int> bytesIn = const [0, 2048, 4096],
  List<int> bytesOut = const [0, 0, 1024],
  List<int> requests = const [0, 4, 10],
  int uploadsInProgress = 0,
  int downloadsInProgress = 0,
  List<ActivityEntryModel> activity = const [],
}) {
  return OverviewStatsModel(
    slotSeconds: 2,
    uploadsInProgress: uploadsInProgress,
    downloadsInProgress: downloadsInProgress,
    bytesIn: bytesIn,
    bytesOut: bytesOut,
    requests: requests,
    activity: activity,
    service: ServiceInfoModel(
      version: '1.4.0',
      uptime: const Duration(days: 12, hours: 4),
      memoryBytes: 90 * 1024 * 1024,
      databaseBytes: 14 * 1024 * 1024,
    ),
  );
}

/// The history of a range: two points and what the buckets hold
OverviewHistoryModel overviewHistory({
  OverviewRange range = OverviewRange.day,
  OverviewCountersModel totals = const OverviewCountersModel(
    uploads: 3,
    bytesIn: 3 * 1024 * 1024,
    downloads: 1,
    bytesOut: 1024 * 1024,
    deletes: 2,
    requests: 40,
    errors: 1,
  ),
  List<BucketSizeModel>? largest,
}) {
  return OverviewHistoryModel(
    range: range,
    step: const Duration(minutes: 15),
    points: [
      OverviewPointModel(
        start: DateTime(2026, 12, 1, 10),
        counters: const OverviewCountersModel(
          uploads: 1,
          bytesIn: 1024 * 1024,
          requests: 10,
        ),
      ),
      OverviewPointModel(
        start: DateTime(2026, 12, 1, 10, 15),
        counters: const OverviewCountersModel(
          uploads: 2,
          bytesIn: 2 * 1024 * 1024,
          downloads: 1,
          bytesOut: 1024 * 1024,
          requests: 30,
        ),
      ),
    ],
    totals: totals,
    storage: StorageStatsModel(
      objects: 48210,
      sizeBytes: 5 * 1024 * 1024 * 1024,
      buckets: 2,
      largest:
          largest ??
          [
            BucketSizeModel(
              name: 'backups',
              objects: 3210,
              sizeBytes: 4 * 1024 * 1024 * 1024,
            ),
            BucketSizeModel(
              name: 'media',
              objects: 45000,
              sizeBytes: 1024 * 1024 * 1024,
            ),
          ],
      pendingUploads: 3,
    ),
  );
}

/// A change in the recent activity
ActivityEntryModel activityEntry({
  ActivityOperation operation = ActivityOperation.upload,
  String bucket = 'media',
  String? key = 'photos/a.jpg',
  int? sizeBytes,
  int? objects,
  ActivityActor actor = ActivityActor.console,
  String? actorName,
  DateTime? at,
}) {
  return ActivityEntryModel(
    at: at ?? DateTime.now(),
    operation: operation,
    bucket: bucket,
    key: key,
    sizeBytes: sizeBytes,
    objects: objects,
    actor: actor,
    actorName: actorName,
  );
}
