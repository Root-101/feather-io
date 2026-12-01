@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:service/feather.dart';
import 'package:test/test.dart';

import '../../../support/test_app.dart';

void main() {
  final server = TestApp(name: 'reconcile');

  setUpAll(server.start);
  tearDownAll(server.stop);

  File onDisk(String bucket, String key) =>
      File('${server.storagePath}/$bucket/$key');

  /// The statistics of the bucket, which come from the table.
  Future<(int objects, int size)> stats(String bucket) async {
    final response = await server.client.get(
      server.url('/${env.adminPrefix}/bucket/$bucket'),
      headers: server.auth(),
    );
    expect(response.statusCode, 200);
    final body = jsonDecode(response.body);
    return (body['object_count'] as int, body['size_bytes'] as int);
  }

  Future<String?> etagOf(String bucket, String key) async {
    final response = await server.client.head(
      server.url('/$bucket/$key'),
      headers: server.auth(),
    );
    expect(response.statusCode, 200);
    return response.headers['etag'];
  }

  String md5Of(String content) => '"${md5.convert(utf8.encode(content))}"';

  group('Reconciliation of object_meta with the volume', () {
    test('Should change nothing when the volume matches the table', () async {
      await server.putObject('rec-same', 'a.txt', 'abc');
      await server.putObject('rec-same', 'docs/b.txt', 'de');

      final result = await server.reconcile();
      expect(result.added + result.updated + result.removed, 0);
      expect(result.errors, 0);
      expect(await stats('rec-same'), (2, 5));
    });

    test('Should count a file copied by hand only after it', () async {
      await server.putObject('rec-added', 'a.txt', 'abc');
      await onDisk('rec-added', 'by-hand/b.txt').create(recursive: true);
      await onDisk('rec-added', 'by-hand/b.txt').writeAsString('hello');
      expect(await stats('rec-added'), (1, 3));

      final result = await server.reconcile();
      expect(result.added, 1);
      expect(await stats('rec-added'), (2, 8));
      // Its ETag was left for the first read
      expect(await etagOf('rec-added', 'by-hand/b.txt'), md5Of('hello'));
      // And is stored then: nothing left to fix
      expect((await server.reconcile()).added, 0);
    });

    test('Should forget a file deleted by hand', () async {
      await server.putObject('rec-removed', 'a.txt', 'abc');
      await server.putObject('rec-removed', 'b.txt', 'de');
      await onDisk('rec-removed', 'b.txt').delete();
      expect(await stats('rec-removed'), (2, 5));

      final result = await server.reconcile();
      expect(result.removed, 1);
      expect(await stats('rec-removed'), (1, 3));
    });

    test('Should take the new size of a file changed by hand, and keep its headers', () async {
      await server.putObject(
        'rec-updated',
        'a.txt',
        'abc',
        headers: {'content-type': 'text/x-custom', 'x-amz-meta-owner': 'me'},
      );
      await onDisk('rec-updated', 'a.txt').writeAsString('a longer text');

      final result = await server.reconcile();
      expect(result.updated, 1);
      expect(await stats('rec-updated'), (1, 13));

      final response = await server.client.get(
        server.url('/rec-updated/a.txt'),
        headers: server.auth(),
      );
      expect(response.headers['etag'], md5Of('a longer text'));
      expect(response.headers['content-type'], 'text/x-custom');
      expect(response.headers['x-amz-meta-owner'], 'me');
    });

    test('Should not count folders, made by the service or by hand', () async {
      await server.putObject('rec-folders', 'a.txt', 'abc');
      final created = await server.client.put(
        server.url('/rec-folders/by-api/'),
        headers: server.auth(),
      );
      expect(created.statusCode, 200);
      await onDisk(
        'rec-folders',
        'by-hand/${S3Validator.folderMarker}',
      ).create(recursive: true);

      final result = await server.reconcile();
      // Only the folder made by hand had no row
      expect(result.added, 1);
      expect(await stats('rec-folders'), (1, 3));
    });

    test('Should give a bucket made by hand its objects', () async {
      await onDisk('rec-by-hand', 'a.txt').create(recursive: true);
      await onDisk('rec-by-hand', 'a.txt').writeAsString('abcd');

      await server.reconcile();
      expect(await stats('rec-by-hand'), (1, 4));
    });

    test('Should sort the buckets by the objects it found', () async {
      await server.createBucket('rec-sort-a');
      await server.createBucket('rec-sort-b');
      for (final name in ['1.txt', '2.txt', '3.txt', '4.txt', '5.txt']) {
        await onDisk('rec-sort-b', name).writeAsString('x');
      }
      await server.reconcile();

      final response = await server.client.get(
        server.url('/?sort=objects&order=desc'),
        headers: server.auth(json: true),
      );
      final names = [
        for (final bucket in jsonDecode(response.body) as List)
          if ((bucket['name'] as String).startsWith('rec-sort-'))
            bucket['name'],
      ];
      expect(names, ['rec-sort-b', 'rec-sort-a']);
    });
  });
}
