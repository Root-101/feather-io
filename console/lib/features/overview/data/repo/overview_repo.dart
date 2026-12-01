import 'package:console/app_exporter.dart';

class OverviewRepo {
  final OverviewClient _client;

  OverviewRepo(this._client);

  Future<OverviewStatsModel> getStats({String? bucket, String? token}) async {
    try {
      final response = await _client.getStats(bucket: bucket, token: token);
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<OverviewHistoryModel> getHistory({
    required OverviewRange range,
    String? bucket,
    String? token,
  }) async {
    try {
      final response = await _client.getHistory(
        range: range.param,
        bucket: bucket,
        token: token,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }
}

extension StatsResponseToModel on StatsResponse {
  OverviewStatsModel toModel() {
    return OverviewStatsModel(
      slotSeconds: slotSeconds,
      uploadsInProgress: uploadsInProgress,
      downloadsInProgress: downloadsInProgress,
      bytesIn: bytesIn,
      bytesOut: bytesOut,
      requests: requests,
      activity: activity.map((e) => e.toModel()).toList(),
      service: service.toModel(),
    );
  }
}

extension ActivityEntryResponseToModel on ActivityEntryResponse {
  ActivityEntryModel toModel() {
    return ActivityEntryModel(
      at: DateTime.parse(at).toLocal(),
      operation: ActivityOperation.fromJson(operation),
      bucket: bucket,
      key: key,
      sizeBytes: sizeBytes,
      objects: objects,
      actor: ActivityActor.fromJson(actor),
      actorName: actorName,
    );
  }
}

extension ServiceInfoResponseToModel on ServiceInfoResponse {
  ServiceInfoModel toModel() {
    return ServiceInfoModel(
      version: version,
      uptime: Duration(seconds: uptimeSeconds),
      memoryBytes: memoryBytes,
      databaseBytes: databaseBytes,
    );
  }
}

extension StatsHistoryResponseToModel on StatsHistoryResponse {
  OverviewHistoryModel toModel() {
    return OverviewHistoryModel(
      range: OverviewRange.fromParam(range),
      step: Duration(seconds: stepSeconds),
      points: points.map((e) => e.toModel()).toList(),
      totals: totals.toModel(),
      storage: storage.toModel(),
    );
  }
}

extension StatsCountersResponseToModel on StatsCountersResponse {
  OverviewCountersModel toModel() {
    return OverviewCountersModel(
      uploads: uploads,
      bytesIn: bytesIn,
      downloads: downloads,
      bytesOut: bytesOut,
      deletes: deletes,
      requests: requests,
      errors: errors,
    );
  }
}

extension StatsPointResponseToModel on StatsPointResponse {
  OverviewPointModel toModel() {
    return OverviewPointModel(
      start: DateTime.parse(start).toLocal(),
      counters: counters.toModel(),
    );
  }
}

extension StorageStatsResponseToModel on StorageStatsResponse {
  StorageStatsModel toModel() {
    return StorageStatsModel(
      objects: objects,
      sizeBytes: sizeBytes,
      buckets: buckets,
      largest: largest.map((e) => e.toModel()).toList(),
      pendingUploads: pendingUploads,
    );
  }
}

extension BucketSizeResponseToModel on BucketSizeResponse {
  BucketSizeModel toModel() {
    return BucketSizeModel(name: name, objects: objects, sizeBytes: sizeBytes);
  }
}
