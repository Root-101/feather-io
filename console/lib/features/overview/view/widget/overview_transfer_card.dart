import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// The history of the range: its totals and the chart of what was uploaded
/// and downloaded
class OverviewTransferCard extends StatelessWidget {
  final OverviewRange range;

  /// Null while the range loads
  final OverviewHistoryModel? history;

  const OverviewTransferCard({
    required this.range,
    required this.history,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final history = this.history;
    return OverviewCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              OverviewCardTitle(app.intl.overview.transfer),
              app.dimensions.padding.s.gap(),
              Text(
                range.title,
                style: app.textTheme.bodySmall?.copyWith(
                  color: app.colors.neutral.grey3,
                ),
              ),
            ],
          ),
          app.dimensions.padding.m.gap(),
          if (history == null)
            const Expanded(
              child: OverviewPulse(
                child: OverviewTransferSkeleton(title: false),
              ),
            )
          else ...[
            _totals(history.totals),
            app.dimensions.padding.m.gap(),
            Expanded(child: OverviewChart(history: history)),
          ],
        ],
      ),
    );
  }

  Widget _totals(OverviewCountersModel totals) {
    final intl = app.intl.overview;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _Total(
            label: intl.uploaded,
            value: app.storageFormatter.formatSize(totals.bytesIn),
            note: intl.objects(
              count: totals.uploads,
              formatted: OverviewFormat.number(totals.uploads),
            ),
            color: app.colors.chart.incoming,
          ),
        ),
        Expanded(
          child: _Total(
            label: intl.downloaded,
            value: app.storageFormatter.formatSize(totals.bytesOut),
            note: intl.downloads(
              count: totals.downloads,
              formatted: OverviewFormat.number(totals.downloads),
            ),
            color: app.colors.chart.outgoing,
          ),
        ),
        Expanded(
          child: _Total(
            label: intl.deleted,
            value: OverviewFormat.number(totals.deletes),
            note: intl.objectsUnit(count: totals.deletes),
          ),
        ),
        Expanded(
          child: _Total(
            label: intl.errors,
            value: OverviewFormat.number(totals.errors),
            note: intl.ofRequests(
              count: totals.requests,
              formatted: OverviewFormat.number(totals.requests),
            ),
          ),
        ),
      ],
    );
  }
}

/// A total of the range. With a [color] it is also the legend of its line
class _Total extends StatelessWidget {
  final String label;
  final String value;
  final String note;
  final Color? color;

  const _Total({
    required this.label,
    required this.value,
    required this.note,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final muted = app.textTheme.bodySmall?.copyWith(
      color: app.colors.neutral.grey3,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (color != null) ...[OverviewSwatch(color!), 6.0.gap()],
            Flexible(
              child: Text(label, overflow: TextOverflow.ellipsis, style: muted),
            ),
          ],
        ),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: app.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(note, overflow: TextOverflow.ellipsis, style: muted),
      ],
    );
  }
}
