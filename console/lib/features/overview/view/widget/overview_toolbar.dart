import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// The bar of the *Overview*: which bucket, whether it is live, and the range
class OverviewToolbar extends StatelessWidget {
  /// The bucket shown; null for every bucket
  final String? bucket;
  final List<BucketModel> buckets;
  final OverviewRange range;
  final bool live;
  final ValueChanged<String?> onBucketChanged;
  final ValueChanged<OverviewRange> onRangeChanged;

  const OverviewToolbar({
    required this.bucket,
    required this.buckets,
    required this.range,
    required this.live,
    required this.onBucketChanged,
    required this.onRangeChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          _BucketSelector(
            bucket: bucket,
            buckets: buckets,
            onChanged: onBucketChanged,
          ),
          app.dimensions.padding.l.gap(),
          _LiveBadge(live: live),
          app.dimensions.padding.s.gap(),
          // Takes what is left, so the range sits at the right edge
          Expanded(
            child: Text(
              live
                  ? app.intl.overview.liveNote(
                      seconds: OverviewCubit.statsEvery.inSeconds,
                    )
                  : app.intl.overview.offlineNote,
              overflow: TextOverflow.ellipsis,
              style: app.textTheme.bodySmall?.copyWith(
                color: app.colors.neutral.grey3,
              ),
            ),
          ),
          app.dimensions.padding.l.gap(),
          _RangeSelector(range: range, onChanged: onRangeChanged),
        ],
      ),
    );
  }
}

/// The bucket shown, as a menu with every bucket first
class _BucketSelector extends StatelessWidget {
  static const double _width = 240;

  /// The value of "every bucket" in the menu: no bucket has an empty name
  static const String _all = '';

  final String? bucket;
  final List<BucketModel> buckets;
  final ValueChanged<String?> onChanged;

  const _BucketSelector({
    required this.bucket,
    required this.buckets,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: app.intl.overview.bucket,
      position: PopupMenuPosition.under,
      color: app.colors.primary.background3,
      constraints: const BoxConstraints(
        minWidth: _width,
        maxWidth: _width,
        maxHeight: 360,
      ),
      onSelected: (name) => onChanged(name == _all ? null : name),
      itemBuilder: (context) => [
        _item(_all, app.intl.overview.allBuckets),
        for (final bucket in buckets) _item(bucket.name, bucket.name),
      ],
      child: Container(
        width: _width,
        height: 42,
        padding: EdgeInsets.symmetric(horizontal: app.dimensions.padding.m),
        decoration: BoxDecoration(
          color: app.colors.primary.backgroundForm,
          border: Border.all(color: app.colors.neutral.grey3),
          borderRadius: app.dimensions.border.borderRadius.s,
        ),
        child: Row(
          children: [
            app.assets.icons.storage.bucket.build(
              size: 18,
              color: app.colors.neutral.grey3,
            ),
            app.dimensions.padding.s.gap(),
            Expanded(
              child: Text(
                bucket ?? app.intl.overview.allBuckets,
                overflow: TextOverflow.ellipsis,
                style: app.textTheme.bodyMedium,
              ),
            ),
            // The chevron pointing down
            RotatedBox(
              quarterTurns: 1,
              child: app.assets.icons.navigation.right.build(
                size: 14,
                color: app.colors.neutral.grey3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _item(String value, String label) {
    final selected = value == (bucket ?? _all);
    return PopupMenuItem(
      value: value,
      height: 40,
      child: Text(
        label,
        overflow: TextOverflow.ellipsis,
        style: app.textTheme.bodyMedium?.copyWith(
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
    );
  }
}

/// *Live* in green while the service answers; *No connection* in grey when
/// the last request failed
class _LiveBadge extends StatelessWidget {
  final bool live;

  const _LiveBadge({required this.live});

  @override
  Widget build(BuildContext context) {
    final color = live ? app.colors.primary.green : app.colors.neutral.grey3;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: app.dimensions.padding.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: live
            ? app.colors.primary.greenAction.withValues(alpha: 0.25)
            : app.colors.primary.background3,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          6.0.gap(),
          Text(
            live ? app.intl.overview.live : app.intl.overview.offline,
            style: app.textTheme.bodySmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// The range of the history, as a row of segments
class _RangeSelector extends StatelessWidget {
  final OverviewRange range;
  final ValueChanged<OverviewRange> onChanged;

  const _RangeSelector({required this.range, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: app.intl.overview.range,
      container: true,
      child: Container(
        height: 42,
        padding: EdgeInsets.all(app.dimensions.padding.xs),
        decoration: BoxDecoration(
          color: app.colors.primary.background3,
          borderRadius: app.dimensions.border.borderRadius.m,
          border: Border.all(color: app.colors.neutral.grey5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in OverviewRange.values) ...[
              if (option != OverviewRange.values.first)
                app.dimensions.padding.xs.gap(),
              _segment(option),
            ],
          ],
        ),
      ),
    );
  }

  Widget _segment(OverviewRange option) {
    final selected = option == range;
    return AppFocusRing(
      child: InkWell(
        onTap: () => onChanged(option),
        borderRadius: app.dimensions.border.borderRadius.s,
        child: Semantics(
          selected: selected,
          button: true,
          child: Container(
            height: 34,
            constraints: const BoxConstraints(minWidth: 56),
            padding: EdgeInsets.symmetric(horizontal: app.dimensions.padding.m),
            decoration: BoxDecoration(
              color: selected
                  ? app.colors.primary.purple
                  : app.colors.neutral.transparent,
              borderRadius: app.dimensions.border.borderRadius.s,
            ),
            alignment: Alignment.center,
            child: Text(
              option.label,
              style: app.textTheme.bodyMedium?.copyWith(
                color: selected
                    ? app.colors.neutral.white
                    : app.colors.neutral.grey3,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension OverviewRangeTexts on OverviewRange {
  /// `24 h`: the segment of the selector
  String get label => switch (this) {
    OverviewRange.hour => app.intl.overview.ranges.hour,
    OverviewRange.day => app.intl.overview.ranges.day,
    OverviewRange.week => app.intl.overview.ranges.week,
    OverviewRange.month => app.intl.overview.ranges.month,
  };

  /// `Last 24 hours`: next to the title of the chart
  String get title => switch (this) {
    OverviewRange.hour => app.intl.overview.lastRanges.hour,
    OverviewRange.day => app.intl.overview.lastRanges.day,
    OverviewRange.week => app.intl.overview.lastRanges.week,
    OverviewRange.month => app.intl.overview.lastRanges.month,
  };
}
