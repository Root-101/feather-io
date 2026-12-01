import 'package:console/app_exporter.dart';

/// A period of the chart
class OverviewPointModel {
  final DateTime start;
  final OverviewCountersModel counters;

  OverviewPointModel({required this.start, required this.counters});
}
