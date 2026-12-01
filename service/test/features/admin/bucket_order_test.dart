@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:service/feather.dart';
import 'package:test/test.dart';

import '../../support/test_app.dart';

void main() {
  final server = TestApp(name: 'bucket_order');

  setUpAll(() async {
    await server.start();
    for (final name in ['order-c', 'order-a', 'order-b']) {
      await server.createBucket(name);
    }
  });
  tearDownAll(server.stop);

  Future<http.Response> reorder(Object body, {bool auth = true}) {
    return server.client.put(
      server.url('/${env.adminPrefix}/bucket-order'),
      headers: {if (auth) ...server.auth(), 'content-type': 'application/json'},
      body: jsonEncode(body),
    );
  }

  Future<List<String>> names() async {
    final response = await server.client.get(
      server.url('/'),
      headers: server.auth(json: true),
    );
    expect(response.statusCode, 200);
    return [
      for (final bucket in jsonDecode(response.body) as List)
        bucket['name'] as String,
    ];
  }

  group('PUT /{admin}/bucket-order', () {
    test('New buckets go last, in the order they were created', () async {
      expect(await names(), ['order-c', 'order-a', 'order-b']);
    });

    test('Should save the order that ListBuckets answers', () async {
      final response = await reorder({
        'buckets': ['order-b', 'order-c', 'order-a'],
      });
      expect(response.statusCode, 204);
      expect(await names(), ['order-b', 'order-c', 'order-a']);
    });

    test(
      'Buckets left out go after the list; unknown names are ignored',
      () async {
        final response = await reorder({
          'buckets': ['order-a', 'no-such-bucket'],
        });
        expect(response.statusCode, 204);
        expect(await names(), ['order-a', 'order-b', 'order-c']);
      },
    );

    test('Keeps its place when the metadata changes', () async {
      final update = await server.client.put(
        server.url('/${env.adminPrefix}/bucket/order-a'),
        headers: {...server.auth(), 'content-type': 'application/json'},
        body: jsonEncode({'description': 'First'}),
      );
      expect(update.statusCode, 200);
      expect((await names()).first, 'order-a');
    });

    test('A folder made by hand is listed last', () async {
      await Directory(p.join(env.storageVolumePath, 'order-by-hand')).create();
      expect(await names(), ['order-a', 'order-b', 'order-c', 'order-by-hand']);
    });

    test('A deleted bucket leaves its place; a new one goes last', () async {
      final delete = await server.client.delete(
        server.url('/order-a'),
        headers: server.auth(),
      );
      expect(delete.statusCode, 204);
      await server.createBucket('order-a');
      expect(await names(), ['order-b', 'order-c', 'order-by-hand', 'order-a']);
    });

    test('Should fail without a token (401)', () async {
      final response = await reorder({
        'buckets': ['order-a'],
      }, auth: false);
      expect(response.statusCode, 401);
    });

    test('Should reject an empty list or a repeated bucket (422)', () async {
      for (final buckets in [
        <String>[],
        ['order-a', 'order-a'],
      ]) {
        final response = await reorder({'buckets': buckets});
        expect(response.statusCode, 422, reason: '$buckets');
        final body = jsonDecode(response.body);
        expect(body['violations'][0]['fieldName'], 'buckets');
      }
    });

    test('Should reject a missing list (422)', () async {
      final response = await reorder({});
      expect(response.statusCode, 422);
    });

    test('Should reject an invalid bucket name (400)', () async {
      final response = await reorder({
        'buckets': ['Not_Valid'],
      });
      expect(response.statusCode, 400);
      expect(jsonDecode(response.body)['code'], 'InvalidBucketName');
    });
  });
}
