import 'package:service/feather.dart';

/// Kind of an object, by the extension of its name (`?type=`). [other] is
/// every name without one of these extensions.
enum ObjectType {
  image('image', [
    'png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'bmp', 'ico', 'tif', 'tiff',
    'avif', 'heic', //
  ]),
  video('video', [
    'mp4', 'webm', 'mov', 'avi', 'mkv', 'm4v', 'mpeg', 'mpg', 'wmv', 'flv',
    '3gp', //
  ]),
  audio('audio', ['mp3', 'wav', 'ogg', 'flac', 'aac', 'm4a', 'wma', 'opus']),
  document('document', [
    'pdf', 'txt', 'md', 'csv', 'json', 'xml', 'html', 'htm', 'css', 'js',
    'yaml', 'yml', 'log', 'rtf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
    'odt', 'ods', 'odp', //
  ]),
  archive('archive', ['zip', 'tar', 'gz', 'tgz', 'rar', '7z', 'bz2', 'xz']),
  other('other', []);

  final String param;
  final List<String> extensions;

  const ObjectType(this.param, this.extensions);
}

/// Size range of an object (`?size=`): under 1 MiB, from 1 to 100 MiB, over
/// 100 MiB.
enum ObjectSizeRange {
  small('small'),
  medium('medium'),
  large('large');

  static const int mib = 1024 * 1024;

  final String param;

  const ObjectSizeRange(this.param);
}

/// Age of the last modification of an object (`?date=`).
enum ObjectAge {
  last24Hours('last_24_hours', Duration(hours: 24)),
  last7Days('last_7_days', Duration(days: 7)),
  last30Days('last_30_days', Duration(days: 30)),

  /// More than 30 days ago
  older('older', Duration(days: 30));

  final String param;
  final Duration age;

  const ObjectAge(this.param, this.age);
}

/// What the objects of a folder can be sorted by (`?sort=`).
enum ObjectSortColumn {
  name('name'),
  size('size'),
  modified('modified');

  final String param;

  const ObjectSortColumn(this.param);
}

/// The console's search of a folder, on ListObjects: one level of the bucket
/// (the objects and folders right under the prefix) searched by name,
/// filtered, sorted and paged by position.
/// `?search=foto&type=image,video&size=small&date=last_7_days&sort=size&order=desc&offset=100`.
/// S3 clients never send any of it.
class ObjectQuery {
  /// Text the name must contain, whatever its case
  final String? search;

  /// Within a group one option is enough; every group with options must
  /// match. Folders have no type, size or date: any filter leaves them out
  final Set<ObjectType> types;
  final Set<ObjectSizeRange> sizes;
  final Set<ObjectAge> ages;

  final ObjectSortColumn sort;
  final bool ascending;

  /// Entries to skip: the page starts after them
  final int offset;

  const ObjectQuery({
    this.search,
    this.types = const {},
    this.sizes = const {},
    this.ages = const {},
    this.sort = ObjectSortColumn.name,
    this.ascending = true,
    this.offset = 0,
  });

  bool get hasFilters =>
      types.isNotEmpty || sizes.isNotEmpty || ages.isNotEmpty;

  /// The query of a request, or null when it has none of its parameters (a
  /// plain S3 listing). An unknown value is an `InvalidArgument`.
  static ObjectQuery? fromQuery(Map<String, String> query) {
    const names = ['search', 'type', 'size', 'date', 'sort', 'order', 'offset'];
    if (!names.any(query.containsKey)) return null;

    S3Exception invalid(String message, String value) => S3Exception(
      S3ErrorCode.invalidArgument,
      message: message,
      resource: value,
    );

    /// The options of a filter (`a,b`), each one of [params]
    Set<T> options<T>(String name, Map<String, T> params) => {
      for (final value in (query[name] ?? '').split(','))
        if (value.isNotEmpty)
          params[value] ??
              (throw invalid(
                intl.errors.s3.invalidObjectFilter(
                  name: name,
                  value: value,
                  allowed: params.keys.join(', '),
                ),
                value,
              )),
    };

    final sort = query['sort'];
    final column = sort == null
        ? ObjectSortColumn.name
        : ObjectSortColumn.values.where((c) => c.param == sort).firstOrNull;
    if (column == null) {
      throw invalid(intl.errors.s3.invalidObjectSort(value: sort!), sort);
    }
    final order = query['order'];
    if (order != null && order != 'asc' && order != 'desc') {
      throw invalid(intl.errors.s3.invalidSortOrder(value: order), order);
    }
    final offset = int.tryParse(query['offset'] ?? '0');
    if (offset == null || offset < 0) {
      throw invalid(intl.errors.s3.offsetInvalid, query['offset']!);
    }
    final search = query['search'];

    return ObjectQuery(
      search: search == null || search.isEmpty ? null : search,
      types: options('type', {
        for (final type in ObjectType.values) type.param: type,
      }),
      sizes: options('size', {
        for (final size in ObjectSizeRange.values) size.param: size,
      }),
      ages: options('date', {
        for (final age in ObjectAge.values) age.param: age,
      }),
      sort: column,
      ascending: order != 'desc',
      offset: offset,
    );
  }
}
