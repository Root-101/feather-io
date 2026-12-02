import 'dart:math';

import 'package:console/app_exporter.dart';
import 'package:intl/intl.dart';

/// How the *Overview* writes its numbers, in the language of the app
abstract final class OverviewFormat {
  /// `48,210` (`48.210` in Spanish)
  static String number(num value) =>
      NumberFormat.decimalPattern().format(value);

  /// [bytesPerSecond] as its number and its unit (`12.3`, `MB/s`), with three
  /// significant digits so it fits a tile whatever its size: `3.06`, `42.6`,
  /// `205`
  static (String, String) rate(double bytesPerSecond) {
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytesPerSecond;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final pattern = unit == 0 || value >= 100
        ? '#,##0'
        : value >= 10
        ? '0.0'
        : '0.00';
    return (
      NumberFormat(pattern).format(value),
      app.intl.overview.perSecond(unit: units[unit]),
    );
  }

  /// [perSecond] requests: one decimal below 10, none above
  static String requests(double perSecond) =>
      NumberFormat(perSecond < 10 ? '0.#' : '#,##0').format(perSecond);

  /// How long ago [date] was, in the biggest unit that fits
  static String age(DateTime date, {DateTime? now}) {
    final elapsed = (now ?? DateTime.now()).difference(date);
    final seconds = max(0, elapsed.inSeconds);
    if (seconds < 60) return app.intl.overview.secondsAgo(count: seconds);
    if (elapsed.inMinutes < 60) {
      return app.intl.overview.minutesAgo(count: elapsed.inMinutes);
    }
    if (elapsed.inHours < 24) {
      return app.intl.overview.hoursAgo(count: elapsed.inHours);
    }
    return app.intl.overview.daysAgo(count: elapsed.inDays);
  }

  /// `12 d 4 h`, `4 h 12 min` or `12 min`
  static String uptime(Duration uptime) {
    if (uptime.inDays > 0) {
      return app.intl.overview.uptimeDays(
        days: uptime.inDays,
        hours: uptime.inHours % 24,
      );
    }
    if (uptime.inHours > 0) {
      return app.intl.overview.uptimeHours(
        hours: uptime.inHours,
        minutes: uptime.inMinutes % 60,
      );
    }
    return app.intl.overview.uptimeMinutes(minutes: uptime.inMinutes);
  }

  /// The top of an axis that holds [maxBytes]: 1.5, 3, 6 or 12 times a power
  /// of ten of its unit (`3 MB`, `150 KB`), so its thirds are round numbers
  static double axisTop(int maxBytes) {
    if (maxBytes <= 0) return 3 * 1024 * 1024;
    var unit = 1024.0;
    while (maxBytes >= unit * 1024 && unit < 1024 * 1024 * 1024) {
      unit *= 1024;
    }
    final value = maxBytes / unit;
    final magnitude = pow(10, (log(value) / ln10).floor()).toDouble();
    final step = const [
      1.5,
      3.0,
      6.0,
      12.0,
    ].firstWhere((step) => step * magnitude >= value, orElse: () => 12);
    return step * magnitude * unit;
  }
}
