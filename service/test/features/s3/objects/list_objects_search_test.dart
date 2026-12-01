@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:service/feather.dart';
import 'package:test/test.dart';

import '../../../support/test_app.dart';

/// The console's search, filters, sort and offset of a folder, on ListObjects.
void main() {
  final server = TestApp(name: 'list_objects_search');
  const bucket = 'search-bucket';

  setUpAll(() async {
    await server.start();
    await server.putObject(bucket, 'foto_a.png', 'aaa');
    await server.putObject(bucket, 'Foto_Z.JPG', 'zzzzz');
    await server.putObject(bucket, 'b.png', 'b');
    await server.putObject(bucket, 'c.txt', 'cc');
    await server.putObject(bucket, '100%_done.txt', 'dddd');
    await server.putObject(bucket, 'big.bin', 'x' * (2 * 1024 * 1024));
    await server.putObject(bucket, 'docs/readme.md', 'readme');
    await server.putObject(bucket, 'docs/foto_inside.png', 'inside');
    await server.putObject(bucket, 'public/a.txt', 'public');
    final folder = await server.client.put(
      server.url('/$bucket/fotos/'),
      headers: server.auth(),
    );
    expect(folder.statusCode, 200);

    // An object of 40 days ago: its date is the file's
    await server.putObject(bucket, 'old.txt', 'old');
    await File('${server.storagePath}/$bucket/old.txt')
        .setLastModified(DateTime.now().subtract(const Duration(days: 40)));
    await server.reconcile();
  });
  tearDownAll(server.stop);

  Future<Map<String, dynamic>> search(Map<String, String> query) async {
    final response = await server.client.get(
      server.url('/$bucket').replace(queryParameters: query),
      headers: server.auth(json: true),
    );
    expect(response.statusCode, 200, reason: response.body);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  List<String> keysOf(Map<String, dynamic> page) => [
    for (final object in page['contents'] as List) object['key'] as String,
  ];

  group('S3Controller - LIST Objects searched by the console', () {
    test('Should search the names of the level, folders included', () async {
      final page = await search({'search': 'foto'});
      expect(page['common_prefixes'], ['fotos/']);
      // Whatever the case; and nothing from inside docs/
      expect(keysOf(page), ['Foto_Z.JPG', 'foto_a.png']);
      expect(page['total_keys'], 3);
      expect(page['is_truncated'], false);
      expect(page['delimiter'], '/');
    });

    test('Should search inside the folder of the prefix only', () async {
      expect(keysOf(await search({'search': 'readme'})), isEmpty);

      final inside = await search({'prefix': 'docs/', 'search': 'foto'});
      expect(keysOf(inside), ['docs/foto_inside.png']);
      expect(inside['common_prefixes'], isEmpty);
    });

    test(
      'Should list the whole level, folders first, with only a sort',
      () async {
        final page = await search({'sort': 'name'});
        expect(page['common_prefixes'], ['docs/', 'fotos/', 'public/']);
        expect(keysOf(page), [
          '100%_done.txt',
          'Foto_Z.JPG',
          'b.png',
          'big.bin',
          'c.txt',
          'foto_a.png',
          'old.txt',
        ]);
        expect(page['total_keys'], 10);
      },
    );

    test('Should take % and _ of the search literally', () async {
      expect(keysOf(await search({'search': '%'})), ['100%_done.txt']);
      expect(keysOf(await search({'search': '_'})), [
        '100%_done.txt',
        'Foto_Z.JPG',
        'foto_a.png',
      ]);
    });

    test('Should filter by type, without folders', () async {
      final images = await search({'type': 'image'});
      expect(keysOf(images), ['Foto_Z.JPG', 'b.png', 'foto_a.png']);
      expect(images['common_prefixes'], isEmpty);

      expect(keysOf(await search({'type': 'other'})), ['big.bin']);
      expect(keysOf(await search({'type': 'image,other', 'search': 'b'})), [
        'b.png',
        'big.bin',
      ]);
    });

    test('Should filter by size', () async {
      expect(keysOf(await search({'size': 'medium'})), ['big.bin']);
      expect(keysOf(await search({'size': 'small'})), hasLength(6));
      expect(keysOf(await search({'size': 'large'})), isEmpty);
      expect(keysOf(await search({'size': 'small,medium'})), hasLength(7));
    });

    test('Should filter by the date of the last modification', () async {
      expect(keysOf(await search({'date': 'older'})), ['old.txt']);
      final recent = keysOf(await search({'date': 'last_24_hours'}));
      expect(recent, hasLength(6));
      expect(recent, isNot(contains('old.txt')));
      expect(
        keysOf(await search({'date': 'last_30_days,older'})),
        hasLength(7),
      );
    });

    test('Should need every filter group to match', () async {
      expect(keysOf(await search({'type': 'document', 'date': 'older'})), [
        'old.txt',
      ]);
      expect(keysOf(await search({'type': 'image', 'date': 'older'})), isEmpty);
    });

    test('Should sort by size and date, both ways, folders first', () async {
      final bySize = await search({'sort': 'size', 'order': 'desc'});
      expect(bySize['common_prefixes'], hasLength(3));
      expect(keysOf(bySize).first, 'big.bin');
      expect(keysOf(bySize).last, 'b.png');

      expect(keysOf(await search({'sort': 'modified'})).first, 'old.txt');
      expect(
        keysOf(await search({'sort': 'modified', 'order': 'desc'})).last,
        'old.txt',
      );
      expect(
        keysOf(await search({'sort': 'name', 'order': 'desc'})).first,
        'old.txt',
      );
    });

    test('Should page by offset, with the total of entries', () async {
      final entries = <String>[];
      for (var offset = 0; ; offset += 4) {
        final page = await search({
          'sort': 'name',
          'max-keys': '4',
          'offset': '$offset',
        });
        expect(page['total_keys'], 10);
        expect(page['next_continuation_token'], isNull);
        entries
          ..addAll((page['common_prefixes'] as List).cast())
          ..addAll(keysOf(page));
        if (page['is_truncated'] == false) break;
        expect(page['key_count'], 4);
      }
      expect(entries, [
        'docs/',
        'fotos/',
        'public/',
        '100%_done.txt',
        'Foto_Z.JPG',
        'b.png',
        'big.bin',
        'c.txt',
        'foto_a.png',
        'old.txt',
      ]);

      final past = await search({'offset': '50'});
      expect(keysOf(past), isEmpty);
      expect(past['total_keys'], 10);
    });

    test('Should answer the S3 XML by default', () async {
      final response = await server.client.get(
        server.url('/$bucket?search=foto'),
        headers: server.auth(),
      );
      expect(response.statusCode, 200);
      expect(response.body, contains('<ListBucketResult'));
      expect(response.body, contains('<Prefix>fotos/</Prefix>'));
      expect(response.body, contains('<Key>foto_a.png</Key>'));
      expect(response.body, isNot(contains('<Key>c.txt</Key>')));
    });

    test('An unknown value is InvalidArgument (400)', () async {
      for (final query in [
        'sort=color',
        'sort=name&order=up',
        'type=image,spreadsheet',
        'size=huge',
        'date=yesterday',
        'offset=-1',
        'offset=two',
      ]) {
        final response = await server.client.get(
          server.url('/$bucket?$query'),
          headers: server.auth(json: true),
        );
        expect(response.statusCode, 400, reason: query);
        expect(jsonDecode(response.body)['code'], 'InvalidArgument');
      }
    });

    test('Should return 404 if the bucket does not exist', () async {
      final response = await server.client.get(
        server.url('/no-such-bucket?search=a'),
        headers: server.auth(json: true),
      );
      expect(response.statusCode, 404);
      expect(jsonDecode(response.body)['code'], 'NoSuchBucket');
    });

    test('Should fail without auth (401)', () async {
      final response = await server.client.get(
        server.url('/$bucket?search=foto'),
      );
      expect(response.statusCode, 401);
    });

    test('An anonymous rule only searches its own prefix', () async {
      final rule = await server.client.post(
        server.url('/${env.adminPrefix}/bucket/$bucket/anonymous-access'),
        headers: {...server.auth(), 'content-type': 'application/json'},
        body: jsonEncode({'prefix': 'public/', 'access': 'readOnly'}),
      );
      expect(rule.statusCode, anyOf(200, 201), reason: rule.body);

      final inside = await server.client.get(
        server.url('/$bucket?prefix=public/&search=a'),
        headers: {'accept': 'application/json'},
      );
      expect(inside.statusCode, 200);
      expect(keysOf(jsonDecode(inside.body)), ['public/a.txt']);

      final outside = await server.client.get(
        server.url('/$bucket?search=a'),
        headers: {'accept': 'application/json'},
      );
      expect(outside.statusCode, 401);
    });
  });
}
