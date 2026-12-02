import 'package:service/feather.dart';

/// What the service is doing now (`GET /{admin}/stats`), for every bucket or
/// for one: the last minutes in slots of a few seconds, what is in progress
/// and the last changes. All of it comes from memory.
class StatsModel {
  /// Null for every bucket.
  final String? bucket;
  final DateTime at;

  /// The seconds each value of [bytesIn], [bytesOut] and [requests] covers.
  final int slotSeconds;
  final int uploadsInProgress;
  final int downloadsInProgress;

  /// One value per slot, oldest first; the last one is the last whole slot.
  final List<int> bytesIn;
  final List<int> bytesOut;
  final List<int> requests;

  /// Newest first.
  final List<ActivityEntry> activity;
  final ServiceInfoModel service;

  StatsModel({
    required this.bucket,
    required this.at,
    required this.slotSeconds,
    required this.uploadsInProgress,
    required this.downloadsInProgress,
    required this.bytesIn,
    required this.bytesOut,
    required this.requests,
    required this.activity,
    required this.service,
  });

  static final StatsModel example = StatsModel(
    bucket: null,
    at: DateTime.utc(2026, 12, 1, 10, 22, 35),
    slotSeconds: 2,
    uploadsInProgress: 3,
    downloadsInProgress: 1,
    bytesIn: [88080384, 91226112, 89128960],
    bytesOut: [16777216, 15728640, 17825792],
    requests: [248, 262, 251],
    activity: [ActivityEntry.example],
    service: ServiceInfoModel.example,
  );

  Map<String, Object?> toJson() => {
    'bucket': bucket,
    'at': at.toJsonDate(),
    'slot_seconds': slotSeconds,
    'uploads_in_progress': uploadsInProgress,
    'downloads_in_progress': downloadsInProgress,
    'bytes_in': bytesIn,
    'bytes_out': bytesOut,
    'requests': requests,
    'activity': [for (final entry in activity) entry.toJson()],
    'service': service.toJson(),
  };
}

/// The process that serves the requests.
class ServiceInfoModel {
  final String version;
  final DateTime startedAt;
  final int uptimeSeconds;

  /// The memory of the process (its resident set size).
  final int memoryBytes;

  /// The SQLite file and its write-ahead log.
  final int databaseBytes;

  ServiceInfoModel({
    required this.version,
    required this.startedAt,
    required this.uptimeSeconds,
    required this.memoryBytes,
    required this.databaseBytes,
  });

  static final ServiceInfoModel example = ServiceInfoModel(
    version: FeatherIO.version,
    startedAt: DateTime.utc(2026, 11, 19, 6, 12),
    uptimeSeconds: 1051835,
    memoryBytes: 90177536,
    databaseBytes: 14889779,
  );

  Map<String, Object?> toJson() => {
    'version': version,
    'started_at': startedAt.toJsonDate(),
    'uptime_seconds': uptimeSeconds,
    'memory_bytes': memoryBytes,
    'database_bytes': databaseBytes,
  };
}
