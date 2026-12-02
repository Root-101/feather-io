/// How long a row of the `stats` table covers.
enum StatsResolution {
  minute(60),
  hour(3600);

  final int seconds;

  const StatsResolution(this.seconds);
}

/// What happened in a period: the counters of a row of the `stats` table, of a
/// point of the chart and of what is not saved yet.
class StatsCounters {
  /// Objects uploaded (a multipart upload counts once, when it is completed).
  int uploads;
  int bytesIn;

  /// Objects and zips downloaded.
  int downloads;
  int bytesOut;

  /// Objects deleted.
  int deletes;
  int requests;

  /// Responses 4xx and 5xx.
  int errors;

  StatsCounters({
    this.uploads = 0,
    this.bytesIn = 0,
    this.downloads = 0,
    this.bytesOut = 0,
    this.deletes = 0,
    this.requests = 0,
    this.errors = 0,
  });

  void add(StatsCounters other) {
    uploads += other.uploads;
    bytesIn += other.bytesIn;
    downloads += other.downloads;
    bytesOut += other.bytesOut;
    deletes += other.deletes;
    requests += other.requests;
    errors += other.errors;
  }

  Map<String, Object?> toJson() => {
    'uploads': uploads,
    'bytes_in': bytesIn,
    'downloads': downloads,
    'bytes_out': bytesOut,
    'deletes': deletes,
    'requests': requests,
    'errors': errors,
  };
}
