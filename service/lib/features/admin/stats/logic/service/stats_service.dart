import 'dart:collection';
import 'dart:io';

import 'package:service/feather.dart';

/// What the service is doing and what it did: counters in memory fed by
/// [StatsFilter] while the requests go by, saved to the `stats` table every
/// few seconds ([flush], never inside a request), and the last changes of the
/// storage. Everything is kept for the total and for each bucket.
class StatsService {
  /// The seconds of a slot of the live counters.
  static const int slotSeconds = 2;

  /// The slots kept: the last 5 minutes.
  static const int slots = 150;

  /// The changes kept in memory, and the ones [snapshot] answers.
  static const int activityKept = 100;
  static const int activityShown = 20;

  /// How long the rows of each resolution are kept: what the longest range
  /// that reads them shows, and a margin.
  static const Duration minutesKept = Duration(hours: 25);
  static const Duration hoursKept = Duration(days: 31);

  /// The total in the maps and in the table.
  static const String _total = '';

  final StatsTableRepo repo = di.find();
  final BucketTableRepo bucketRepo = di.find();
  final MultipartService multipart = di.find();

  /// The clock; the tests move it.
  DateTime Function() now = utcNow;

  final DateTime startedAt = utcNow();
  final Stopwatch _uptime = Stopwatch()..start();

  /// The last minutes of the total and of each bucket with traffic.
  final Map<String, _Live> _live = {_total: _Live()};

  /// What is not saved yet: by bucket and by the start of its minute.
  Map<String, Map<int, StatsCounters>> _pending = {};

  /// What [flush] is writing, so a read meanwhile still counts it.
  Map<String, Map<int, StatsCounters>> _flushing = {};

  final Queue<ActivityEntry> _activity = Queue();

  /// The buckets counted on their own: the ones of the table and the ones a
  /// request found. A name that never was a bucket only counts in the total,
  /// so requests to made-up names don't grow the maps nor the table.
  final Set<String> _known = {};

  int _databaseBytes = 0;

  /// The multipart uploads whose parts are arriving, by upload id.
  final Map<String, _MultipartUpload> _multipart = {};

  /// How long a multipart upload stays in progress after its last part: its
  /// parts come one after another, with nothing on the wire in between.
  static const Duration multipartIdle = Duration(seconds: 10);

  /// Learns the buckets that exist. Called once, when the service starts.
  Future<void> start() async {
    _known.addAll([
      for (final row in await bucketRepo.findAll()) row.bucket.name,
    ]);
    _databaseBytes = await _databaseSize();
  }

  //--------------- What the requests report ---------------\\

  /// A request ended with [status]. A success tells that [bucket] exists.
  void request(String? bucket, int status) {
    if (bucket != null &&
        status < 400 &&
        S3Validator.isValidBucketName(bucket)) {
      _known.add(bucket);
    }
    final ms = now().millisecondsSinceEpoch;
    _each(bucket, (name) {
      _liveOf(name).add(_slotOf(ms), requests: 1);
      final counters = _pendingOf(name, ms);
      counters.requests++;
      if (status >= 400) counters.errors++;
    });
  }

  /// [bytes] of a request body went by.
  void received(String? bucket, int bytes) {
    final ms = now().millisecondsSinceEpoch;
    _each(bucket, (name) {
      _liveOf(name).add(_slotOf(ms), bytesIn: bytes);
      _pendingOf(name, ms).bytesIn += bytes;
    });
  }

  /// [bytes] of a response body went by.
  void sent(String? bucket, int bytes) {
    final ms = now().millisecondsSinceEpoch;
    _each(bucket, (name) {
      _liveOf(name).add(_slotOf(ms), bytesOut: bytes);
      _pendingOf(name, ms).bytesOut += bytes;
    });
  }

  /// An upload (an object or a part) started (`+1`) or ended (`-1`).
  void uploading(String? bucket, int change) {
    _each(bucket, (name) => _liveOf(name).uploads += change);
  }

  /// A part of the multipart upload [uploadId] started (`+1`) or ended
  /// (`-1`). The whole upload counts as one in progress while its parts keep
  /// coming, however many arrive at once and whatever the gaps between them.
  void uploadingPart(String? bucket, String uploadId, int change) {
    final upload = _multipart.putIfAbsent(
      uploadId,
      () => _MultipartUpload(bucket),
    );
    upload.parts += change;
    upload.lastPart = now();
  }

  /// The multipart upload [uploadId] was completed or aborted.
  void multipartEnded(String uploadId) => _multipart.remove(uploadId);

  /// The multipart uploads in progress, of every bucket or of [bucket].
  int _multipartInProgress(String? bucket) {
    final idle = now().subtract(multipartIdle);
    _multipart.removeWhere(
      (_, upload) => upload.parts <= 0 && upload.lastPart.isBefore(idle),
    );
    return _multipart.values
        .where((upload) => bucket == null || upload.bucket == bucket)
        .length;
  }

  /// A download started to be sent (`+1`) or ended (`-1`).
  void downloading(String? bucket, int change) {
    _each(bucket, (name) => _liveOf(name).downloads += change);
  }

