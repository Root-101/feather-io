import 'package:console/app_exporter.dart';

/// What the buckets (or one) hold now
class StorageStatsModel {
  final int objects;
  final int sizeBytes;
  final int buckets;

  /// The biggest buckets first; empty for a single bucket
  final List<BucketSizeModel> largest;

  /// Multipart uploads started and neither completed nor aborted
  final int pendingUploads;

  StorageStatsModel({
    required this.objects,
    required this.sizeBytes,
    required this.buckets,
    required this.largest,
    required this.pendingUploads,
  });
}
