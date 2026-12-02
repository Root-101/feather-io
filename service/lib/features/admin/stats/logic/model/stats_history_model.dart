import 'package:service/feather.dart';

/// The ranges of the history (`?range=`): which rows each one reads and how
/// many it joins into a point of the chart.
enum StatsRange {
  hour('1h', StatsResolution.minute, stepSeconds: 60, points: 60),
  day('24h', StatsResolution.minute, stepSeconds: 900, points: 96),
  week('7d', StatsResolution.hour, stepSeconds: 3600, points: 168),
  month('30d', StatsResolution.hour, stepSeconds: 21600, points: 120);

  final String json;
  final StatsResolution resolution;
  final int stepSeconds;
  final int points;

  const StatsRange(
    this.json,
    this.resolution, {
    required this.stepSeconds,
    required this.points,
  });

  static StatsRange? parse(String value) =>
      values.where((range) => range.json == value).firstOrNull;

  static String get allowed => values.map((range) => range.json).join(', ');
}

/// What happened in a period of the chart.
class StatsPointModel {
  final DateTime start;
  final StatsCounters counters;

  StatsPointModel(this.start, this.counters);

  Map<String, Object?> toJson() => {
    'start': start.toJsonDate(),
    ...counters.toJson(),
  };
}

/// What the service did in a range (`GET /{admin}/stats/history`), for every
/// bucket or for one, and what it stores now.
class StatsHistoryModel {
  /// Null for every bucket.
  final String? bucket;
  final StatsRange range;

  /// Every period of the range, oldest first, the ones without activity too;
  /// the last one is the period in progress.
  final List<StatsPointModel> points;
  final StatsCounters totals;
  final StorageStatsModel storage;

  StatsHistoryModel({
    required this.bucket,
    required this.range,
    required this.points,
    required this.totals,
    required this.storage,
  });

  static final StatsHistoryModel example = StatsHistoryModel(
    bucket: null,
    range: StatsRange.day,
    points: [
      StatsPointModel(
        DateTime.utc(2026, 12, 1, 10, 15),
        StatsCounters(
          uploads: 31,
          bytesIn: 412316860,
          downloads: 58,
          bytesOut: 96468992,
          deletes: 4,
          requests: 436,
        ),
      ),
    ],
    totals: StatsCounters(
      uploads: 2140,
      bytesIn: 19756849562,
      downloads: 5310,
      bytesOut: 6657199308,
      deletes: 312,
      requests: 41800,
      errors: 14,
    ),
    storage: StorageStatsModel.example,
  );

  Map<String, Object?> toJson() => {
    'bucket': bucket,
    'range': range.json,
    'step_seconds': range.stepSeconds,
    'points': [for (final point in points) point.toJson()],
    'totals': totals.toJson(),
    'storage': storage.toJson(),
  };
}

/// What the buckets (or one) hold now.
class StorageStatsModel {
  final int objects;
  final int size;
  final int buckets;

  /// The biggest buckets first; empty for a single bucket.
  final List<BucketSizeModel> largest;

  /// Multipart uploads started and neither completed nor aborted.
  final int pendingUploads;

  StorageStatsModel({
    required this.objects,
    required this.size,
    required this.buckets,
    required this.largest,
    required this.pendingUploads,
  });

  static final StorageStatsModel example = StorageStatsModel(
    objects: 48210,
    size: 198212741530,
    buckets: 5,
    largest: [
      BucketSizeModel(name: 'backups', objects: 3210, size: 130352250880),
    ],
    pendingUploads: 3,
  );

  Map<String, Object?> toJson() => {
    'objects': objects,
    'size_bytes': size,
    'buckets': buckets,
    'largest': [for (final bucket in largest) bucket.toJson()],
    'pending_uploads': pendingUploads,
  };
}

class BucketSizeModel {
  final String name;
  final int objects;
  final int size;

  BucketSizeModel({
    required this.name,
    required this.objects,
    required this.size,
  });

  Map<String, Object?> toJson() => {
    'name': name,
    'objects': objects,
    'size_bytes': size,
  };
}
