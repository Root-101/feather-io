import 'package:service/feather.dart';

/// The statistics of the console's *Overview*: what is happening now (from
/// memory, asked every few seconds) and the history of a range (from the
/// database).
class StatsController {
  final StatsService stats = di.find();

  Future<ResponseEntity> now(RequestEntity request) async {
    return ResponseEntity.ok(body: stats.snapshot(bucket: _bucket(request)));
  }

  Future<ResponseEntity> history(RequestEntity request) async {
    final value = request.queryParams['range'] ?? StatsRange.day.json;
    final range = StatsRange.parse(value);
    if (range == null) {
      throw AppException(
        ErrorCode.statsInvalidRange,
        intl.errors.stats.invalidRange(
          value: value,
          allowed: StatsRange.allowed,
        ),
      );
    }
    return ResponseEntity.ok(
      body: await stats.history(range: range, bucket: _bucket(request)),
    );
  }

  /// `?bucket=`: one bucket; without it (or empty), every bucket.
  String? _bucket(RequestEntity request) {
    final bucket = request.queryParams['bucket'];
    if (bucket == null || bucket.isEmpty) return null;
    if (!S3Validator.isValidBucketName(bucket)) {
      throw S3Exception.invalidBucketName(bucket);
    }
    return bucket;
  }
}
