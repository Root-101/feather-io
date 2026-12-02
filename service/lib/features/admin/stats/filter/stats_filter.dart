import 'dart:async';

import 'package:service/feather.dart';

final ContextKey<int> _changedBytes = ContextKey('stats.changedBytes');
final ContextKey<int> _changedObjects = ContextKey('stats.changedObjects');

/// What a handler tells [StatsFilter] about the change it made, when the
/// request doesn't say it: the size of a copy or of a completed multipart
/// upload, how many objects a delete removed.
extension StatsHints on ResponseEntity {
  int? get changedBytes => context.get(_changedBytes);

  set changedBytes(int? value) => context.set(_changedBytes, value);

  int? get changedObjects => context.get(_changedObjects);

  set changedObjects(int? value) => context.set(_changedObjects, value);
}

/// Feeds [StatsService] with every request: its status, the bytes of an
/// upload and of a download while they go by, what is in progress, and the
/// change it made to the storage. The first global filter, so it also sees
/// the requests the rate limit rejects.
///
/// The health check and the statistics themselves are left out: the console
/// asks for them every few seconds.
class StatsFilter extends Filter {
  static const Set<String> _quiet = {
    AdminController.healthKey,
    Permissions.adminStatsGet,
    Permissions.adminStatsHistory,
  };

  /// A download up to this size (a chunk of a file) is counted when it is
  /// answered; a bigger one, chunk by chunk while it is sent.
  static const int smallBody = 64 * 1024;

  static final StatsFilter _instance = StatsFilter._();

  late final StatsService stats = di.find();

  StatsFilter._();

  factory StatsFilter() => _instance;

  /// Whether the request is one of the left out ones (the log skips them
  /// too).
  static bool isQuiet(RequestEntity request) =>
      _quiet.contains(request.route?.key);

  @override
  Future<ResponseEntity> doFilter(
    RequestEntity request,
    FilterChain chain,
  ) async {
    if (isQuiet(request)) return await chain.doFilter(request);

    final routeKey = request.route?.key;
    final bucket = request.pathParams['bucket'];

    // An object or a part (a copy has no body)
    final uploads =
        routeKey == Permissions.s3PutObject &&
        request.headers['x-amz-copy-source'] == null;
    // A part of a multipart upload: the upload is the one in progress
    final uploadId = request.queryParams['uploadId'];
    var forwarded = request;
    if (uploads) {
      uploadId == null
          ? stats.uploading(bucket, 1)
          : stats.uploadingPart(bucket, uploadId, 1);
      forwarded = request.copyWith(
        body: request.read().map((chunk) {
          stats.received(bucket, chunk.length);
          return chunk;
        }),
      );
    }
    final ResponseEntity response;
    try {
      response = await chain.doFilter(forwarded);
    } finally {
      if (uploads) {
        uploadId == null
            ? stats.uploading(bucket, -1)
            : stats.uploadingPart(bucket, uploadId, -1);
      }
    }

    final ok = response.statusCode < 300;
    // Completed (POST) or aborted (DELETE): no longer in progress
    if (ok &&
        uploadId != null &&
        (routeKey == 's3.post-object' ||
            routeKey == Permissions.s3DeleteObject)) {
      stats.multipartEnded(uploadId);
    }
    final change = ok ? _change(request, response, routeKey, bucket) : null;
    // The rows of a deleted bucket are gone: it only counts in the total
    stats.request(
      change?.operation == ActivityOperation.bucketDeleted ? null : bucket,
      response.statusCode,
    );
    if (change != null) stats.changed(change);

    if (ok && response.isStreamed && _isDownload(request, routeKey)) {
      stats.downloaded(bucket);
      final length = response.contentLength;
      // A body of one chunk is counted at once and goes out as it is: a small
      // GET pays nothing for it (see `service/tool/benchmark/RESULTS.md`)
      if (length != null && length <= smallBody) {
        stats.sent(bucket, length);
        return response;
      }
      // A new body drops these two headers
      return response.copyWith(
        body: _CountedBody(response.read(), stats, bucket),
        headers: {
          HttpHeader.contentType: response.headers[HttpHeader.contentType],
          HttpHeader.contentLength: response.headers[HttpHeader.contentLength],
        },
      );
    }
    return response;
  }

  /// GetObject (not HEAD, ListParts nor GetObjectTagging, on the same route)
  /// and the zip of the console.
  bool _isDownload(RequestEntity request, String? routeKey) {
    if (routeKey == Permissions.adminBucketDownload) return true;
    return routeKey == Permissions.s3GetObject &&
        request.method == 'GET' &&
        !request.queryParams.containsKey('uploadId') &&
        !request.queryParams.containsKey('tagging');
  }

