import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// What is stored now: the size and the objects of every bucket with the
/// biggest ones (each one filters the *Overview* by it), or of the one shown
class OverviewStorageCard extends StatelessWidget {
  /// Null while it loads
  final StorageStatsModel? storage;
  final ValueChanged<String> onBucketSelected;

  const OverviewStorageCard({
    required this.storage,
    required this.onBucketSelected,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final storage = this.storage;
    return OverviewCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OverviewCardTitle(app.intl.overview.storage),
          if (storage == null)
            const Expanded(
              child: OverviewPulse(
                child: OverviewStorageSkeleton(title: false),
              ),
            )
          else ...[
            app.dimensions.padding.xs.gap(),
            Text(
              app.storageFormatter.formatSize(storage.sizeBytes),
              style: app.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              _summary(storage),
              style: app.textTheme.bodySmall?.copyWith(
                color: app.colors.neutral.grey3,
              ),
            ),
            app.dimensions.padding.m.gap(),
            Expanded(
              child: ListView.separated(
                itemCount: storage.largest.length,
                separatorBuilder: (context, index) =>
                    app.dimensions.padding.s.gap(),
                itemBuilder: (context, index) => _BucketBar(
                  bucket: storage.largest[index],
                  // The first one is the biggest: the others against it
                  largest: storage.largest.first.sizeBytes,
                  onTap: () => onBucketSelected(storage.largest[index].name),
                ),
              ),
            ),
            app.dimensions.padding.s.gap(),
            OverviewDetailRow(
              label: app.intl.overview.pendingUploads,
              value: OverviewFormat.number(storage.pendingUploads),
            ),
          ],
        ],
      ),
    );
  }

  String _summary(StorageStatsModel storage) {
    final objects = app.intl.overview.objects(
      count: storage.objects,
      formatted: OverviewFormat.number(storage.objects),
    );
    // A single bucket has no list: only its objects
    return storage.largest.isEmpty
        ? objects
        : app.intl.overview.storageSummary(
            count: storage.buckets,
            objects: objects,
          );
  }
}

/// A bucket with its size as a bar against the biggest one
class _BucketBar extends StatelessWidget {
  final BucketSizeModel bucket;
  final int largest;
  final VoidCallback onTap;

  const _BucketBar({
    required this.bucket,
    required this.largest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: app.dimensions.border.borderRadius.xs,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  bucket.name,
                  overflow: TextOverflow.ellipsis,
                  style: app.textTheme.bodySmall,
                ),
              ),
              app.dimensions.padding.s.gap(),
              Text(
                app.storageFormatter.formatSize(bucket.sizeBytes),
                style: app.textTheme.bodySmall?.copyWith(
                  color: app.colors.neutral.grey3,
                ),
              ),
            ],
          ),
          app.dimensions.padding.xs.gap(),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: largest == 0 ? 0 : bucket.sizeBytes / largest,
              minHeight: 4,
              backgroundColor: app.colors.primary.background3,
              color: app.colors.neutral.grey4,
            ),
          ),
        ],
      ),
    );
  }
}
