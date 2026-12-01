import 'package:service/feather.dart';

/// What ListBuckets can be sorted by (`?sort=`); [position] is the manual
/// order of the console, the default.
enum BucketSortColumn {
  position('position'),
  name('name'),
  objects('objects'),
  size('size'),
  createdAt('created_at');

  /// Its value in `?sort=`
  final String param;

  const BucketSortColumn(this.param);
}

/// The order of ListBuckets: `?sort=size&order=desc`. Ties go by name.
class BucketSort {
  final BucketSortColumn column;
  final bool ascending;

  const BucketSort(this.column, {this.ascending = true});

  /// The manual order, when the request has no `sort`
  static const BucketSort manual = BucketSort(BucketSortColumn.position);

  /// Reads `sort` and `order` (`asc`, the default, or `desc`); an unknown
  /// value is an `InvalidArgument`.
  factory BucketSort.fromQuery(Map<String, String> query) {
    final sort = query['sort'];
    final order = query['order'];
    final column = sort == null
        ? BucketSortColumn.position
        : BucketSortColumn.values.where((c) => c.param == sort).firstOrNull;
    if (column == null) {
      throw S3Exception(
        S3ErrorCode.invalidArgument,
        message: intl.errors.s3.invalidSort(value: sort!),
        resource: sort,
      );
    }
    if (order != null && order != 'asc' && order != 'desc') {
      throw S3Exception(
        S3ErrorCode.invalidArgument,
        message: intl.errors.s3.invalidSortOrder(value: order),
        resource: order,
      );
    }
    return BucketSort(column, ascending: order != 'desc');
  }
}
