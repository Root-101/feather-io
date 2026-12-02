import 'dart:math';

import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// What is happening now: uploads and downloads in progress, and what came
/// in, went out and was asked in the last slot, each with its last 5 minutes
class OverviewTiles extends StatelessWidget {
  static const double height = 96;

  final OverviewStatsModel stats;

  const OverviewTiles({required this.stats, super.key});

  @override
  Widget build(BuildContext context) {
    final incoming = stats.perSecond(stats.bytesIn);
    final outgoing = stats.perSecond(stats.bytesOut);
    final requests = stats.perSecond(stats.requests);
    final (inValue, inUnit) = OverviewFormat.rate(incoming.lastOrNull ?? 0);
    final (outValue, outUnit) = OverviewFormat.rate(outgoing.lastOrNull ?? 0);

    String peakRate(List<double> series) {
      final (value, unit) = OverviewFormat.rate(series.fold(0, max));
      return app.intl.overview.peak(value: '$value $unit');
    }

    final tiles = [
      _Tile(
        label: app.intl.overview.uploadsInProgress,
        value: OverviewFormat.number(stats.uploadsInProgress),
      ),
      _Tile(
        label: app.intl.overview.downloadsInProgress,
        value: OverviewFormat.number(stats.downloadsInProgress),
      ),
      _Tile(
        label: app.intl.overview.incoming,
        value: inValue,
        unit: inUnit,
        note: peakRate(incoming),
        series: incoming,
        color: app.colors.chart.incoming,
        swatch: true,
      ),
      _Tile(
        label: app.intl.overview.outgoing,
        value: outValue,
        unit: outUnit,
        note: peakRate(outgoing),
        series: outgoing,
        color: app.colors.chart.outgoing,
        swatch: true,
      ),
      _Tile(
        label: app.intl.overview.requests,
        value: OverviewFormat.requests(requests.lastOrNull ?? 0),
        unit: app.intl.overview.requestsPerSecond,
        note: app.intl.overview.peak(
          value: OverviewFormat.requests(requests.fold(0, max)),
        ),
        series: requests,
        color: app.colors.neutral.grey3,
      ),
    ];
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final tile in tiles) ...[
            if (tile != tiles.first) app.dimensions.padding.l.gap(),
            Expanded(child: tile),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;

  /// Under the value (`Peak 48.2 MB/s`)
  final String? note;

  /// The last minutes, drawn on the right
  final List<double>? series;
  final Color? color;

  /// Whether the label carries the mark of its series (the same color as its
  /// line in the chart below)
  final bool swatch;

  const _Tile({
    required this.label,
    required this.value,
    this.unit,
    this.note,
    this.series,
    this.color,
    this.swatch = false,
  });

  @override
  Widget build(BuildContext context) {
    final muted = app.textTheme.bodySmall?.copyWith(
      color: app.colors.neutral.grey3,
    );
    return OverviewCard(
      padding: EdgeInsets.symmetric(
        horizontal: app.dimensions.padding.l,
        vertical: app.dimensions.padding.m,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    if (swatch) ...[OverviewSwatch(color!), 6.0.gap()],
                    Flexible(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      ),
                    ),
                  ],
                ),
                // In a narrow tile the value shrinks: it is never cut
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        value,
                        style: app.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (unit != null) ...[
                        6.0.gap(),
                        Text(
                          unit!,
                          style: app.textTheme.bodyMedium?.copyWith(
                            color: app.colors.neutral.grey3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Text(note ?? '', overflow: TextOverflow.ellipsis, style: muted),
              ],
            ),
          ),
          if (series != null) ...[
            app.dimensions.padding.m.gap(),
            Semantics(
              label: app.intl.overview.lastMinutes(name: label),
              child: CustomPaint(
                size: const Size(96, 40),
                painter: _SparklinePainter(series!, color!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A line of [values] scaled to its own maximum, without axes
class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _SparklinePainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final top = values.fold(0.0, max);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i / (values.length - 1) * size.width;
      // 2 px of air above and below, for the stroke
      final y = top == 0
          ? size.height - 2
          : size.height - 2 - values[i] / top * (size.height - 4);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.values != values || old.color != color;
}
