import 'package:console/app_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const name = BucketSort(BucketSortColumn.name);
  const nameDesc = BucketSort(BucketSortColumn.name, ascending: false);

  group('BucketSort', () {
    test('Reads sort and order from the URL', () {
      expect(BucketSort.fromParams('name', null), name);
      expect(BucketSort.fromParams('name', 'desc'), nameDesc);
      expect(
        BucketSort.fromParams('created_at', 'asc'),
        const BucketSort(BucketSortColumn.createdAt),
      );
    });

    test('Without sort, or with an unknown one, it is the manual order', () {
      expect(BucketSort.fromParams(null, null), BucketSort.manual);
      expect(BucketSort.fromParams('color', 'desc'), BucketSort.manual);
    });

    test('The manual order leaves the URL without params', () {
      expect(BucketSort.manual.toParams(), isEmpty);
      expect(nameDesc.toParams(), {'sort': 'name', 'order': 'desc'});
      final params = nameDesc.toParams();
      expect(BucketSort.fromParams(params['sort'], params['order']), nameDesc);
    });

    test('A header click: ascending, descending, then the manual order', () {
      var sort = BucketSort.manual.next(BucketSortColumn.name);
      expect(sort, name);
      sort = sort.next(BucketSortColumn.name);
      expect(sort, nameDesc);
      sort = sort.next(BucketSortColumn.name);
      expect(sort, BucketSort.manual);
    });

    test('Clicking another column starts it ascending', () {
      expect(
        nameDesc.next(BucketSortColumn.size),
        const BucketSort(BucketSortColumn.size),
      );
    });
  });
}
