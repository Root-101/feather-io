import 'package:service/feather.dart';

/// Default maximum object size (5 GiB, the limit of a single `PUT` in S3).
const int defaultMaxObjectSize = 5 * 1024 * 1024 * 1024;

/// The variables the service can't start without.
const List<String> requiredEnvVariables = [
  'FEATHER_ACCESS',
  'FEATHER_SECRET',
  'JWT_SECRET',
  'KEYS_ENCRYPTION_SECRET',
  'STORAGE_VOLUME_PATH',
];

/// The length below which a secret is too easy to guess (an HS256 key or an
/// encryption passphrase of 32 characters, a root secret of 16): the start-up
/// warns about it but still starts, so that existing deployments keep working.
const Map<String, int> recommendedSecretLengths = {
  'FEATHER_SECRET': 16,
  'JWT_SECRET': 32,
  'KEYS_ENCRYPTION_SECRET': 32,
};

extension ExtendedEnv on Env {
  /// The secrets shorter than [recommendedSecretLengths].
  List<String> get shortSecrets => [
    for (final MapEntry(key: name, value: min)
        in recommendedSecretLengths.entries)
      if ((tryFind<String>(name) ?? '').length < min) name,
  ];

  String get secret => find<String>('FEATHER_SECRET');

  String get access => find<String>('FEATHER_ACCESS');

  String get jwtSecret => find<String>('JWT_SECRET');

  /// Encrypts the secrets of the access keys in the database (see
  /// [SecretCipher]). Changing it makes every stored secret unreadable.
  String get keysEncryptionSecret => find<String>('KEYS_ENCRYPTION_SECRET');

  String get storageVolumePath => find<String>('STORAGE_VOLUME_PATH');

  /// Maximum size (in bytes) of an object uploaded with `PUT`.
  int get maxObjectSize =>
      tryFind<int>('MAX_OBJECT_SIZE') ?? defaultMaxObjectSize;

  /// Public URL of the service (`https://s3.example.com`), for presigned URLs.
  /// Without it the request's scheme and `Host` are used, which behind an HTTPS
  /// proxy would give `http://`. Scheme, host and port only: the path is part of
  /// the signature.
  Uri? get publicUrl {
    final raw = tryFind<String>('PUBLIC_URL');
    if (raw == null || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    final valid =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.userInfo.isEmpty;
    if (!valid) {
      throw ArgumentError.value(
        raw,
        'PUBLIC_URL',
        'must be scheme, host and port, without a path (https://s3.example.com)',
      );
    }
    return uri;
  }

  /// Address the server listens on: by default `::`, every interface over
  /// IPv4 and IPv6. Private networks may reach it only over IPv6 (Railway's
  /// `*.railway.internal`), so `0.0.0.0` would refuse their connections.
  String get host => tryFind<String>('HOST')?.trim() ?? '::';

  /// Proxies of your own in front of the service that add their entry to
  /// `X-Forwarded-For` (`ServerConfig.trustedProxies`); with 0 (the default)
  /// the connection's IP is used.
  int get trustedProxies => tryFind<int>('TRUSTED_PROXIES') ?? 0;

  /// Requests per IP in each [rateLimitWindowSeconds] window (general limit);
  /// 0 disables it. High by default: S3 clients send bursts (parallel uploads,
  /// `sync` of many files).
  int get rateLimitRequests => tryFind<int>('RATE_LIMIT_REQUESTS') ?? 2000;

  /// Seconds of the general limit's window.
  int get rateLimitWindowSeconds =>
      tryFind<int>('RATE_LIMIT_WINDOW_SECONDS') ?? 60;

  /// Failed logins in a row that lock an IP.
  int get loginMaxFailures => tryFind<int>('LOGIN_MAX_FAILURES') ?? 10;

  /// Seconds an IP stays locked after [loginMaxFailures] failures.
  int get loginLockSeconds => tryFind<int>('LOGIN_LOCK_SECONDS') ?? 15 * 60;

  /// Milliseconds to wait before answering a failed login.
  int get loginFailureDelayMs => tryFind<int>('LOGIN_FAILURE_DELAY_MS') ?? 1000;

  String get adminPrefix {
    final String key = 'ADMIN_PREFIX';
    final String defaultValue = '_admin';
    final raw = tryFind<String>(key) ?? defaultValue;
    return _normalize(key, raw);
  }

  List<String> get reservedBucketNames {
    final String key = 'RESERVED_BUCKET_NAMES';
    final rawList = tryFind<List<String>>(key) ?? [];
    return [...rawList.map((e) => _normalize(key, e)), adminPrefix];
  }

  /// The logger of the service: `LOG_FORMAT=json` writes one JSON object per
  /// line (for a log collector), anything else readable lines; `LOG_LEVEL`
  /// (`debug`, `info`, `warning`, `error`) is `info` by default.
  WinterLogger get serviceLogger {
    final level = tryFindEnum('LOG_LEVEL', LogLevel.values) ?? LogLevel.info;
    return tryFind<String>('LOG_FORMAT') == 'json'
        ? JsonLogger(minLevel: level)
        : ConsoleLogger(minLevel: level);
  }

  /// Whether every request writes its two lines (`REQUEST: …`, `RESPONSE: …`).
  /// On by default; the Docker image turns it off (`LOG_REQUESTS=false`).
  bool get logRequests => tryFind<bool>('LOG_REQUESTS') ?? true;

  String _normalize(String key, String value) {
    final sanitized = value.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    if (sanitized != value) {
      logger.warning(
        'The environment variable $key had invalid characters: it is used without them',
        fields: {'variable': key, 'value': sanitized},
      );
    }
    return sanitized;
  }
}
