/// Age of the last modification
enum ObjectDateFilter {
  last24Hours('last_24_hours'),
  last7Days('last_7_days'),
  last30Days('last_30_days'),
  older('older');

  /// Its value in `?date=`, in the URL and on the service
  final String param;

  const ObjectDateFilter(this.param);
}
