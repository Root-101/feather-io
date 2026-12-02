import 'package:console/app_exporter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fixtures.dart';

void main() {
  group('OverviewRange', () {
    test('Reads the range of the URL, the last 24 hours by default', () {
      expect(OverviewRange.fromParam('1h'), OverviewRange.hour);
      expect(OverviewRange.fromParam('7d'), OverviewRange.week);
      expect(OverviewRange.fromParam('30d'), OverviewRange.month);
      expect(OverviewRange.fromParam(null), OverviewRange.day);
      expect(OverviewRange.fromParam('1y'), OverviewRange.day);
    });
  });

  group('ActivityEntryModel', () {
    test('Opens the folder of its object', () {
      expect(activityEntry(key: 'a.txt').folder, '');
      expect(activityEntry(key: 'photos/a.jpg').folder, 'photos/');
      expect(activityEntry(key: 'photos/2026/a.jpg').folder, 'photos/2026/');
    });

    test('Opens the parent of a deleted folder', () {
      expect(activityEntry(key: 'photos/').folder, '');
      expect(activityEntry(key: 'photos/2026/').folder, 'photos/');
    });

    test('Opens the root of the bucket without a key', () {
      expect(activityEntry(key: null).folder, '');
    });

    test('Shows a change it does not know as one it does', () {
      expect(ActivityOperation.fromJson('renamed'), ActivityOperation.upload);
      expect(ActivityActor.fromJson('robot'), ActivityActor.rootKey);
      expect(
        ActivityOperation.fromJson('delete_folder'),
        ActivityOperation.deleteFolder,
      );
    });
  });

  group('OverviewFormat.rate', () {
    setUp(() => AppIntl.current = AppLocale.en);

    test('Has three significant digits in the unit that fits', () {
      expect(OverviewFormat.rate(0), ('0', 'B/s'));
      expect(OverviewFormat.rate(512), ('512', 'B/s'));
      expect(OverviewFormat.rate(2048), ('2.00', 'KB/s'));
      expect(OverviewFormat.rate(210000), ('205', 'KB/s'));
      expect(OverviewFormat.rate(3.06 * 1024 * 1024), ('3.06', 'MB/s'));
      expect(OverviewFormat.rate(42.64 * 1024 * 1024), ('42.6', 'MB/s'));
      expect(OverviewFormat.rate(1.5 * 1024 * 1024 * 1024), ('1.50', 'GB/s'));
    });
  });

  group('OverviewFormat.axisTop', () {
    const kb = 1024;
    const mb = 1024 * 1024;
    const gb = 1024 * 1024 * 1024;

    test('Is the next round step of the unit, with round thirds', () {
      expect(OverviewFormat.axisTop(1 * mb), 1.5 * mb);
      expect(OverviewFormat.axisTop(2 * mb), 3 * mb);
      expect(OverviewFormat.axisTop(5 * mb), 6 * mb);
      expect(OverviewFormat.axisTop(7 * mb), 12 * mb);
      expect(OverviewFormat.axisTop(40 * mb), 60 * mb);
      expect(OverviewFormat.axisTop(700 * mb), 1200 * mb);
      expect(OverviewFormat.axisTop(2 * gb), 3 * gb);
      expect(OverviewFormat.axisTop(500 * kb), 600 * kb);
    });

    test('Always holds the value', () {
      for (final bytes in [1, 999, 1023, 1024, 1500000, 123456789, 5 * gb]) {
        expect(OverviewFormat.axisTop(bytes), greaterThanOrEqualTo(bytes));
      }
    });

    test('Has a top without anything to show', () {
      expect(OverviewFormat.axisTop(0), 3 * mb);
    });
  });
}
