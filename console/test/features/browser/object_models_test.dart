import 'package:console/app_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PreviewType', () {
    test('Images, video, audio and PDF keep their type', () {
      expect(PreviewType.of('image/png'), 'image/png');
      expect(PreviewType.of('IMAGE/JPEG; q=1'), 'image/jpeg');
      expect(PreviewType.of('video/mp4'), 'video/mp4');
      expect(PreviewType.of('audio/mpeg'), 'audio/mpeg');
      expect(PreviewType.of('application/pdf'), 'application/pdf');
    });

    test('HTML, SVG and other markup or scripts are shown as text', () {
      for (final type in [
        'text/html',
        'text/html; charset=utf-8',
        'image/svg+xml',
        'application/xhtml+xml',
        'text/xml',
        'application/xml',
        'application/javascript',
        'text/plain',
        'application/json',
      ]) {
        expect(PreviewType.of(type), PreviewType.text, reason: type);
      }
    });

    test('Anything else, or no type, is downloaded', () {
      expect(PreviewType.of(null), PreviewType.download);
      expect(PreviewType.of(''), PreviewType.download);
      expect(PreviewType.of('application/zip'), PreviewType.download);
      expect(
        PreviewType.of('application/x-shockwave-flash'),
        PreviewType.download,
      );
    });
  });

  group('ObjectName', () {
    ObjectNameError? validate(String name, {String? current}) =>
        ObjectName.validate(
          name,
          existing: {'photos', 'a.jpg'},
          current: current,
        );

    test('A new name is valid', () {
      expect(validate('beach.jpg'), isNull);
      expect(validate('  beach.jpg  '), isNull);
    });

    test('Empty, the same name or one that exists', () {
      expect(validate('   '), ObjectNameError.empty);
      expect(validate('a.jpg', current: 'a.jpg'), ObjectNameError.unchanged);
      expect(validate('photos'), ObjectNameError.exists);
    });

    test('Characters the service rejects, dot names and very long names', () {
      for (final name in ['a/b', r'a\b', 'a:b', 'a*b', 'a?b', '.', '..']) {
        expect(validate(name), ObjectNameError.invalid, reason: name);
      }
      expect(validate('x' * 256), ObjectNameError.invalid);
    });
  });

  group('ObjectQuery', () {
    const query = ObjectQuery(
      search: 'foto',
      filter: ObjectFilter(
        types: {ObjectTypeFilter.image, ObjectTypeFilter.video},
        sizes: {ObjectSizeFilter.large},
        dates: {ObjectDateFilter.last7Days},
      ),
      sort: ObjectSortColumn.size,
      ascending: false,
    );

    test('A plain listing has no parameters', () {
      expect(ObjectQuery.none.isActive, isFalse);
      expect(ObjectQuery.none.toParams(), isEmpty);
      expect(ObjectQuery.fromParams(const {}), ObjectQuery.none);
    });

    test('Its parameters are the ones of the service', () {
      expect(query.isActive, isTrue);
      expect(query.toParams(), {
        'search': 'foto',
        'type': 'image,video',
        'size': 'large',
        'date': 'last_7_days',
        'sort': 'size',
        'order': 'desc',
      });
    });

    test('It comes back from the URL as it went', () {
      expect(ObjectQuery.fromParams(query.toParams()), query);
    });

    test('Unknown values of the URL are left out', () {
      final parsed = ObjectQuery.fromParams(const {
        'type': 'image,spreadsheet',
        'date': 'yesterday',
        'sort': 'color',
        'order': 'desc',
      });
      expect(
        parsed,
        const ObjectQuery(
          filter: ObjectFilter(types: {ObjectTypeFilter.image}),
        ),
      );
    });

    test('A header sorts ascending, then descending, then not at all', () {
      final asc = ObjectQuery.none.nextSort(ObjectSortColumn.name);
      expect((asc.sort, asc.ascending), (ObjectSortColumn.name, true));
      final desc = asc.nextSort(ObjectSortColumn.name);
      expect((desc.sort, desc.ascending), (ObjectSortColumn.name, false));
      expect(desc.nextSort(ObjectSortColumn.name), ObjectQuery.none);
      // Another column starts ascending
      final other = desc.nextSort(ObjectSortColumn.size);
      expect((other.sort, other.ascending), (ObjectSortColumn.size, true));
    });

    test('Search and filter keep the rest', () {
      expect(query.withSearch('').toParams().containsKey('search'), isFalse);
      expect(query.withSearch('').sort, ObjectSortColumn.size);
      expect(query.withFilter(ObjectFilter.none).search, 'foto');
    });
  });

  group('ObjectFilter', () {
    test('activeCount counts every checked option', () {
      const filter = ObjectFilter(
        types: {ObjectTypeFilter.image},
        dates: {ObjectDateFilter.last7Days, ObjectDateFilter.older},
      );
      expect(filter.activeCount, 3);
      expect(filter.isActive, isTrue);
      expect(filter.copyWith(types: {}).activeCount, 2);
    });
  });
}
