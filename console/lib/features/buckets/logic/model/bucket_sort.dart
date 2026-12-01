/// What the bucket list can be sorted by; [position] is the manual order
/// (dragged in the *Buckets* section), the default
enum BucketSortColumn {
  position('position'),
  name('name'),
  objects('objects'),
  size('size'),
  createdAt('created_at');

  /// Its value in `?sort=`, in the URL and on the service
  final String param;

  const BucketSortColumn(this.param);
}

/// The order of the bucket list, sorted by the service
/// (`GET /?sort=size&order=desc`)
class BucketSort {
  final BucketSortColumn column;
  final bool ascending;

  const BucketSort(this.column, {this.ascending = true});

  static const BucketSort manual = BucketSort(BucketSortColumn.position);

  bool get isManual => this == manual;

  /// From `?sort=&order=`; anything unknown is the manual order
  factory BucketSort.fromParams(String? sort, String? order) {
    final column = BucketSortColumn.values
        .where((c) => c.param == sort)
        .firstOrNull;
    if (column == null) return manual;
    return BucketSort(column, ascending: order != 'desc');
  }

  /// `sort` and `order` for the URL and the service; nothing for the manual
  /// order
  Map<String, String> toParams() => isManual
      ? const {}
      : {'sort': column.param, 'order': ascending ? 'asc' : 'desc'};

  /// After clicking the header of [clicked]: ascending, then descending, then
  /// back to the manual order
  BucketSort next(BucketSortColumn clicked) {
    if (clicked != column) return BucketSort(clicked);
    return ascending ? BucketSort(column, ascending: false) : manual;
  }

  @override
  bool operator ==(Object other) =>
      other is BucketSort &&
      other.column == column &&
      other.ascending == ascending;

  @override
  int get hashCode => Object.hash(column, ascending);
}
