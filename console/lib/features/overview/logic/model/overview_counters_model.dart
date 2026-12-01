/// What happened in a period: of a point of the chart or of the whole range
class OverviewCountersModel {
  final int uploads;
  final int bytesIn;
  final int downloads;
  final int bytesOut;
  final int deletes;
  final int requests;

  /// Responses 4xx and 5xx
  final int errors;

  const OverviewCountersModel({
    this.uploads = 0,
    this.bytesIn = 0,
    this.downloads = 0,
    this.bytesOut = 0,
    this.deletes = 0,
    this.requests = 0,
    this.errors = 0,
  });

  bool get isEmpty => requests == 0 && bytesIn == 0 && bytesOut == 0;
}
