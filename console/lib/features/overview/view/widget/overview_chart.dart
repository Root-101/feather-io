import 'dart:math';

import 'package:console/app_exporter.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// What was uploaded and downloaded in each period of the range: two lines on
/// one axis of bytes. The pointer shows the values of the period under it
class OverviewChart extends StatefulWidget {
  final OverviewHistoryModel history;

  const OverviewChart({required this.history, super.key});

  @override
  State<OverviewChart> createState() => _OverviewChartState();
}

class _OverviewChartState extends State<OverviewChart> {
  static const double _axisWidth = 72;
  static const double _labelsHeight = 20;

  /// The point under the pointer
  int? _hovered;

  List<OverviewPointModel> get _points => widget.history.points;

  /// The format of a period: its hour within a day, its day beyond
  DateFormat _format({required bool tooltip}) => switch (widget.history.range) {
    OverviewRange.hour || OverviewRange.day => DateFormat.Hm(),
    OverviewRange.week =>
      tooltip ? DateFormat('EEE d, HH:mm') : DateFormat('EEE d'),
    OverviewRange.month =>
      tooltip ? DateFormat('d MMM, HH:mm') : DateFormat('d MMM'),
  };

  @override
  Widget build(BuildContext context) {
    final points = _points;
    final highest = points.fold(
      0,
      (top, point) =>
          max(top, max(point.counters.bytesIn, point.counters.bytesOut)),
    );
    final top = OverviewFormat.axisTop(highest);
    final labels = app.textTheme.labelSmall?.copyWith(
      color: app.colors.neutral.grey3,
    );
    final hovered = _hovered != null && _hovered! < points.length
        ? _hovered
        : null;

    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _axisWidth,
                child: Padding(
                  padding: EdgeInsets.only(right: app.dimensions.padding.s),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final value in [top, top * 2 / 3, top / 3, 0.0])
                        Text(
                          app.storageFormatter.formatSize(value.round()),
                          style: labels,
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return MouseRegion(
                      onHover: (event) => setState(() {
                        _hovered = points.length < 2
                            ? null
                            : (event.localPosition.dx /
                                      width *
                                      (points.length - 1))
                                  .round()
                                  .clamp(0, points.length - 1);
                      }),
                      onExit: (_) => setState(() => _hovered = null),
                      child: Semantics(
                        label: app.intl.overview.chart,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _ChartPainter(
                                  points: points,
                                  top: top,
                                  hovered: hovered,
                                  incoming: app.colors.chart.incoming,
                                  outgoing: app.colors.chart.outgoing,
                                  grid: app.colors.neutral.white.withValues(
                                    alpha: 0.08,
                                  ),
                                  axis: app.colors.neutral.grey5,
                                  cursor: app.colors.neutral.grey4,
                                  surface: app.colors.primary.background2,
                                ),
                              ),
                            ),
                            if (highest == 0)
                              Center(
                                child: Text(
                                  app.intl.overview.noActivity,
                                  style: app.textTheme.bodyMedium?.copyWith(
                                    color: app.colors.neutral.grey3,
                                  ),
                                ),
                              ),
                            if (hovered != null)
                              _tooltip(points[hovered], hovered, width),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: _labelsHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: _axisWidth, top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (points.isNotEmpty)
                  for (var tick = 0; tick < 5; tick++)
                    Text(
                      _format(tooltip: false).format(
                        points[(tick * (points.length - 1) / 4).round()].start,
                      ),
                      style: labels,
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The values of [point], next to the cursor: on its right in the left half
  /// of the chart and on its left in the other
  Widget _tooltip(OverviewPointModel point, int index, double width) {
    const gap = 12.0;
    final x = index / (_points.length - 1) * width;
    final onRight = x < width / 2;
    return Positioned(
      top: 4,
      left: onRight ? x + gap : null,
      right: onRight ? null : width - x + gap,
      child: IgnorePointer(
        child: Container(
          constraints: const BoxConstraints(minWidth: 170),
          padding: EdgeInsets.symmetric(
            horizontal: app.dimensions.padding.m,
            vertical: app.dimensions.padding.s,
          ),
          decoration: BoxDecoration(
            color: app.colors.primary.background3,
            borderRadius: app.dimensions.border.borderRadius.s,
            boxShadow: [
              BoxShadow(
                color: app.colors.neutral.black.withValues(alpha: 0.45),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: IntrinsicWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _format(tooltip: true).format(point.start),
                  style: app.textTheme.bodySmall?.copyWith(
                    color: app.colors.neutral.grey3,
                  ),
                ),
                app.dimensions.padding.xs.gap(),
                _tooltipRow(
                  app.colors.chart.incoming,
                  app.intl.overview.uploaded,
                  point.counters.bytesIn,
                ),
                app.dimensions.padding.xs.gap(),
                _tooltipRow(
                  app.colors.chart.outgoing,
                  app.intl.overview.downloaded,
                  point.counters.bytesOut,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tooltipRow(Color color, String label, int bytes) {
    return Row(
      children: [
        OverviewSwatch(color),
        app.dimensions.padding.s.gap(),
        Expanded(
          child: Text(
            label,
            style: app.textTheme.bodySmall?.copyWith(
              color: app.colors.neutral.grey2,
            ),
          ),
        ),
        app.dimensions.padding.l.gap(),
        Text(
          app.storageFormatter.formatSize(bytes),
          style: app.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<OverviewPointModel> points;

  /// The bytes of the top of the axis
  final double top;
  final int? hovered;
  final Color incoming;
  final Color outgoing;
  final Color grid;
  final Color axis;
  final Color cursor;

  /// What is behind the chart: the ring of the hovered marks
  final Color surface;

  _ChartPainter({
    required this.points,
    required this.top,
    required this.hovered,
    required this.incoming,
    required this.outgoing,
    required this.grid,
    required this.axis,
    required this.cursor,
    required this.surface,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    // The thirds of the axis, and its base
    for (final third in [0, 1, 2]) {
      final y = size.height * third / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line..color = grid);
    }
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      line..color = axis,
    );
    if (points.length < 2) return;

    Offset at(int index, int bytes) => Offset(
      index / (points.length - 1) * size.width,
      size.height - bytes / top * size.height,
    );
    void series(Color color, int Function(OverviewCountersModel) value) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final point = at(i, value(points[i].counters));
        i == 0
            ? path.moveTo(point.dx, point.dy)
            : path.lineTo(point.dx, point.dy);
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

    series(outgoing, (counters) => counters.bytesOut);
    series(incoming, (counters) => counters.bytesIn);

    final index = hovered;
    if (index == null) return;
    final x = index / (points.length - 1) * size.width;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), line..color = cursor);
    for (final (color, bytes) in [
      (outgoing, points[index].counters.bytesOut),
      (incoming, points[index].counters.bytesIn),
    ]) {
      final center = at(index, bytes);
      canvas
        ..drawCircle(center, 6, Paint()..color = surface)
        ..drawCircle(center, 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.points != points || old.top != top || old.hovered != hovered;
}
