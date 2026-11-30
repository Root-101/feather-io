import 'package:service/feather.dart';

/// The manual order of the buckets: their names, first to last. Buckets left
/// out keep their place; names that are not buckets are ignored.
class BucketOrderRequest implements Validatable {
  static const int maxBuckets = 1000;

  final List<String>? buckets;

  BucketOrderRequest({this.buckets});

  /// The example of the OpenAPI document.
  static final BucketOrderRequest example = BucketOrderRequest(
    buckets: ['photos', 'backups', 'documents'],
  );

  factory BucketOrderRequest.fromJson(Map<String, dynamic> json) {
    return BucketOrderRequest(buckets: json.field<List<String>?>('buckets'));
  }

  @override
  ConstraintValidatorContext validate() => ConstraintValidatorContext()
    ..field('buckets', buckets)
        .notNull()
        .size(min: 1, max: maxBuckets)
        .custom(
          (names) => names != null && names.toSet().length != names.length
              ? intl.errors.validations.repeatedBucket
              : null,
        );

  Map<String, Object?> toJson() => {'buckets': buckets};
}
