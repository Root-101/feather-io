/// The ranges of the history: the `?range=` of the service and of the URL
enum OverviewRange {
  hour('1h'),
  day('24h'),
  week('7d'),
  month('30d');

  final String param;

  const OverviewRange(this.param);

  /// The one of [param]; an unknown or missing one is the last 24 hours
  static OverviewRange fromParam(String? param) =>
      values.where((range) => range.param == param).firstOrNull ?? day;
}