  /// The change a successful request made, by its route; null for a read and
  /// for what changes nothing (a part, a delete of nothing).
  ActivityEntry? _change(
    RequestEntity request,
    ResponseEntity response,
    String? routeKey,
    String? bucket,
  ) {
    if (bucket == null) return null;
    final query = request.queryParams;
    final (
      ActivityOperation? operation,
      String? key,
      int? size,
      int? objects,
    ) = switch (routeKey) {
      Permissions.s3PutObject when query.containsKey('uploadId') => _none,
      Permissions.s3PutObject
          when request.headers['x-amz-copy-source'] != null =>
        (
          ActivityOperation.copy,
          request.objectKey,
          response.changedBytes,
          null,
        ),
      Permissions.s3PutObject => (
        ActivityOperation.upload,
        request.objectKey,
        // What an aws-chunked body holds once its framing is taken away
        int.tryParse(request.headers['x-amz-decoded-content-length'] ?? '') ??
            request.contentLength,
        null,
      ),
      // CompleteMultipartUpload; CreateMultipartUpload changes nothing yet
      's3.post-object' when query.containsKey('uploadId') => (
        ActivityOperation.upload,
        request.objectKey,
        response.changedBytes,
        null,
      ),
      Permissions.s3DeleteObject when query.containsKey('uploadId') => _none,
      Permissions.s3DeleteObject => (
        ActivityOperation.delete,
        request.objectKey,
        null,
        response.changedObjects ?? 1,
      ),
      Permissions.s3MultiDeleteObjects => (
        ActivityOperation.delete,
        null,
        null,
        response.changedObjects ?? 0,
      ),
      Permissions.adminBucketDeleteFolder => (
        ActivityOperation.deleteFolder,
        query['prefix'],
        null,
        response.changedObjects,
      ),
      Permissions.adminBucketEmpty => (
        ActivityOperation.bucketEmptied,
        null,
        null,
        response.changedObjects,
      ),
      Permissions.s3CreateBucket => (
        ActivityOperation.bucketCreated,
        null,
        null,
        null,
      ),
      Permissions.s3DeleteBucket => (
        ActivityOperation.bucketDeleted,
        null,
        null,
        null,
      ),
      _ => _none,
    };
    // A delete that found nothing is not a change
    if (operation == null ||
        (operation == ActivityOperation.delete && objects == 0)) {
      return null;
    }

    final authentication = request.securityContext.authentication;
    final principal = authentication?.principal;
    final actor = principal is AccessKeyModel
        ? ActivityActor.accessKey
        : (authentication?.roles ?? const {}).contains('anonymous')
        ? ActivityActor.anonymous
        : request.headers[HttpHeader.authorization]?.startsWith('Bearer ') ==
              true
        ? ActivityActor.console
        : ActivityActor.rootKey;
    return ActivityEntry(
      at: stats.now(),
      operation: operation,
      bucket: bucket,
      key: key,
      size: size,
      objects: objects,
      actor: actor,
      actorName: principal is AccessKeyModel ? principal.name : null,
    );
  }

  static const (ActivityOperation?, String?, int?, int?) _none = (
    null,
    null,
    null,
    null,
  );

  @override
  String toString() => 'StatsFilter()';
}

/// The body of a download as it is sent: its bytes counted chunk by chunk, and
/// a download in progress from the moment it is listened to until it ends or
/// the client leaves. It hands the chunks of [_body] over in the same call (no
/// controller in between), so a big download keeps its speed.
class _CountedBody extends Stream<List<int>> {
  final Stream<List<int>> _body;
  final StatsService _stats;
  final String? _bucket;

  _CountedBody(this._body, this._stats, this._bucket);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> chunk)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    _stats.downloading(_bucket, 1);
    final subscription = _CountedSubscription(_stats, _bucket);
    subscription._source = _body.listen(
      subscription._data,
      onError: onError,
      onDone: subscription._done,
      cancelOnError: cancelOnError,
    );
    return subscription
      ..onData(onData)
      ..onDone(onDone);
  }
}

/// The subscription to a [_CountedBody]: the one to its source, counting what
/// goes by and telling when it ends, however it ends.
class _CountedSubscription implements StreamSubscription<List<int>> {
  final StatsService _stats;
  final String? _bucket;
  late final StreamSubscription<List<int>> _source;
  void Function(List<int> chunk)? _onData;
  void Function()? _onDone;
  bool _ended = false;

  _CountedSubscription(this._stats, this._bucket);

  void _data(List<int> chunk) {
    _stats.sent(_bucket, chunk.length);
    _onData?.call(chunk);
  }

  void _done() {
    _end();
    _onDone?.call();
  }

  void _end() {
    if (_ended) return;
    _ended = true;
    _stats.downloading(_bucket, -1);
  }

  @override
  void onData(void Function(List<int> chunk)? handleData) =>
      _onData = handleData;

  @override
  void onDone(void Function()? handleDone) => _onDone = handleDone;

  @override
  void onError(Function? handleError) => _source.onError(handleError);

  @override
  Future<void> cancel() {
    _end();
    return _source.cancel();
  }

  @override
  void pause([Future<void>? resumeSignal]) => _source.pause(resumeSignal);

  @override
  void resume() => _source.resume();

  @override
  bool get isPaused => _source.isPaused;

  @override
  Future<E> asFuture<E>([E? futureValue]) {
    final completer = Completer<E>();
    onDone(() => completer.complete(futureValue as E));
    onError((Object error, StackTrace stackTrace) {
      completer.completeError(error, stackTrace);
      cancel();
    });
    return completer.future;
  }
}
