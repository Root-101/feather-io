@TestOn('vm')
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:service/feather.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('md5_tap'));
  tearDown(() => folder.deleteSync(recursive: true));

  // Pieces like the ones of a socket, different from each other
  List<List<int>> pieces(int count, int size) => [
    for (var i = 0; i < count; i++) List.filled(size, i % 251),
  ];

  group('Md5Tap.write', () {
    test('Should write every byte and return its md5 over several blocks', () async {
      // 2.5 blocks: two written while reading and the rest at the end
      final chunks = pieces(Md5Tap.blockSize * 5 ~/ (2 * 24 * 1024), 24 * 1024);
      final bytes = chunks.expand((chunk) => chunk).toList();
      expect(bytes.length, greaterThan(Md5Tap.blockSize * 2));
      final file = File('${folder.path}/big.bin');

      final etag = await Md5Tap.write(Stream.fromIterable(chunks), file);

      expect(etag, md5.convert(bytes).toString());
      expect(await file.readAsBytes(), bytes);
    });

    test('Should write an empty file for an empty body', () async {
      final file = File('${folder.path}/empty.bin');

      final etag = await Md5Tap.write(const Stream.empty(), file);

      expect(etag, md5.convert(const []).toString());
      expect(await file.length(), 0);
    });

    test('Should delete the file and rethrow when the body fails', () async {
      final file = File('${folder.path}/failed.bin');
      Stream<List<int>> body() async* {
        yield* Stream.fromIterable(pieces(20, 24 * 1024));
        throw const FormatException('cut');
      }

      await expectLater(Md5Tap.write(body(), file), throwsFormatException);

      expect(await file.exists(), isFalse);
    });
  });
}
