// Where the time of a big PUT goes: the whole request through the real
// filters and routes (in memory, no socket), and each step of it on its own.
//
//   fvm dart run tool/benchmark/profile_put.dart [uploads]
//
// From `service/`. It uses its own folder (`./uploads_profile`, deleted at the
// end). The body is what warp (minio-go) sends: `aws-chunked`, signed by
// chunks of 64 KiB, arriving from the socket in pieces of ~24 KiB.
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:service/feather.dart';

const access = 'profile-access';
const secret = 'profile-secret-key';
const bucket = 'profile';
const size = 16 * 1024 * 1024;
const socketChunk = 24 * 1024;
const streaming = 'STREAMING-AWS4-HMAC-SHA256-PAYLOAD';

Future<void> main(List<String> args) async {
  final uploads = args.isEmpty ? 20 : int.parse(args[0]);
  final storage = Directory('./uploads_profile');
  if (storage.existsSync()) storage.deleteSync(recursive: true);

  env
    ..put('FEATHER_ACCESS', access)
    ..put('FEATHER_SECRET', secret)
    ..put('JWT_SECRET', 'profile-jwt-secret-of-thirty-two-chars')
    ..put('KEYS_ENCRYPTION_SECRET', 'profile-keys-encryption-secret-32')
    ..put('STORAGE_VOLUME_PATH', storage.path)
    ..put('RATE_LIMIT_REQUESTS', '0')
    ..put('LOG_LEVEL', 'warning');

  final app = await FeatherIO.setUp();
  final handler = WinterTestClient.build(
    router: app.router,
    globalFilterConfig: app.filters,
    securityConfig: app.security,
    maxBodySize: app.maxBodySize,
    trustedProxies: app.trustedProxies,
  ).handler;

  /// The headers of a native S3 client; [extra] are signed too.
  Map<String, String> sigV4(
    String method,
    String path, {
    String payloadHash = SigV4Signer.unsignedPayload,
    Map<String, String> extra = const {},
  }) {
    final now = utcNow();
    final amzDate = SigV4Signer.amzDate(now);
    final scope = SigV4Signer.scope(SigV4Signer.dateStamp(now));
    final headers = {
      'host': 'localhost',
      'x-amz-date': amzDate,
      'x-amz-content-sha256': payloadHash,
      ...extra,
    };
    final signedHeaders = (headers.keys.toList()..sort()).join(';');
    final signature = SigV4Signer.signature(
      secret: secret,
      amzDate: amzDate,
      scope: scope,
      canonicalRequest: SigV4Signer.canonicalRequest(
        method: method,
        path: path,
        query: const {},
        headers: headers,
        signedHeaders: signedHeaders,
        payloadHash: payloadHash,
      ),
    );
    return {
      ...headers,
      'authorization':
          '${SigV4Signer.algorithm} Credential=$access/$scope, '
          'SignedHeaders=$signedHeaders, Signature=$signature',
    };
  }

  Future<ResponseEntity> send(
    String method,
    String path,
    Map<String, String> headers,
    Stream<List<int>> body,
    int length,
  ) async => handler(
    RequestEntity(
      method,
      Uri.parse('http://localhost$path'),
      headers: {...headers, 'content-length': '$length'},
      body: body,
    ),
  );

  /// [bytes] as the socket would hand them over, in pieces of [socketChunk].
  List<Uint8List> pieces(Uint8List bytes) => [
    for (var i = 0; i < bytes.length; i += socketChunk)
      Uint8List.sublistView(
        bytes,
        i,
        i + socketChunk > bytes.length ? bytes.length : i + socketChunk,
      ),
  ];

  // 16 MiB of content, plain and framed as aws-chunked in chunks of 64 KiB
  final content = Uint8List(size);
  for (var i = 0; i < size; i++) {
    content[i] = (i * 31 + (i >> 8)) & 0xff;
  }
  final framed = BytesBuilder(copy: false);
  final signature = 'a' * 64;
  for (var i = 0; i < size; i += 64 * 1024) {
    framed
      ..add('10000;chunk-signature=$signature\r\n'.codeUnits)
      ..add(Uint8List.sublistView(content, i, i + 64 * 1024))
      ..add('\r\n'.codeUnits);
  }
  framed.add('0;chunk-signature=$signature\r\n\r\n'.codeUnits);
  final plain = pieces(content);
  final chunked = pieces(framed.takeBytes());
  final chunkedLength = chunked.fold<int>(0, (sum, c) => sum + c.length);

  final created = await send(
    'PUT',
    '/$bucket',
    sigV4('PUT', '/$bucket'),
    const Stream.empty(),
    0,
  );
  if (created.statusCode != 200) {
    throw StateError('bucket: ${created.statusCode}');
  }

  final results = <String, double>{};

  /// Runs [step] [uploads] times and keeps its MiB per second.
  Future<void> measure(String name, Future<void> Function(int i) step) async {
    for (var i = 0; i < 3; i++) {
      await step(i);
    }
    final watch = Stopwatch()..start();
    for (var i = 0; i < uploads; i++) {
      await step(i);
    }
    results[name] =
        uploads * size / (1024 * 1024) / (watch.elapsedMicroseconds / 1e6);
  }

  Future<void> put(
    int i,
    List<Uint8List> body,
    int length,
    Map<String, String> headers,
  ) async {
    final response = await send(
      'PUT',
      '/$bucket/object-$i.bin',
      headers,
      Stream.fromIterable(body),
      length,
    );
    if (response.statusCode != 200) {
      throw StateError(
        '${response.statusCode}: ${await response.readAsString()}',
      );
    }
  }

  // ---------- the whole upload
  await measure(
    'PUT aws-chunked, signed by chunks (what warp sends)',
    (i) => put(
      i,
      chunked,
      chunkedLength,
      sigV4(
        'PUT',
        '/$bucket/object-$i.bin',
        payloadHash: streaming,
        extra: {'x-amz-decoded-content-length': '$size'},
      ),
    ),
  );
  await measure(
    'PUT with an unsigned payload',
    (i) => put(i, plain, size, sigV4('PUT', '/$bucket/object-$i.bin')),
  );
  final contentSha256 = sha256.convert(content).toString();
  await measure(
    'PUT with the sha256 of the body signed',
    (i) => put(
      i,
      plain,
      size,
      sigV4('PUT', '/$bucket/object-$i.bin', payloadHash: contentSha256),
    ),
  );

  // ---------- its steps
  final temp = File('${storage.path}/step.tmp');
  await measure(
    'Only reading the body',
    (i) => Stream.fromIterable(plain).drain<void>(),
  );
  await measure('aws-chunked framing removed', (i) {
    return AwsChunkedDecoder.decode(Stream.fromIterable(chunked)).drain<void>();
  });
  await measure('md5 of the body', (i) async {
    final hasher = md5.startChunkedConversion(AccumulatorSink<Digest>());
    await for (final chunk in Stream.fromIterable(plain)) {
      hasher.add(chunk);
    }
    hasher.close();
  });
  await measure('sha256 of the body', (i) async {
    final sink = AccumulatorSink<Digest>();
    final hasher = sha256.startChunkedConversion(sink);
    await for (final chunk in Stream.fromIterable(plain)) {
      hasher.add(chunk);
    }
    hasher.close();
  });
  await measure('Writing the body to a file, a call per piece', (i) async {
    final sink = temp.openWrite();
    await Stream.fromIterable(plain).cast<List<int>>().pipe(sink);
  });
  await measure('md5 and file (Md5Tap.write)', (i) async {
    await Md5Tap.write(Stream.fromIterable(plain), temp);
  });

  stdout.writeln(
    '\n$uploads uploads of 16 MiB each, one after another (MiB/s):',
  );
  for (final MapEntry(key: name, value: speed) in results.entries) {
    stdout.writeln('  ${speed.toStringAsFixed(0).padLeft(6)}  $name');
  }

  await di.find<AppDatabase>().close();
  storage.deleteSync(recursive: true);
  exit(0);
}

/// Keeps what a chunked conversion gives at the end.
class AccumulatorSink<T> implements Sink<T> {
  final List<T> events = [];

  @override
  void add(T data) => events.add(data);

  @override
  void close() {}
}
