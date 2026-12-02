import 'package:console/app_exporter.dart';
import 'package:dio/dio.dart';

class OverviewClient extends BaseClient {
  @override
  String get baseUrl => Environment.serviceUrl;

  OverviewClient(super.dio);

  String get _statsUrl => '$baseUrl/${Environment.adminPrefix}/stats';

  /// What the service is doing now, for every bucket or for [bucket]
  Future<StatsResponse> getStats({String? bucket, String? token}) async {
    Response rawResponse = await dio.get(
      _statsUrl,
      queryParameters: {'bucket': ?bucket},
      options: options(token: token),
    );

    return StatsResponse.fromJson(rawResponse.data);
  }

  /// What the service did in [range], for every bucket or for [bucket]
  Future<StatsHistoryResponse> getHistory({
    required String range,
    String? bucket,
    String? token,
  }) async {
    Response rawResponse = await dio.get(
      '$_statsUrl/history',
      queryParameters: {'range': range, 'bucket': ?bucket},
      options: options(token: token),
    );

    return StatsHistoryResponse.fromJson(rawResponse.data);
  }
}

//---------- STATS RESPONSE ----------
class StatsResponse {
  final int slotSeconds;
  final int uploadsInProgress;
  final int downloadsInProgress;
  final List<int> bytesIn;
  final List<int> bytesOut;
  final List<int> requests;
  final List<ActivityEntryResponse> activity;
  final ServiceInfoResponse service;

  StatsResponse({
    required this.slotSeconds,
    required this.uploadsInProgress,
    required this.downloadsInProgress,
    required this.bytesIn,
    required this.bytesOut,
    required this.requests,
    required this.activity,
    required this.service,
  });

  factory StatsResponse.fromJson(Map<String, dynamic> json) {
    return StatsResponse(
      slotSeconds: json['slot_seconds'],
      uploadsInProgress: json['uploads_in_progress'],
      downloadsInProgress: json['downloads_in_progress'],
      bytesIn: (json['bytes_in'] as List).cast<int>(),
      bytesOut: (json['bytes_out'] as List).cast<int>(),
      requests: (json['requests'] as List).cast<int>(),
      activity: (json['activity'] as List)
          .map((e) => ActivityEntryResponse.fromJson(e))
          .toList(),
      service: ServiceInfoResponse.fromJson(json['service']),
    );
  }
}

//---------- ACTIVITY ENTRY RESPONSE ----------
class ActivityEntryResponse {
  final String at;
  final String operation;
  final String bucket;
  final String? key;
  final int? sizeBytes;
  final int? objects;
  final String actor;
  final String? actorName;

  ActivityEntryResponse({
    required this.at,
    required this.operation,
    required this.bucket,
    required this.actor,
    this.key,
    this.sizeBytes,
    this.objects,
    this.actorName,
  });

  factory ActivityEntryResponse.fromJson(Map<String, dynamic> json) {
    return ActivityEntryResponse(
      at: json['at'],
      operation: json['operation'],
      bucket: json['bucket'],
      key: json['key'],
      sizeBytes: json['size_bytes'],
      objects: json['objects'],
      actor: json['actor'],
      actorName: json['actor_name'],
    );
  }
}

//---------- SERVICE INFO RESPONSE ----------
class ServiceInfoResponse {
  final String version;
  final int uptimeSeconds;
  final int memoryBytes;
  final int databaseBytes;

  ServiceInfoResponse({
    required this.version,
    required this.uptimeSeconds,
    required this.memoryBytes,
    required this.databaseBytes,
  });

  factory ServiceInfoResponse.fromJson(Map<String, dynamic> json) {
    return ServiceInfoResponse(
      version: json['version'],
      uptimeSeconds: json['uptime_seconds'],
      memoryBytes: json['memory_bytes'],
      databaseBytes: json['database_bytes'],
    );
  }
}

//---------- STATS HISTORY RESPONSE ----------
class StatsHistoryResponse {
  final String range;
  final int stepSeconds;
  final List<StatsPointResponse> points;
  final StatsCountersResponse totals;
  final StorageStatsResponse storage;

  StatsHistoryResponse({
    required this.range,
    required this.stepSeconds,
    required this.points,
    required this.totals,
    required this.storage,
  });

  factory StatsHistoryResponse.fromJson(Map<String, dynamic> json) {
    return StatsHistoryResponse(
      range: json['range'],
      stepSeconds: json['step_seconds'],
      points: (json['points'] as List)
          .map((e) => StatsPointResponse.fromJson(e))
          .toList(),
      totals: StatsCountersResponse.fromJson(json['totals']),
      storage: StorageStatsResponse.fromJson(json['storage']),
    );
  }
}

//---------- STATS COUNTERS RESPONSE ----------
class StatsCountersResponse {
  final int uploads;
  final int bytesIn;
  final int downloads;
  final int bytesOut;
  final int deletes;
  final int requests;
  final int errors;

  StatsCountersResponse({
    required this.uploads,
    required this.bytesIn,
    required this.downloads,
    required this.bytesOut,
    required this.deletes,
    required this.requests,
    required this.errors,
  });

  factory StatsCountersResponse.fromJson(Map<String, dynamic> json) {
    return StatsCountersResponse(
      uploads: json['uploads'],
      bytesIn: json['bytes_in'],
      downloads: json['downloads'],
      bytesOut: json['bytes_out'],
      deletes: json['deletes'],
      requests: json['requests'],
      errors: json['errors'],
    );
  }
}

//---------- STATS POINT RESPONSE ----------
class StatsPointResponse {
  final String start;
  final StatsCountersResponse counters;

  StatsPointResponse({required this.start, required this.counters});

  factory StatsPointResponse.fromJson(Map<String, dynamic> json) {
    return StatsPointResponse(
      start: json['start'],
      counters: StatsCountersResponse.fromJson(json),
    );
  }
}

//---------- STORAGE STATS RESPONSE ----------
class StorageStatsResponse {
  final int objects;
  final int sizeBytes;
  final int buckets;
  final List<BucketSizeResponse> largest;
  final int pendingUploads;

  StorageStatsResponse({
    required this.objects,
    required this.sizeBytes,
    required this.buckets,
    required this.largest,
    required this.pendingUploads,
  });

  factory StorageStatsResponse.fromJson(Map<String, dynamic> json) {
    return StorageStatsResponse(
      objects: json['objects'],
      sizeBytes: json['size_bytes'],
      buckets: json['buckets'],
      largest: (json['largest'] as List)
          .map((e) => BucketSizeResponse.fromJson(e))
          .toList(),
      pendingUploads: json['pending_uploads'],
    );
  }
}

//---------- BUCKET SIZE RESPONSE ----------
class BucketSizeResponse {
  final String name;
  final int objects;
  final int sizeBytes;

  BucketSizeResponse({
    required this.name,
    required this.objects,
    required this.sizeBytes,
  });

  factory BucketSizeResponse.fromJson(Map<String, dynamic> json) {
    return BucketSizeResponse(
      name: json['name'],
      objects: json['objects'],
      sizeBytes: json['size_bytes'],
    );
  }
}
