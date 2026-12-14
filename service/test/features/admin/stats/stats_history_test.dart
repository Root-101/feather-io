@TestOn('vm')
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:service/feather.dart';
import 'package:test/test.dart';

import '../../../support/test_app.dart';

void main() {
  final server = TestApp(name: 'stats_history');
  late StatsService stats;
  late StatsTableRepo repo;

  // The clock of the statistics: the tests move it instead of waiting
  var clock = DateTime.utc(2026, 12, 1, 10, 22, 30);

  setUpAll(() async {
    await server.start();
    stats = di.find<StatsService>()..now = () => clock;
    repo = di.find<StatsTableRepo>();
    // The login of start() was counted with the real clock, not with this one
    await stats.flush();
    await repo.deleteByBucket('');
  });
  tearDownAll(server.stop);

  String admin(String path) => '/${env.adminPrefix}$path';

  Future<http.Response> get(String query, {bool auth = true}) =>
      server.client.get(
        server.url(admin('/stats/history$query')),
        headers: auth ? server.auth() : {},
      );

  Future<Map<String, dynamic>> history(String query) async {
    final response = await get(query);
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  int seconds(DateTime date) => date.millisecondsSinceEpoch ~/ 1000;

  /// The rows of [bucket] in the table, at [resolution].
  Future<List<StatsTableData>> rows(
    String bucket,
    StatsResolution resolution,
  ) => repo.find(bucket: bucket, resolution: resolution, from: 0);

  group('Admin API - Stats (history)', () {
    test('Should answer 401 without a token', () async {
      expect((await get('', auth: false)).statusCode, 401);
    });

    test('Should answer 400 for a range it does not know', () async {
      final response = await get('?range=1y');
      expect(response.statusCode, 400);
      final body = jsonDecode(response.body);
      expect(body['code'], 'stats.invalidRange');
      expect(body['detail'], contains('1h, 24h, 7d, 30d'));
    });

    test('Should answer 404 for a bucket that does not exist', () async {
      final response = await get('?bucket=not-a-bucket');
      expect(response.statusCode, 404);
      expect(jsonDecode(response.body)['code'], 'NoSuchBucket');
    });

    test(
      'Should answer every period of each range, the last one in progress',
      () async {
        const expected = {
          '1h': (60, 60),
          '24h': (96, 900),
          '7d': (168, 3600),
          '30d': (120, 21600),
        };
        for (final MapEntry(key: range, value: (points, step))
            in expected.entries) {
          final body = await history('?range=$range');
          expect(body['range'], range);
          expect(body['step_seconds'], step);
          final starts = [
            for (final point in body['points'] as List)
              seconds(DateTime.parse(point['start'] as String)),
          ];
          expect(starts, hasLength(points), reason: range);
          // Aligned to the step, one after another, up to now
          expect(starts.last, seconds(clock) - seconds(clock) % step);
          expect(starts.first, starts.last - (points - 1) * step);
        }
        // 24 hours by default
        expect((await history(''))['range'], '24h');
      },
    );

    test('Should count what is not saved yet in the period in progress', () async {
      await server.putObject('history-live', 'a.txt', 'x' * 300);
      await server.putObject('history-live', 'b.txt', 'y' * 200);
      await server.client.get(
        server.url('/history-live/a.txt'),
        headers: server.auth(),
      );
      await server.client.delete(
        server.url('/history-live/b.txt'),
        headers: server.auth(),
      );
      // A 404: an error
      await server.client.get(
        server.url('/history-live/missing.txt'),
        headers: server.auth(),
      );

      expect(await rows('history-live', StatsResolution.minute), isEmpty);
      final body = await history('?range=1h&bucket=history-live');
      expect(body['bucket'], 'history-live');
      const counted = {
        'uploads': 2,
        'bytes_in': 500,
        'downloads': 1,
        'bytes_out': 300,
        'deletes': 1,
        // The bucket created and found again (a 409), 2 uploads, the download,
        // the delete and the 404
        'requests': 7,
        'errors': 2,
      };
      expect(body['totals'], counted);
      final last = (body['points'] as List).last as Map<String, dynamic>;
      expect(last, {'start': '2026-12-01T10:22:00.000Z', ...counted});
    });

    test(
      'Should save the counters to the minute and the hour, and add to them',
      () async {
        await server.putObject('history-saved', 'a.txt', 'x' * 100);
        await stats.flush();
        var minutes = await rows('history-saved', StatsResolution.minute);
        expect(minutes, hasLength(1));
        expect(
          minutes.single.periodStart,
          seconds(DateTime.utc(2026, 12, 1, 10, 22)),
        );
        expect(minutes.single.uploads, 1);
        expect(minutes.single.bytesIn, 100);

        // The same minute again: added to its row
        await server.putObject('history-saved', 'b.txt', 'x' * 50);
        // And another minute of the same hour
        clock = clock.add(const Duration(minutes: 2));
        await server.putObject('history-saved', 'c.txt', 'x' * 7);
        await stats.flush();

        minutes = await rows('history-saved', StatsResolution.minute);
        expect([for (final row in minutes) row.bytesIn], [150, 7]);
        final hours = await rows('history-saved', StatsResolution.hour);
        expect(hours, hasLength(1));
        expect(
          hours.single.periodStart,
          seconds(DateTime.utc(2026, 12, 1, 10)),
        );
        expect(hours.single.uploads, 3);
        expect(hours.single.bytesIn, 157);

        // Read back, by minute and by hour
        for (final range in ['1h', '24h', '7d', '30d']) {
          final body = await history('?range=$range&bucket=history-saved');
          expect(body['totals']['bytes_in'], 157, reason: range);
          expect(body['totals']['uploads'], 3, reason: range);
        }
        // The total has a row of its own, with the other buckets too
        final total = (await rows(
          '',
          StatsResolution.hour,
        )).firstWhere((row) => row.periodStart == hours.single.periodStart);
        expect(total.bytesIn, greaterThanOrEqualTo(157));
      },
    );

    test('Should write nothing for a period without activity', () async {
      await stats.flush();
      final before = (await rows('', StatsResolution.minute)).length;
      clock = clock.add(const Duration(minutes: 10));
      await stats.flush();
      expect(await rows('', StatsResolution.minute), hasLength(before));
    });

    test('Should leave what is older than the range out of it', () async {
      await server.putObject('history-old', 'a.txt', 'x' * 10);
      await stats.flush();
      expect(
        (await history('?range=1h&bucket=history-old'))['totals']['bytes_in'],
        10,
      );
      clock = clock.add(const Duration(hours: 2));
      expect(
        (await history('?range=1h&bucket=history-old'))['totals']['bytes_in'],
        0,
      );
      expect(
        (await history('?range=24h&bucket=history-old'))['totals']['bytes_in'],
        10,
      );
    });

    test(
      'Should delete the minutes after a day and the hours after a month',
      () async {
        await server.putObject('history-kept', 'a.txt', 'x');
        await stats.flush();
        expect(await stats.deleteOld(), 0);

        clock = clock.add(
          StatsService.minutesKept + const Duration(minutes: 2),
        );
        expect(await stats.deleteOld(), greaterThan(0));
        expect(await rows('history-kept', StatsResolution.minute), isEmpty);
        expect(await rows('history-kept', StatsResolution.hour), hasLength(1));

        clock = clock.add(StatsService.hoursKept);
        await stats.deleteOld();
        expect(await rows('history-kept', StatsResolution.hour), isEmpty);
        expect(await rows('', StatsResolution.hour), isEmpty);
      },
    );

    test(
      'Should delete the rows of a deleted bucket, and count it in the total',
      () async {
        await server.putObject('history-gone', 'a.txt', 'x');
        await stats.flush();
        expect(await rows('history-gone', StatsResolution.hour), isNotEmpty);

        await server.client.delete(
          server.url('/history-gone/a.txt'),
          headers: server.auth(),
        );
        final deleted = await server.client.delete(
          server.url('/history-gone'),
          headers: server.auth(),
        );
        expect(deleted.statusCode, 204);
        await stats.flush();
        expect(await rows('history-gone', StatsResolution.minute), isEmpty);
        expect(await rows('history-gone', StatsResolution.hour), isEmpty);
        expect((await get('?bucket=history-gone')).statusCode, 404);

        // A new bucket with its name starts from zero
        await server.createBucket('history-gone');
        final body = await history('?range=1h&bucket=history-gone');
        expect(body['totals']['uploads'], 0);
        expect(body['totals']['requests'], 1);
      },
    );

    test('Should not keep rows for names that never were a bucket', () async {
      await server.client.get(
        server.url('/history-ghost/a.txt'),
        headers: server.auth(),
      );
      await stats.flush();
      expect(await rows('history-ghost', StatsResolution.minute), isEmpty);
    });
  });

  group('Admin API - Stats (storage)', () {
    test('Should answer what every bucket holds, the biggest first', () async {
      await server.putObject('storage-small', 'a.txt', 'x' * 10);
      await server.putObject('storage-big', 'a.txt', 'x' * 5000);
      await server.putObject('storage-big', 'folder/b.txt', 'x' * 5000);
      // A folder is not an object
      await server.client.put(
        server.url('/storage-big/empty/'),
        headers: server.auth(),
      );

      final storage = (await history(''))['storage'] as Map<String, dynamic>;
      final largest = (storage['largest'] as List).cast<Map<String, dynamic>>();
      expect(largest, hasLength(lessThanOrEqualTo(5)));
      expect(largest.first, {
        'name': 'storage-big',
        'objects': 2,
        'size_bytes': 10000,
      });
      expect(storage['buckets'], greaterThanOrEqualTo(2));
      expect(storage['size_bytes'], greaterThanOrEqualTo(10010));
      expect(storage['objects'], greaterThanOrEqualTo(3));
    });

    test(
      'Should answer what one bucket holds, with its pending uploads',
      () async {
        await server.putObject('storage-one', 'a.txt', 'x' * 42);
        final created = await server.client.post(
          server.url('/storage-one/big.bin?uploads'),
          headers: server.auth(json: true),
        );
        expect(created.statusCode, 200, reason: created.body);

        final one = (await history('?bucket=storage-one'))['storage'];
        expect(one, {
          'objects': 1,
          'size_bytes': 42,
          'buckets': 1,
          'largest': [],
          'pending_uploads': 1,
        });
        final all = (await history(''))['storage'] as Map<String, dynamic>;
        expect(all['pending_uploads'], greaterThanOrEqualTo(1));
      },
    );
  });
}
