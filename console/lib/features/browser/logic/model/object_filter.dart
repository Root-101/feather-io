import 'package:console/app_exporter.dart';

/// Object filter of the browser, applied by the service. Within a group,
/// matching one option is enough; across groups all of them must match.
/// Folders have no type, size or date, so they are left out while any filter
/// is active
class ObjectFilter {
  final Set<ObjectTypeFilter> types;
  final Set<ObjectSizeFilter> sizes;
  final Set<ObjectDateFilter> dates;

  const ObjectFilter({
    this.types = const {},
    this.sizes = const {},
    this.dates = const {},
  });

  static const ObjectFilter none = ObjectFilter();

  /// Checked options, for the button's badge
  int get activeCount => types.length + sizes.length + dates.length;

  bool get isActive => activeCount > 0;

  ObjectFilter copyWith({
    Set<ObjectTypeFilter>? types,
    Set<ObjectSizeFilter>? sizes,
    Set<ObjectDateFilter>? dates,
  }) {
    return ObjectFilter(
      types: types ?? this.types,
      sizes: sizes ?? this.sizes,
      dates: dates ?? this.dates,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ObjectFilter &&
      _same(other.types, types) &&
      _same(other.sizes, sizes) &&
      _same(other.dates, dates);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(types),
    Object.hashAllUnordered(sizes),
    Object.hashAllUnordered(dates),
  );

  static bool _same<T>(Set<T> a, Set<T> b) =>
      a.length == b.length && a.containsAll(b);
}
