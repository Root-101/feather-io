@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../../../support/test_app.dart';

/// A GET keeps the row of its object in memory: every write must drop it, or
/// the next GET answers the old ETag or headers.
void main() {
  final server = TestApp(name: 'object_meta_cache');
  const bucket = 'cache-bucket';

  setUpAll(server.start);
  tearDownAll(server.stop);

  Future<http.Response> get(String key) =>
      server.client.get(server.url('/$bucket/$key'), headers: server.auth());

  String etagOf(String content) => '"${md5.convert(utf8.encode(content))}"';

  /// Uploads [content] and reads it, so its row is in memory.
  Future<void> putAndRead(
    String key,
    String content, {
    Map<String, String> headers = const {},
  }) async {
    await server.putObject(bucket, key, content, headers: headers);
    final response = await get(key);
    expect(response.statusCode, 200);
    expect(response.headers['etag'], etagOf(content));
  }

  group('The rows a GET keeps in memory', () {
    test('Should answer the same from memory', () async {
      await putAndRead('same.txt', 'abc', headers: {'x-amz-meta-a': '1'});
      final again = await get('same.txt');
      expect(again.headers['etag'], etagOf('abc'));
      expect(again.headers['x-amz-meta-a'], '1');
      expect(again.body, 'abc');
    });

    test('Should see an overwrite of the same size', () async {
      await putAndRead('over.txt', 'aaa', headers: {'x-amz-meta-v': '1'});
      await server.putObject(
        bucket,
        'over.txt',
        'bbb',
        headers: {'x-amz-meta-v': '2'},
      );

      final response = await get('over.txt');
      expect(response.body, 'bbb');
      expect(response.headers['etag'], etagOf('bbb'));
      expect(response.headers['x-amz-meta-v'], '2');
    });

    test(
      'Should see new headers of a file that did not change (REPLACE)',
      () async {
        await putAndRead(
          'meta.txt',
          'abc',
          headers: {'content-type': 'text/plain', 'x-amz-meta-v': '1'},
        );
        final copy = await server.client.put(
          server.url('/$bucket/meta.txt'),
          headers: {
            ...server.auth(),
            'x-amz-copy-source': '/$bucket/meta.txt',
            'x-amz-metadata-directive': 'REPLACE',
            'content-type': 'text/x-new',
            'x-amz-meta-v': '2',
          },
        );
        expect(copy.statusCode, 200, reason: copy.body);

        final response = await get('meta.txt');
        expect(response.headers['content-type'], 'text/x-new');
        expect(response.headers['x-amz-meta-v'], '2');
        expect(response.headers['etag'], etagOf('abc'));
      },
    );

    test('Should see a copy over it', () async {
      await putAndRead('target.txt', 'old');
      await server.putObject(
        bucket,
        'source.txt',
        'new',
        headers: {'x-amz-meta-from': 'source'},
      );
      final copy = await server.client.put(
        server.url('/$bucket/target.txt'),
        headers: {...server.auth(), 'x-amz-copy-source': '/$bucket/source.txt'},
      );
      expect(copy.statusCode, 200, reason: copy.body);

      final response = await get('target.txt');
      expect(response.body, 'new');
      expect(response.headers['etag'], etagOf('new'));
      expect(response.headers['x-amz-meta-from'], 'source');
    });

    test('Should forget a deleted object, and one uploaded again', () async {
      await putAndRead('gone.txt', 'abc', headers: {'x-amz-meta-v': '1'});
      final deleted = await server.client.delete(
        server.url('/$bucket/gone.txt'),
        headers: server.auth(),
      );
      expect(deleted.statusCode, 204);
      expect((await get('gone.txt')).statusCode, 404);

      await server.putObject(bucket, 'gone.txt', 'abc');
      final response = await get('gone.txt');
      expect(response.statusCode, 200);
      expect(response.headers.containsKey('x-amz-meta-v'), isFalse);
    });

    test('Should forget the objects of a deleted folder', () async {
      await putAndRead('dir/a.txt', 'abc', headers: {'x-amz-meta-v': '1'});
      final deleted = await server.client.delete(
        server.url('/_admin/bucket/$bucket/folder?prefix=dir/'),
        headers: server.auth(),
      );
      expect(deleted.statusCode, 204, reason: deleted.body);
      expect((await get('dir/a.txt')).statusCode, 404);

      await server.putObject(bucket, 'dir/a.txt', 'abc');
      expect(
        (await get('dir/a.txt')).headers.containsKey('x-amz-meta-v'),
        isFalse,
      );
    });

    test('Should forget the objects of an emptied bucket', () async {
      await putAndRead('emptied.txt', 'abc', headers: {'x-amz-meta-v': '1'});
      final emptied = await server.client.delete(
        server.url('/_admin/bucket/$bucket/objects'),
        headers: server.auth(),
      );
      expect(emptied.statusCode, 204, reason: emptied.body);
      expect((await get('emptied.txt')).statusCode, 404);

      await server.putObject(bucket, 'emptied.txt', 'abc');
      expect(
        (await get('emptied.txt')).headers.containsKey('x-amz-meta-v'),
        isFalse,
      );
    });

    test('Should compute the ETag of a file changed by hand', () async {
      await putAndRead('hand.txt', 'abc', headers: {'x-amz-meta-v': '1'});
      await File('${server.storagePath}/$bucket/hand.txt')
          .writeAsString('changed by hand');

      final response = await get('hand.txt');
      expect(response.body, 'changed by hand');
      expect(response.headers['etag'], etagOf('changed by hand'));
      // Its headers stay
      expect(response.headers['x-amz-meta-v'], '1');
      // And the reconciliation leaves the row as the GET wrote it
      await server.reconcile();
      expect(
        (await get('hand.txt')).headers['etag'],
        etagOf('changed by hand'),
      );
    });
  });
}
