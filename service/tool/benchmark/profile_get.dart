// Where the time of a small GET goes: the whole request through the real
// filters and routes (in memory, no socket), and each step of it on its own.
//
//   fvm dart run tool/benchmark/profile_get.dart [requests] [log level]
//
// From `service/`. It uses its own folder (`./uploads_profile`, deleted at the
// end) and the database as the service opens it (a file, in the background).
import 'dart:convert';
import 'dart:io';

import 'package:service/feather.dart';

const access = 'profile-access';
const secret = 'profile-secret-key';
const bucket = 'profile';
const objects = 1000;

Future<void> main(List<String> args) async {
  final requests = args.isEmpty ? 20000 : int.parse(args[0]);
  final storage = Directory('./uploads_profile');
  if (storage.existsSync()) storage.deleteSync(recursive: true);

  env
    ..put('FEATHER_ACCESS', access)
    ..put('FEATHER_SECRET', secret)
    ..put('JWT_SECRET', 'profile-jwt-secret-of-thirty-two-chars')
    ..put('KEYS_ENCRYPTION_SECRET', 'profile-keys-encryption-secret-32')
    ..put('STORAGE_VOLUME_PATH', storage.path)
    ..put('RATE_LIMIT_REQUESTS', '0')
    ..put('LOG_LEVEL', args.length > 1 ? args[1] : 'warning');

  final app = await FeatherIO.setUp();
  final handler = WinterTestClient.build(
    router: app.router,
    globalFilterConfig: app.filters,
    securityConfig: app.security,
    maxBodySize: app.maxBodySize,
    trustedProxies: app.trustedProxies,
  ).handler;

  Future<ResponseEntity> send(
    String method,
    String path, {
    Map<String, String> headers = const {},
    List<int> body = const [],
  }) async => handler(
    RequestEntity(
      method,
      Uri.parse('http://localhost$path'),
      headers: {
        'host': 'localhost',
        'content-length': '${body.length}',
        ...headers,
      },
      body: Stream.value(body),
    ),
  );

  /// The headers of a native S3 client, as warp sends them.
  Map<String, String> sigV4(String method, String path) {
    final now = utcNow();
    final amzDate = SigV4Signer.amzDate(now);
    final scope = SigV4Signer.scope(SigV4Signer.dateStamp(now));
    final headers = {
      'host': 'localhost',
      'x-amz-date': amzDate,
      'x-amz-content-sha256': SigV4Signer.unsignedPayload,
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
        payloadHash: SigV4Signer.unsignedPayload,
      ),
    );
    return {
      ...headers,
      'authorization':
          '${SigV4Signer.algorithm} Credential=$access/$scope, '
          'SignedHeaders=$signedHeaders, Signature=$signature',
    };
  }

  String key(int i) => 'objects/object-${i % objects}.bin';
  String path(int i) => '/$bucket/${key(i)}';

  // 1000 objects of 1 KiB, like warp's get-1KiB
  final created = await send(
    'PUT',
    '/$bucket',
    headers: sigV4('PUT', '/$bucket'),
  );
  if (created.statusCode != 200) {
    throw StateError('bucket: ${created.statusCode}');
  }
  final content = List<int>.filled(1024, 120);
  for (var i = 0; i < objects; i++) {
    final put = await send(
      'PUT',
      path(i),
      headers: sigV4('PUT', path(i)),
      body: content,
    );
    if (put.statusCode != 200) throw StateError('put: ${put.statusCode}');
  }

  final results = <String, double>{};

  /// Runs [step] [requests] times, one after another, and keeps its
  /// microseconds per call.
  Future<void> measure(String name, Future<void> Function(int i) step) async {
    for (var i = 0; i < 500; i++) {
      await step(i);
    }
    final watch = Stopwatch()..start();
    for (var i = 0; i < requests; i++) {
      await step(i);
    }
    results[name] = watch.elapsedMicroseconds / requests;
  }

  Future<void> request(
    String method,
    int i,
    Map<String, String> headers,
  ) async {
    final response = await send(method, path(i), headers: headers);
    if (response.statusCode != 200) throw StateError('${response.statusCode}');
    await response.read().drain<void>();
  }

  // ---------- the whole request
  await measure(
    'GET, signed (SigV4)',
    (i) => request('GET', i, sigV4('GET', path(i))),
  );
  await measure('HEAD, signed (SigV4)', (i) async {
    final response = await send(
      'HEAD',
      path(i),
      headers: sigV4('HEAD', path(i)),
    );
    if (response.statusCode != 200) throw StateError('${response.statusCode}');
  });
  // Signed once: what the signing of this script itself costs
  final signed = [for (var i = 0; i < objects; i++) sigV4('GET', path(i))];
  await measure(
    'GET, signed before',
    (i) => request('GET', i, signed[i % objects]),
  );
  await measure(
    'Signing a request (client side)',
    (i) async => sigV4('GET', path(i)),
  );

  // ---------- the pipeline without the object: filters, routing and auth
  final location = '/$bucket?location';
  final login = await send(
    'POST',
    '/${env.adminPrefix}/login',
    headers: {'content-type': 'application/json'},
    body: '{"access":"$access","secret":"$secret"}'.codeUnits,
  );
  if (login.statusCode != 200) throw StateError('login: ${login.statusCode}');
  final token =
      (jsonDecode(await login.readAsString()) as Map)['access_token'] as String;
  final jwt = {'authorization': 'Bearer $token'};
  await measure(
    'GET of the object, with the JWT',
    (i) => request('GET', i, jwt),
  );
  await measure('A request without an object, with the JWT', (i) async {
    final response = await send('GET', location, headers: jwt);
    if (response.statusCode != 200) throw StateError('${response.statusCode}');
  });
  await measure('A request without auth (401)', (i) async {
    final response = await send('GET', location);
    if (response.statusCode != 401) throw StateError('${response.statusCode}');
  });

  // ---------- its steps
  final service = di.find<ObjectService>();
  final repo = di.find<ObjectMetaTableRepo>();
  final files = [
    for (var i = 0; i < objects; i++)
      await service.getFile(bucketName: bucket, key: key(i)),
  ];
  await measure('file.exists() (getFile)', (i) => files[i % objects].exists());
  await measure('file.stat()', (i) => files[i % objects].stat());
  await measure('object_meta row (SQLite)', (i) => repo.find(bucket, key(i)));
  await measure(
    'file.openRead() of 1 KiB',
    (i) => files[i % objects].openRead().drain<void>(),
  );
  await measure(
    'readAsBytes() of 1 KiB (one call)',
    (i) => files[i % objects].readAsBytes(),
  );

  stdout.writeln('\n$requests calls each, one after another (µs per call):');
  for (final MapEntry(key: name, value: micros) in results.entries) {
    stdout.writeln('  ${micros.toStringAsFixed(1).padLeft(8)}  $name');
  }

  await di.find<AppDatabase>().close();
  storage.deleteSync(recursive: true);
  exit(0);
}
