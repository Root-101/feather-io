import 'package:console/app_exporter.dart';

/// What the objects of a folder can be sorted by
enum ObjectSortColumn {
  name('name'),
  size('size'),
  modified('modified');

  /// Its value in `?sort=`, in the URL and on the service
  final String param;

  const ObjectSortColumn(this.param);
}

/// What the browser asks of a folder besides listing it: a search by name, the
/// filter and the order. The service applies it to the whole folder
/// (`GET /{bucket}?search=&type=&size=&date=&sort=&order=`), and it goes in
/// the URL of the browser with the same names
class ObjectQuery {
  /// Text the names must contain; empty for no search
  final String search;
  final ObjectFilter filter;

  /// Null for the order of the listing (folders and objects by key)
  final ObjectSortColumn? sort;
  final bool ascending;

  const ObjectQuery({
    this.search = '',
    this.filter = ObjectFilter.none,
    this.sort,
    this.ascending = true,
  });

  static const ObjectQuery none = ObjectQuery();

  /// False for a plain listing of the folder
  bool get isActive => search.isNotEmpty || filter.isActive || sort != null;

  /// From the parameters of the URL; anything unknown is left out
  factory ObjectQuery.fromParams(Map<String, String> params) {
    Set<T> options<T>(String name, Map<String, T> values) => {
      for (final value in (params[name] ?? '').split(',')) ?values[value],
    };

    final sort = ObjectSortColumn.values
        .where((c) => c.param == params['sort'])
        .firstOrNull;
    return ObjectQuery(
      search: params['search'] ?? '',
      filter: ObjectFilter(
        types: options('type', ObjectTypeFilter.values.asNameMap()),
        sizes: options('size', ObjectSizeFilter.values.asNameMap()),
        dates: options('date', {
          for (final date in ObjectDateFilter.values) date.param: date,
        }),
      ),
      sort: sort,
      ascending: sort == null || params['order'] != 'desc',
    );
  }

  /// For the URL and the service; nothing for a plain listing
  Map<String, String> toParams() => {
    if (search.isNotEmpty) 'search': search,
    if (filter.types.isNotEmpty)
      'type': filter.types.map((t) => t.name).join(','),
    if (filter.sizes.isNotEmpty)
      'size': filter.sizes.map((s) => s.name).join(','),
    if (filter.dates.isNotEmpty)
      'date': filter.dates.map((d) => d.param).join(','),
    if (sort != null) ...{
      'sort': sort!.param,
      'order': ascending ? 'asc' : 'desc',
    },
  };

  ObjectQuery withSearch(String search) => ObjectQuery(
    search: search,
    filter: filter,
    sort: sort,
    ascending: ascending,
  );

  ObjectQuery withFilter(ObjectFilter filter) => ObjectQuery(
    search: search,
    filter: filter,
    sort: sort,
    ascending: ascending,
  );

  /// After clicking the header of [clicked]: ascending, then descending, then
  /// back to the order of the listing
  ObjectQuery nextSort(ObjectSortColumn clicked) {
    final (column, ascending) = clicked != sort
        ? (clicked, true)
        : this.ascending
        ? (clicked, false)
        : (null, true);
    return ObjectQuery(
      search: search,
      filter: filter,
      sort: column,
      ascending: ascending,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ObjectQuery &&
      other.search == search &&
      other.filter == filter &&
      other.sort == sort &&
      other.ascending == ascending;

  @override
  int get hashCode => Object.hash(search, filter, sort, ascending);
}
