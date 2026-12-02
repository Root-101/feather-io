import 'package:console/app_exporter.dart';

/// What the service did in a range, and what it stores now
class OverviewHistoryModel {
  final OverviewRange range;
  final Duration step;

  /// Every period of the range, oldest first
  final List<OverviewPointModel> points;
  final OverviewCountersModel totals;
  final StorageStatsModel storage;

  OverviewHistoryModel({
    required this.range,
    required this.step,
    required this.points,
    required this.totals,
    required this.storage,
  });
}