  /// An object or a zip is being answered.
  void downloaded(String? bucket) {
    final ms = now().millisecondsSinceEpoch;
    _each(bucket, (name) => _pendingOf(name, ms).downloads++);
  }

  /// A change of the storage ended well: counted, and first in the recent
  /// activity.
  void changed(ActivityEntry entry) {
    // A deleted bucket only counts in the total: its rows are gone
    final bucket = entry.operation == ActivityOperation.bucketDeleted
        ? null
        : entry.bucket;
    final ms = now().millisecondsSinceEpoch;
    _each(bucket, (name) {
      final counters = _pendingOf(name, ms);
      switch (entry.operation) {
        case ActivityOperation.upload || ActivityOperation.copy:
          counters.uploads++;
        case ActivityOperation.delete ||
            ActivityOperation.deleteFolder ||
            ActivityOperation.bucketEmptied:
          counters.deletes += entry.objects ?? 1;
        case ActivityOperation.bucketCreated || ActivityOperation.bucketDeleted:
          break;
      }
    });
    _activity.addFirst(entry);
    if (_activity.length > activityKept) _activity.removeLast();
  }

  //--------------- What the console asks ---------------\\

  /// What is happening now, for every bucket or for [bucket].
  StatsModel snapshot({String? bucket}) {
    final live = _live[bucket ?? _total] ?? _Live();
    // The slot in progress is left out: its values are still growing
    final last = _slot() - 1;
    return StatsModel(
      bucket: bucket,
      at: now(),
      slotSeconds: slotSeconds,
      uploadsInProgress: live.uploads + _multipartInProgress(bucket),
      downloadsInProgress: live.downloads,
      bytesIn: live.series(live.bytesIn, last),
      bytesOut: live.series(live.bytesOut, last),
      requests: live.series(live.requests, last),
      activity: _activity
          .where((entry) => bucket == null || entry.bucket == bucket)
          .take(activityShown)
          .toList(),
      service: ServiceInfoModel(
        version: FeatherIO.version,
        startedAt: startedAt,
        uptimeSeconds: _uptime.elapsed.inSeconds,
        memoryBytes: ProcessInfo.currentRss,
        databaseBytes: _databaseBytes,
      ),
    );
  }

  /// What happened in [range], for every bucket or for [bucket] (which must
  /// exist), and what is stored now: the rows of the table plus what is not
  /// saved yet.
  Future<StatsHistoryModel> history({
    required StatsRange range,
    String? bucket,
  }) async {
    final storage = await _storage(bucket);

    final step = range.stepSeconds;
    final nowSeconds = now().millisecondsSinceEpoch ~/ 1000;
    final first = nowSeconds - nowSeconds % step - (range.points - 1) * step;
    final points = [
      for (var i = 0; i < range.points; i++)
        StatsPointModel(
          DateTime.fromMillisecondsSinceEpoch(
            (first + i * step) * 1000,
            isUtc: true,
          ),
          StatsCounters(),
        ),
    ];
    void addTo(int start, StatsCounters counters) {
      final index = (start - first) ~/ step;
      if (start >= first && index < points.length) {
        points[index].counters.add(counters);
      }
    }

    final name = bucket ?? _total;
    // Before the read: what a flush writes meanwhile is in one or the other
    final unsaved = [...?_flushing[name]?.entries, ...?_pending[name]?.entries];
    final rows = await repo.find(
      bucket: name,
      resolution: range.resolution,
      from: first - first % range.resolution.seconds,
    );
    for (final row in rows) {
      addTo(
        row.periodStart,
        StatsCounters(
          uploads: row.uploads,
          bytesIn: row.bytesIn,
          downloads: row.downloads,
          bytesOut: row.bytesOut,
          deletes: row.deletes,
          requests: row.requests,
          errors: row.errors,
        ),
      );
    }
    for (final MapEntry(key: minute, value: counters) in unsaved) {
      addTo(minute, counters);
    }

    final totals = StatsCounters();
    for (final point in points) {
      totals.add(point.counters);
    }
    return StatsHistoryModel(
      bucket: bucket,
      range: range,
      points: points,
      totals: totals,
      storage: storage,
    );
  }

  Future<StorageStatsModel> _storage(String? bucket) async {
    if (bucket != null) {
      final row = await bucketRepo.findByName(bucket);
      if (row == null) throw S3Exception.noSuchBucket(bucket);
      return StorageStatsModel(
        objects: row.objects,
        size: row.size,
        buckets: 1,
        largest: const [],
        pendingUploads: await multipart.pendingCount(bucketName: bucket),
      );
    }
    final rows = await bucketRepo.findAll(
      sort: const BucketSort(BucketSortColumn.size, ascending: false),
    );
    return StorageStatsModel(
      objects: rows.fold(0, (sum, row) => sum + row.objects),
      size: rows.fold(0, (sum, row) => sum + row.size),
      buckets: rows.length,
      largest: [
        for (final row in rows.take(5))
          BucketSizeModel(
            name: row.bucket.name,
            objects: row.objects,
            size: row.size,
          ),
      ],
      pendingUploads: await multipart.pendingCount(),
    );
  }

