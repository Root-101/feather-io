import 'package:console/app_exporter.dart';

/// What the service is doing now: the last minutes in slots of a few seconds,
/// what is in progress and the last changes
class OverviewStatsModel {
  /// The seconds each value of the series covers
  final int slotSeconds;
  final int uploadsInProgress;
  final int downloadsInProgress;

  /// One value per slot, oldest first
  final List<int> bytesIn;
  final List<int> bytesOut;
  final List<int> requests;

  /// Newest first
  final List<ActivityEntryModel> activity;
  final ServiceInfoModel service;

  OverviewStatsModel({
    required this.slotSeconds,
    required this.uploadsInProgress,
    required this.downloadsInProgress,
    required this.bytesIn,
    required this.bytesOut,
    required this.requests,
    required this.activity,
    required this.service,
  });

  /// [series] per second instead of per slot
  List<double> perSecond(List<int> series) => [
    for (final value in series) value / slotSeconds,
  ];
}
