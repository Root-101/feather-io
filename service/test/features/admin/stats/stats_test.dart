@TestOn('vm')
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:service/feather.dart';
import 'package:test/test.dart';

import '../../../support/test_app.dart';

void main() {
  final server = TestApp(name: 'stats');
  late StatsService stats;

  // The clock of the statistics: the tests move it instead of waiting
  var clock = DateTime.utc(2026, 12, 1, 10, 0, 1);

  setUpAll(() async {
    await server.start();
    stats = di.find<StatsService>()..now = () => clock;
  });
  tearDownAll(server.stop);

  String admin(String path) => '/${env.adminPrefix}$path';

  Future<Map<String, dynamic>> now({String? bucket}) async {
    final response = await server.client.get(
      server.url(admin('/stats${bucket == null ? '' : '?bucket=$bucket'}')),
      headers: server.auth(),
    );
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// The changes of [bucket] in the recent activity, newest first.
  Future<List<Map<String, dynamic>>> activity(String bucket) async =>
      ((await now(bucket: bucket))['activity'] as List)
          .cast<Map<String, dynamic>>();

  int sum(Object? series) =>
      (series as List).cast<int>().fold(0, (a, b) => a + b);

  /// The next slot: what happened so far becomes a whole one.
  void tick() => clock = clock.add(const Duration(seconds: 2));

  group('Admin API - Stats (now)', () {
    test('Should answer 401 without a token', () async {
      final response = await server.client.get(server.url(admin('/stats')));
      expect(response.statusCode, 401);
    });

    test('Should answer 400 for a bucket name that is not valid', () async {
      final response = await server.client.get(
        server.url(admin('/stats?bucket=NOT_VALID')),
        headers: server.auth(json: true),
      );
      expect(response.statusCode, 400);
      expect(jsonDecode(response.body)['code'], 'InvalidBucketName');
    });

    test('Should describe the service and the slots', () async {
      final body = await now();
      expect(body['bucket'], isNull);
      expect(body['slot_seconds'], StatsService.slotSeconds);
      expect(body['bytes_in'], hasLength(StatsService.slots));
      expect(body['bytes_out'], hasLength(StatsService.slots));
      expect(body['requests'], hasLength(StatsService.slots));
      expect(body['uploads_in_progress'], 0);
      expect(body['downloads_in_progress'], 0);
      final service = body['service'] as Map<String, dynamic>;
      expect(service['version'], FeatherIO.version);
      expect(service['memory_bytes'], greaterThan(0));
      expect(service['uptime_seconds'], greaterThanOrEqualTo(0));
      expect(DateTime.parse(service['started_at'] as String).isUtc, isTrue);
    });

    test('Should not count itself nor the health check', () async {
      tick();
      final before = sum((await now())['requests']);
      await now();
      await server.client.get(server.url(admin('/health')));
      tick();
      expect(sum((await now())['requests']), before);
    });

    test(
      'Should count the bytes and the requests of an upload and a download',
      () async {
        await server.putObject('stats-live', 'a.txt', 'x' * 1000);
        final download = await server.client.get(
          server.url('/stats-live/a.txt'),
          headers: server.auth(),
        );
        expect(download.body, hasLength(1000));
        // Its headers survive the counting of the body
        expect(download.headers['content-length'], '1000');
        expect(download.headers['content-type'], 'text/plain');
        expect(download.headers['etag'], isNotNull);
        tick();

        final body = await now(bucket: 'stats-live');
        expect(body['bucket'], 'stats-live');
        expect(sum(body['bytes_in']), 1000);
        expect(sum(body['bytes_out']), 1000);
        // Create the bucket, the upload and the download
        expect(sum(body['requests']), 3);
        expect(body['uploads_in_progress'], 0);
        expect(body['downloads_in_progress'], 0);

        // The total has them too
        final total = await now();
        expect(sum(total['bytes_in']), greaterThanOrEqualTo(1000));
        expect(sum(total['bytes_out']), greaterThanOrEqualTo(1000));
      },
    );

    test('Should not count the bytes of a HEAD', () async {
      await server.putObject('stats-head', 'a.txt', 'abcdef');
      final head = await server.client.head(
        server.url('/stats-head/a.txt'),
        headers: server.auth(),
      );
      expect(head.statusCode, 200);
      tick();
      expect(sum((await now(bucket: 'stats-head'))['bytes_out']), 0);
    });

    test('Should leave no download in progress after a 304', () async {
      await server.putObject('stats-304', 'big.bin', 'y' * 200000);
      final url = server.url('/stats-304/big.bin');
      final etag = (await server.client.head(
        url,
        headers: server.auth(),
      )).headers['etag']!;
      final response = await server.client.get(
        url,
        headers: {...server.auth(), 'if-none-match': etag},
      );
      expect(response.statusCode, 304);
      await pumpEventQueue();
      tick();
      final body = await now(bucket: 'stats-304');
      expect(body['downloads_in_progress'], 0);
      expect(sum(body['bytes_out']), 0);
    });

    test('Should show a download in progress until its body ends', () async {
      await server.putObject('stats-progress', 'big.bin', 'y' * 200000);
      final response = await server.client.send(
        http.Request('GET', server.url('/stats-progress/big.bin'))
          ..headers.addAll(server.auth()),
      );
      // Listening starts it; nothing else is read yet
      final subscription = response.stream.listen(null)..pause();
      await pumpEventQueue();
      expect((await now(bucket: 'stats-progress'))['downloads_in_progress'], 1);
      expect((await now())['downloads_in_progress'], 1);

      // The client leaves halfway
      await subscription.cancel();
      await pumpEventQueue();
      expect((await now(bucket: 'stats-progress'))['downloads_in_progress'], 0);
    });

    test(
      'Should count a multipart upload as one in progress between its parts',
      () async {
        await server.createBucket('stats-parts');
        Future<String> start(String key) async {
          final created = await server.client.post(
            server.url('/stats-parts/$key?uploads'),
            headers: server.auth(json: true),
          );
          return jsonDecode(created.body)['upload_id'] as String;
        }

        Future<http.Response> part(String key, String uploadId, int number) =>
            server.client.put(
              server.url(
                '/stats-parts/$key?partNumber=$number&uploadId=$uploadId',
              ),
              headers: server.auth(),
              body: utf8.encode('part $number'),
            );
        Future<int> inProgress({String? bucket = 'stats-parts'}) async =>
            (await now(bucket: bucket))['uploads_in_progress'] as int;

        // Started, with no part yet: nothing is arriving
        final first = await start('a.bin');
        expect(await inProgress(), 0);

        // Between two parts nothing is on the wire, and it is still one upload
        final one = await part('a.bin', first, 1);
        expect(await inProgress(), 1);
        await part('a.bin', first, 2);
        expect(await inProgress(), 1);
        expect(await inProgress(bucket: null), greaterThanOrEqualTo(1));

        // Another upload at the same time is another one
        final second = await start('b.bin');
        await part('b.bin', second, 1);
        expect(await inProgress(), 2);

        // Aborted: one less
        final aborted = await server.client.delete(
          server.url('/stats-parts/b.bin?uploadId=$second'),
          headers: server.auth(),
        );
        expect(aborted.statusCode, 204);
        expect(await inProgress(), 1);

        // Completed: none
        final completed = await server.client.post(
          server.url('/stats-parts/a.bin?uploadId=$first'),
          headers: {
            ...server.auth(json: true),
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'parts': [
              {'part_number': 1, 'etag': one.headers['etag']},
            ],
          }),
        );
        expect(completed.statusCode, 200, reason: completed.body);
        expect(await inProgress(), 0);
      },
    );

    test(
      'Should stop counting a multipart upload whose parts stopped coming',
      () async {
        await server.createBucket('stats-idle');
        final created = await server.client.post(
          server.url('/stats-idle/a.bin?uploads'),
          headers: server.auth(json: true),
        );
        final uploadId = jsonDecode(created.body)['upload_id'] as String;
        await server.client.put(
          server.url('/stats-idle/a.bin?partNumber=1&uploadId=$uploadId'),
          headers: server.auth(),
          body: utf8.encode('part'),
        );
        expect((await now(bucket: 'stats-idle'))['uploads_in_progress'], 1);

        // Abandoned: neither completed nor aborted
        clock = clock.add(
          StatsService.multipartIdle + const Duration(seconds: 1),
        );
        expect((await now(bucket: 'stats-idle'))['uploads_in_progress'], 0);
      },
    );

    test('Should keep the slots of the last 5 minutes only', () async {
      await server.putObject('stats-old', 'a.txt', 'abc');
      tick();
      expect(sum((await now(bucket: 'stats-old'))['bytes_in']), 3);

      clock = clock.add(const Duration(minutes: 5, seconds: 2));
      expect(sum((await now(bucket: 'stats-old'))['bytes_in']), 0);
    });

    test(
      'Should count a bucket that does not exist in the total only',
      () async {
        for (final name in ['ghost-one', 'ghost-two']) {
          final response = await server.client.get(
            server.url('/$name/a.txt'),
            headers: server.auth(),
          );
          expect(response.statusCode, 404);
        }
        tick();
        expect(sum((await now(bucket: 'ghost-one'))['requests']), 0);
        expect(sum((await now())['requests']), greaterThanOrEqualTo(2));
      },
    );
  });

  group('Admin API - Stats (recent activity)', () {
    test('Should list an upload with its key, size and who did it', () async {
      await server.putObject('stats-activity', 'docs/a.txt', 'hello');
      final entries = await activity('stats-activity');
      expect(entries.first, {
        'at': clock.toJsonDate(),
        'operation': 'upload',
        'bucket': 'stats-activity',
        'key': 'docs/a.txt',
        'size_bytes': 5,
        'objects': null,
        'actor': 'console',
        'actor_name': null,
      });
      // Creating the bucket came before
      expect(entries.last['operation'], 'bucket_created');
    });

    test('Should name the root key of an S3 client', () async {
      await server.createBucket('stats-root');
      final response = await server.client.put(
        server.url('/stats-root/signed.txt'),
        headers: server.sigV4('PUT', '/stats-root/signed.txt'),
        body: utf8.encode('signed'),
      );
      expect(response.statusCode, 200, reason: response.body);
      final entry = (await activity('stats-root')).first;
      expect(entry['actor'], 'root_key');
      expect(entry['size_bytes'], 6);
    });

    test('Should name the access key that signed', () async {
      await server.createBucket('stats-key');
      final created = await server.client.post(
        server.url(admin('/access-keys')),
        headers: {...server.auth(), 'content-type': 'application/json'},
        body: jsonEncode({
          'name': 'Backups NAS',
          'buckets': [
            {'bucket': 'stats-key', 'access': 'readWrite'},
          ],
        }),
      );
      expect(created.statusCode, 201, reason: created.body);
      final key = jsonDecode(created.body) as Map<String, dynamic>;

      final response = await server.client.put(
        server.url('/stats-key/nas.txt'),
        headers: server.sigV4(
          'PUT',
          '/stats-key/nas.txt',
          access: key['access_key_id'] as String,
          secret: key['secret_access_key'] as String,
        ),
        body: utf8.encode('nas'),
      );
      expect(response.statusCode, 200, reason: response.body);
      final entry = (await activity('stats-key')).first;
      expect(entry['actor'], 'access_key');
      expect(entry['actor_name'], 'Backups NAS');
    });

    test('Should name an anonymous upload', () async {
      await server.createBucket('stats-anon');
      final rule = await server.client.post(
        server.url(admin('/bucket/stats-anon/anonymous-access')),
        headers: {...server.auth(), 'content-type': 'application/json'},
        body: jsonEncode({'prefix': 'inbox/', 'access': 'writeOnly'}),
      );
      expect(rule.statusCode, 200, reason: rule.body);

      final response = await server.client.put(
        server.url('/stats-anon/inbox/a.txt'),
        body: utf8.encode('anon'),
      );
      expect(response.statusCode, 200, reason: response.body);
      expect((await activity('stats-anon')).first['actor'], 'anonymous');
    });

    test('Should list a copy with the size of the object', () async {
      await server.putObject('stats-copy', 'a.txt', 'twelve bytes');
      final response = await server.client.put(
        server.url('/stats-copy/b.txt'),
        headers: {...server.auth(), 'x-amz-copy-source': '/stats-copy/a.txt'},
      );
      expect(response.statusCode, 200, reason: response.body);
      final entry = (await activity('stats-copy')).first;
      expect(entry['operation'], 'copy');
      expect(entry['key'], 'b.txt');
      expect(entry['size_bytes'], 12);
    });

    test('Should list a multipart upload once, when it is completed', () async {
      await server.createBucket('stats-multipart');
      final created = await server.client.post(
        server.url('/stats-multipart/big.bin?uploads'),
        headers: server.auth(json: true),
      );
      final uploadId = jsonDecode(created.body)['upload_id'] as String;
      final part = await server.client.put(
        server.url('/stats-multipart/big.bin?partNumber=1&uploadId=$uploadId'),
        headers: server.auth(),
        body: utf8.encode('one part'),
      );
      expect(part.statusCode, 200, reason: part.body);
      // The bucket only so far: neither the start nor the part are a change
      expect(await activity('stats-multipart'), hasLength(1));

      final completed = await server.client.post(
        server.url('/stats-multipart/big.bin?uploadId=$uploadId'),
        headers: {
          ...server.auth(json: true),
          'content-type': 'application/json',
        },
        body: jsonEncode({
          'parts': [
            {'part_number': 1, 'etag': part.headers['etag']},
          ],
        }),
      );
      expect(completed.statusCode, 200, reason: completed.body);
      final entries = await activity('stats-multipart');
      expect(entries, hasLength(2));
      expect(entries.first['operation'], 'upload');
      expect(entries.first['key'], 'big.bin');
      expect(entries.first['size_bytes'], 8);
    });

    test('Should list a delete, but not the delete of nothing', () async {
      await server.putObject('stats-delete', 'a.txt', 'a');
      final before = (await activity('stats-delete')).length;

      final missing = await server.client.delete(
        server.url('/stats-delete/missing.txt'),
        headers: server.auth(),
      );
      expect(missing.statusCode, 204);
      expect(await activity('stats-delete'), hasLength(before));

      final deleted = await server.client.delete(
        server.url('/stats-delete/a.txt'),
        headers: server.auth(),
      );
      expect(deleted.statusCode, 204);
      final entry = (await activity('stats-delete')).first;
      expect(entry['operation'], 'delete');
      expect(entry['key'], 'a.txt');
      expect(entry['objects'], 1);
    });

    test('Should list a multi-delete as one entry with its objects', () async {
      for (final key in ['a.txt', 'b.txt', 'c.txt']) {
        await server.putObject('stats-multi', key, key);
      }
      final response = await server.client.post(
        server.url('/stats-multi?delete'),
        headers: {
          ...server.auth(json: true),
          'content-type': 'application/json',
        },
        body: jsonEncode({
          'objects': [
            {'key': 'a.txt'},
            {'key': 'b.txt'},
            {'key': 'not-there.txt'},
          ],
        }),
      );
      expect(response.statusCode, 200, reason: response.body);
      final entry = (await activity('stats-multi')).first;
      expect(entry['operation'], 'delete');
      expect(entry['key'], isNull);
      expect(entry['objects'], 2);
    });

    test(
      'Should list a deleted folder and an emptied bucket with their objects',
      () async {
        for (final key in ['photos/a.jpg', 'photos/2026/b.jpg', 'c.txt']) {
          await server.putObject('stats-folder', key, key);
        }
        final folder = await server.client.delete(
          server.url(admin('/bucket/stats-folder/folder?prefix=photos/')),
          headers: server.auth(),
        );
        expect(folder.statusCode, 204, reason: folder.body);
        var entry = (await activity('stats-folder')).first;
        expect(entry['operation'], 'delete_folder');
        expect(entry['key'], 'photos/');
        expect(entry['objects'], 2);

        final emptied = await server.client.delete(
          server.url(admin('/bucket/stats-folder/objects')),
          headers: server.auth(),
        );
        expect(emptied.statusCode, 204, reason: emptied.body);
        entry = (await activity('stats-folder')).first;
        expect(entry['operation'], 'bucket_emptied');
        expect(entry['objects'], 1);
      },
    );

    test(
      'Should keep a deleted bucket in the activity of every bucket',
      () async {
        await server.createBucket('stats-gone');
        final response = await server.client.delete(
          server.url('/stats-gone'),
          headers: server.auth(),
        );
        expect(response.statusCode, 204);
        final entry = ((await now())['activity'] as List).first as Map;
        expect(entry['operation'], 'bucket_deleted');
        expect(entry['bucket'], 'stats-gone');
      },
    );

    test('Should not list reads nor failed requests', () async {
      await server.putObject('stats-reads', 'a.txt', 'a');
      final before = await activity('stats-reads');
      await server.client.get(
        server.url('/stats-reads/a.txt'),
        headers: server.auth(),
      );
      await server.client.get(
        server.url('/stats-reads'),
        headers: server.auth(),
      );
      // Without a token: 401
      await server.client.put(
        server.url('/stats-reads/b.txt'),
        body: utf8.encode('b'),
      );
      expect(await activity('stats-reads'), before);
    });

    test('Should answer the last 20 of the 100 kept', () async {
      await server.createBucket('stats-many');
      for (var i = 0; i < StatsService.activityKept + 5; i++) {
        stats.changed(
          ActivityEntry(
            at: clock,
            operation: ActivityOperation.upload,
            bucket: 'stats-many',
            key: 'file-$i.txt',
            size: i,
            actor: ActivityActor.console,
          ),
        );
      }
      final entries = await activity('stats-many');
      expect(entries, hasLength(StatsService.activityShown));
      expect(entries.first['key'], 'file-${StatsService.activityKept + 4}.txt');
    });
  });
}