  //--------------- Persistence ---------------\\

  /// Adds what happened since the last time to the rows of the table. Run by
  /// the scheduler every few seconds: a restart loses what came after.
  Future<void> flush() async {
    if (_pending.isEmpty || _flushing.isNotEmpty) return;
    _flushing = _pending;
    _pending = {};
    try {
      await repo.add(_flushing);
      _flushing = {};
    } catch (e, stackTrace) {
      logger.error(
        'Could not save the statistics',
        error: e,
        stackTrace: stackTrace,
      );
      // Back with what came meanwhile, for the next time
      final failed = _flushing;
      _flushing = {};
      for (final MapEntry(key: bucket, value: minutes) in failed.entries) {
        for (final MapEntry(key: minute, value: counters) in minutes.entries) {
          _pending
              .putIfAbsent(bucket, () => {})
              .putIfAbsent(minute, StatsCounters.new)
              .add(counters);
        }
      }
    }
    _databaseBytes = await _databaseSize();
    // A bucket without traffic in the last minutes gives its slots back
    final oldest = _slot() - slots;
    _live.removeWhere((name, live) => name != _total && live.isIdle(oldest));
  }

  /// Deletes the rows older than what any range shows and returns how many.
  Future<int> deleteOld() async {
    int before(Duration kept) =>
        now().subtract(kept).millisecondsSinceEpoch ~/ 1000;
    return await repo.deleteBefore(
          StatsResolution.minute,
          before(minutesKept),
        ) +
        await repo.deleteBefore(StatsResolution.hour, before(hoursKept));
  }

  /// What is kept of [bucket], deleted or about to be created: its counters
  /// and its rows. The recent activity keeps its changes.
  Future<void> forgetBucket(String bucket) async {
    _known.remove(bucket);
    _live.remove(bucket);
    _pending.remove(bucket);
    _multipart.removeWhere((_, upload) => upload.bucket == bucket);
    await repo.deleteByBucket(bucket);
  }

  //--------------- Internals ---------------\\

  int _slot() => _slotOf(now().millisecondsSinceEpoch);

  int _slotOf(int ms) => ms ~/ (slotSeconds * 1000);

  /// Runs [count] for the total and, when it is a known bucket, for [bucket].
  void _each(String? bucket, void Function(String name) count) {
    count(_total);
    if (bucket != null && _known.contains(bucket)) count(bucket);
  }

  _Live _liveOf(String name) => _live.putIfAbsent(name, _Live.new);

  /// The counters of [name] not saved yet, in the minute of the moment [ms].
  StatsCounters _pendingOf(String name, int ms) {
    final seconds = ms ~/ 1000;
    return _pending
        .putIfAbsent(name, () => {})
        .putIfAbsent(
          seconds - seconds % StatsResolution.minute.seconds,
          StatsCounters.new,
        );
  }

  /// The SQLite file and its write-ahead log; 0 for a database in memory.
  Future<int> _databaseSize() async {
    var size = 0;
    for (final path in [
      AppDatabase.defaultPath,
      '${AppDatabase.defaultPath}-wal',
    ]) {
      final file = File(path);
      if (await file.exists()) size += await file.length();
    }
    return size;
  }
}

/// A multipart upload whose parts are arriving.
class _MultipartUpload {
  final String? bucket;

  /// The parts on the wire now.
  int parts = 0;
  DateTime lastPart = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  _MultipartUpload(this.bucket);
}

/// The last [StatsService.slots] slots of one series, as a ring: a slot is
/// reused once its time has gone by.
class _Live {
  /// The slot each position holds.
  final List<int> _index = List.filled(StatsService.slots, -1);
  final List<int> bytesIn = List.filled(StatsService.slots, 0);
  final List<int> bytesOut = List.filled(StatsService.slots, 0);
  final List<int> requests = List.filled(StatsService.slots, 0);

  /// In progress now.
  int uploads = 0;
  int downloads = 0;

  int _last = -1;

  void add(int slot, {int bytesIn = 0, int bytesOut = 0, int requests = 0}) {
    final i = slot % StatsService.slots;
    if (_index[i] != slot) {
      _index[i] = slot;
      this.bytesIn[i] = 0;
      this.bytesOut[i] = 0;
      this.requests[i] = 0;
    }
    this.bytesIn[i] += bytesIn;
    this.bytesOut[i] += bytesOut;
    this.requests[i] += requests;
    if (slot > _last) _last = slot;
  }

  /// [values] of the slots that end at [last], oldest first; 0 where nothing
  /// happened.
  List<int> series(List<int> values, int last) => [
    for (var slot = last - StatsService.slots + 1; slot <= last; slot++)
      _index[slot % StatsService.slots] == slot
          ? values[slot % StatsService.slots]
          : 0,
  ];

  /// Nothing in progress and nothing since the slot [oldest].
  bool isIdle(int oldest) => uploads == 0 && downloads == 0 && _last < oldest;
}
