import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Left column of the *Buckets* section: search, create and the list
class BucketAdminList extends StatefulWidget {
  static const double width = 320;

  final BucketsState state;
  final BucketModel? selected;
  final ValueChanged<BucketModel> onSelected;

  const BucketAdminList({
    required this.state,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  @override
  State<BucketAdminList> createState() => _BucketAdminListState();
}

class _BucketAdminListState extends State<BucketAdminList> {
  final _searchController = TextEditingController();

  /// Searched text, in lowercase
  String _query = '';

  /// The list as shown. A drop must rebuild with the new order in its own
  /// frame, and the cubit's state only arrives a microtask later: without this
  /// copy the bucket jumps back to where it was for a frame
  late List<BucketModel> _buckets = widget.state.buckets;

  @override
  void didUpdateWidget(covariant BucketAdminList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state.buckets, widget.state.buckets)) {
      _buckets = widget.state.buckets;
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      _buckets = [..._buckets];
      _buckets.insert(newIndex, _buckets.removeAt(oldIndex));
    });
    context.read<BucketsCubit>().reorder(oldIndex, newIndex);
  }

  Widget _tile(BucketModel bucket, int index) => _BucketTile(
    bucket: bucket,
    index: _query.isEmpty ? index : null,
    selected: bucket.name == widget.selected?.name,
    onTap: () => widget.onSelected(bucket),
  );

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<BucketModel> get _filtered {
    if (_query.isEmpty) return _buckets;
    return _buckets
        .where((b) => b.name.toLowerCase().contains(_query))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final buckets = _filtered;
    return Container(
      width: BucketAdminList.width,
      color: app.colors.primary.background2,
      padding: EdgeInsets.all(app.dimensions.padding.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppTextSearchField(
                  controller: _searchController,
                  // filters the list already loaded: no wait
                  delay: 0,
                  onSearch: (value) =>
                      setState(() => _query = value.toLowerCase()),
                  hint: app.intl.buckets.searchHint,
                ),
              ),
              app.dimensions.padding.s.gap(),
              Tooltip(
                message: app.intl.buckets.create,
                child: PrimaryButton.svgIcon(
                  onPressed: () => BucketForm.navigator.create(context),
                  icon: app.assets.icons.actions.add,
                  backgroundColor: app.colors.palette.violet,
                  iconColor: app.colors.neutral.white,
                  buttonSize: 42,
                  iconSize: 18,
                ),
              ),
            ],
          ),
          app.dimensions.padding.l.gap(),
          Text(
            app.intl.bucketAdmin
                .count(count: widget.state.buckets.length)
                .toUpperCase(),
            style: app.textTheme.labelMedium?.copyWith(
              color: app.colors.primary.primaryFaded,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          app.dimensions.padding.s.gap(),
          Expanded(
            child: LoadingOverlay(
              visible: widget.state is BucketsSearchingState,
              overlayWidgetBuilder: LoadingOverlayStyles.table,
              disableBackButton: false,
              child: buckets.isEmpty && _query.isNotEmpty
                  ? Center(
                      child: Text(
                        app.intl.buckets.noMatch(query: _searchController.text),
                        textAlign: TextAlign.center,
                        style: app.textTheme.bodyMedium?.copyWith(
                          color: app.colors.neutral.grey3,
                        ),
                      ),
                    )
                  // Dragging a filtered list would be ambiguous: only the
                  // whole list can be reordered
                  : ReorderableListView.builder(
                      itemCount: buckets.length,
                      buildDefaultDragHandles: false,
                      onReorderItem: _reorder,
                      // The bucket being dragged, rounded like the tile (the
                      // default one is a square Material): only the tile,
                      // without the gap below it
                      proxyDecorator: (child, index, animation) => Align(
                        alignment: Alignment.topCenter,
                        child: Material(
                          elevation: 6,
                          color: app.colors.primary.background2,
                          borderRadius: app.dimensions.border.borderRadius.m,
                          child: _tile(buckets[index], index),
                        ),
                      ),
                      itemBuilder: (context, index) {
                        final bucket = buckets[index];
                        return Padding(
                          key: ValueKey(bucket.name),
                          padding: const EdgeInsets.only(bottom: 6),
                          child: _tile(bucket, index),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BucketTile extends StatelessWidget {
  final BucketModel bucket;

  /// Its index in the list, to drag it; null hides the handle
  final int? index;
  final bool selected;
  final VoidCallback onTap;

  const _BucketTile({
    required this.bucket,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: app.dimensions.border.borderRadius.m,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: app.dimensions.padding.m,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: selected
                ? app.colors.primary.background3
                : app.colors.neutral.transparent,
            borderRadius: app.dimensions.border.borderRadius.m,
            border: Border.all(
              color: selected
                  ? app.colors.primary.primaryFaded
                  : app.colors.neutral.transparent,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color:
                      bucket.uiColor ??
                      app.colors.primary.purple.withValues(alpha: 0.6),
                  borderRadius: app.dimensions.border.borderRadius.s,
                ),
                child: app.assets.icons.storage.bucket.build(
                  size: 20,
                  color: app.colors.neutral.white,
                ),
              ),
              app.dimensions.padding.m.gap(),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bucket.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: app.textTheme.bodyLarge?.copyWith(
                        fontWeight: selected ? FontWeight.bold : null,
                      ),
                    ),
                    Text(
                      app.intl.bucketAdmin.stats(
                        count: bucket.objectCount,
                        size: app.storageFormatter.formatSize(bucket.sizeBytes),
                      ),
                      style: app.textTheme.bodySmall?.copyWith(
                        color: selected
                            ? app.colors.neutral.grey2
                            : app.colors.neutral.grey3,
                      ),
                    ),
                  ],
                ),
              ),
              if (index != null) ...[
                app.dimensions.padding.s.gap(),
                ReorderableDragStartListener(
                  index: index!,
                  child: Tooltip(
                    message: app.intl.buckets.dragToReorder,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: app.assets.icons.actions.drag.build(
                        size: 18,
                        color: app.colors.neutral.grey3,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
