@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import '../../../support/test_app.dart';

/// Listings read the `object_meta` table, not the volume.
void main() {
  final server = TestApp(name: 'list_objects_index');

  setUpAll(server.start);
  tearDownAll(server.stop);

  /// Writes [keys] straight into the volume, as someone copying files would.
  Future<void> writeByHand(String bucket, Iterable<String> keys) async {
    for (final key in keys) {
      final file = File('${server.storagePath}/$bucket/$key');
      await file.create(recursive: true);
      await file.writeAsString(key);
    }
  }

  Future<Map<String, dynamic>> list(
    String bucket, [
    Map<String, String> query = const {},
  ]) async {
    final response = await server.client.get(
      server.url('/$bucket').replace(queryParameters: query),
      headers: server.auth(json: true),
    );
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Every entry (keys and common prefixes) of a listing, page by page.
  Future<List<String>> walk(String bucket, Map<String, String> query) async {
    final entries = <String>[];
    String? token;
    do {
      final page = await list(bucket, {
        ...query,
        'list-type': '2',
        'continuation-token': ?token,
      });
      // The JSON gives keys and groups apart; a page holds them in one order
      entries.addAll(
        [
          ...(page['contents'] as List).map((e) => e['key'] as String),
          ...(page['common_prefixes'] as List).cast<String>(),
        ]..sort(),
      );
      token = page['next_continuation_token'] as String?;
      expect(page['is_truncated'], token != null);
    } while (token != null);
    return entries;
  }

  List<String> keysOf(Map<String, dynamic> page) => [
    for (final object in page['contents'] as List) object['key'] as String,
  ];

  group('S3Controller - LIST Objects from the table', () {
    test('Should list a file copied by hand only once reconciled', () async {
      await server.putObject('idx-added', 'a.txt', 'abc');
      await writeByHand('idx-added', ['b.txt']);
      expect(keysOf(await list('idx-added')), ['a.txt']);

      await server.reconcile();
      final page = await list('idx-added');
      expect(keysOf(page), ['a.txt', 'b.txt']);
      // Its ETag is computed when the page that shows it is listed
      final b = (page['contents'] as List).last;
      expect(b['etag'], md5.convert(utf8.encode('b.txt')).toString());
      expect(b['size_bytes'], 5);
    });

    test('Should list a file deleted by hand until reconciled', () async {
      await server.putObject('idx-removed', 'a.txt', 'abc');
      await server.putObject('idx-removed', 'b.txt', 'de');
      await File('${server.storagePath}/idx-removed/b.txt').delete();
      expect(keysOf(await list('idx-removed')), ['a.txt', 'b.txt']);

      await server.reconcile();
      expect(keysOf(await list('idx-removed')), ['a.txt']);
    });

    test(
      'Should stop listing a file deleted by hand once it is asked for',
      () async {
        await server.putObject('idx-asked', 'a.txt', 'abc');
        await server.putObject('idx-asked', 'b.txt', 'de');
        await File('${server.storagePath}/idx-asked/b.txt').delete();

        final response = await server.client.get(
          server.url('/idx-asked/b.txt'),
          headers: server.auth(),
        );
        expect(response.statusCode, 404);
        expect(keysOf(await list('idx-asked')), ['a.txt']);
      },
    );

    test('Should page over keys and groups that span many pages', () async {
      const bucket = 'idx-pages';
      await server.createBucket(bucket);
      String two(int n) => '$n'.padLeft(2, '0');
      await writeByHand(bucket, [
        for (var f = 0; f < 30; f++)
          for (var i = 0; i < 40; i++) 'folder-${two(f)}/file-${two(i)}.txt',
        for (var i = 0; i < 50; i++) 'root-${two(i)}.txt',
      ]);
      await server.reconcile();

      // One level: 30 groups and 50 keys, each once and in order, with pages
      // that end in the middle of the groups
      final level = await walk(bucket, {'delimiter': '/', 'max-keys': '7'});
      expect(level, [
        for (var f = 0; f < 30; f++) 'folder-${two(f)}/',
        for (var i = 0; i < 50; i++) 'root-${two(i)}.txt',
      ]);
      expect(
        (await list(bucket, {'delimiter': '/', 'max-keys': '7'}))['total_keys'],
        80,
      );

      // Every key
      final all = await walk(bucket, {'max-keys': '100'});
      expect(all, hasLength(1250));
      expect(all, [...all]..sort());
      expect((await list(bucket))['total_keys'], 1250);

      // Inside a folder
      final folder = await walk(bucket, {
        'prefix': 'folder-07/',
        'delimiter': '/',
        'max-keys': '15',
      });
      expect(folder, [
        for (var i = 0; i < 40; i++) 'folder-07/file-${two(i)}.txt',
      ]);
    });

    test('Should take % and _ of a prefix literally', () async {
      const bucket = 'idx-wildcards';
      await server.createBucket(bucket);
      await writeByHand(bucket, ['a_1.txt', 'ab1.txt', 'a%2.txt', 'abc.txt']);
      await server.reconcile();

      expect(keysOf(await list(bucket, {'prefix': 'a_'})), ['a_1.txt']);
      expect(keysOf(await list(bucket, {'prefix': 'a%'})), ['a%2.txt']);
      expect((await list(bucket, {'prefix': 'a_'}))['total_keys'], 1);
    });

    test('Should sort the keys by code point, like S3', () async {
      const bucket = 'idx-order';
      await server.createBucket(bucket);
      // U+FF5E sorts before U+1F600; by UTF-16 units it would go after
      await writeByHand(bucket, ['z😀.txt', 'z～.txt', 'za.txt']);
      await server.reconcile();

      expect(keysOf(await list(bucket)), ['za.txt', 'z～.txt', 'z😀.txt']);
      expect(keysOf(await list(bucket, {'prefix': 'z😀'})), ['z😀.txt']);
      expect(
        keysOf(await list(bucket, {'list-type': '2', 'start-after': 'z～.txt'})),
        ['z😀.txt'],
      );
    });

    test('Should list a folder with a marker inside itself', () async {
      const bucket = 'idx-folders';
      await server.createBucket(bucket);
      final created = await server.client.put(
        server.url('/$bucket/empty/'),
        headers: server.auth(),
      );
      expect(created.statusCode, 200);

      final root = await list(bucket, {'delimiter': '/'});
      expect(root['common_prefixes'], ['empty/']);
      expect(keysOf(root), isEmpty);
      final inside = await list(bucket, {'prefix': 'empty/', 'delimiter': '/'});
      expect(keysOf(inside), ['empty/']);
      expect((inside['contents'] as List).single['size_bytes'], 0);
    });
  });
}
