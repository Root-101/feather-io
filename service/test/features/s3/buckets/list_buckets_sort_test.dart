@TestOn('vm')
library;

import 'dart:convert';

import 'package:service/feather.dart';
import 'package:test/test.dart';

import '../../../support/test_app.dart';

void main() {
  final server = TestApp(name: 'list_buckets_sort');

  setUpAll(() async {
    await server.start();
    // Created in this order: the manual order. size: b > c > a; objects: c > b
    await server.putObject('sort-b', 'big.txt', 'x' * 100);
    await server.createBucket('sort-a');
    await server.putObject('sort-c', '1.txt', 'x' * 10);
    await server.putObject('sort-c', '2.txt', 'x' * 10);
    // Same stats as sort-a: ties go by name
    await server.createBucket('sort-d');
  });
  tearDownAll(server.stop);

  Future<List<String>> names(String query) async {
    final response = await server.client.get(
      server.url('/$query'),
      headers: server.auth(json: true),
    );
    expect(response.statusCode, 200, reason: response.body);
    return [
      for (final bucket in jsonDecode(response.body) as List)
        bucket['name'] as String,
    ];
  }

  group('GET /?sort=&order=', () {
    test('Without sort: the manual order', () async {
      expect(await names(''), ['sort-b', 'sort-a', 'sort-c', 'sort-d']);
      expect(await names('?sort=position'), await names(''));
      expect(await names('?sort=position&order=desc'), [
        'sort-d',
        'sort-c',
        'sort-a',
        'sort-b',
      ]);
    });

    test('By name', () async {
      expect(await names('?sort=name'), [
        'sort-a',
        'sort-b',
        'sort-c',
        'sort-d',
      ]);
      expect(await names('?sort=name&order=desc'), [
        'sort-d',
        'sort-c',
        'sort-b',
        'sort-a',
      ]);
    });

    test('By size, ties by name', () async {
      expect(await names('?sort=size'), [
        'sort-a',
        'sort-d',
        'sort-c',
        'sort-b',
      ]);
      expect(await names('?sort=size&order=desc'), [
        'sort-b',
        'sort-c',
        'sort-a',
        'sort-d',
      ]);
    });

    test('By objects, ties by name', () async {
      expect(await names('?sort=objects&order=desc'), [
        'sort-c',
        'sort-b',
        'sort-a',
        'sort-d',
      ]);
    });

    // The table keeps dates in seconds: buckets made in the same second tie,
    // so this checks the dates answered, not the names
    test('By creation date', () async {
      for (final order in ['asc', 'desc']) {
        final response = await server.client.get(
          server.url('/?sort=created_at&order=$order'),
          headers: server.auth(json: true),
        );
        final dates = [
          for (final bucket in jsonDecode(response.body) as List)
            DateTime.parse(bucket['creation_date'] as String),
        ];
        final sorted = [...dates]..sort();
        expect(dates, order == 'asc' ? sorted : sorted.reversed, reason: order);
      }
    });

    test('An unknown sort or order is InvalidArgument (400)', () async {
      for (final query in ['?sort=color', '?sort=name&order=up']) {
        final response = await server.client.get(
          server.url('/$query'),
          headers: server.auth(json: true),
        );
        expect(response.statusCode, 400, reason: query);
        expect(jsonDecode(response.body)['code'], 'InvalidArgument');
      }
    });

    test('The S3 XML follows the same order', () async {
      final response = await server.client.get(
        server.url('/?sort=name&order=desc'),
        headers: server.auth(),
      );
      final xml = XmlElement.parse(response.body);
      final listed = [
        for (final bucket in xml.child('Buckets')!.children('Bucket'))
          bucket.childText('Name'),
      ];
      expect(listed, ['sort-d', 'sort-c', 'sort-b', 'sort-a']);
    });
  });
}
