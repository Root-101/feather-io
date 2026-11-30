import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_datagrid/datagrid.dart';

class BucketsTableDatasource extends StatefulWidget {
  final BucketsState state;
  final TextEditingController searchController;
  final List<BucketModel> filteredBuckets;
  final Function(BucketModel) onSelected;
  final Function(BucketModel bucket, Rect anchor) onShowOptions;

  /// A header was clicked: the next order (the service sorts the list)
  final ValueChanged<BucketSort> onSortChanged;

  const BucketsTableDatasource({
    required this.state,
    required this.searchController,
    required this.filteredBuckets,
    required this.onSelected,
    required this.onShowOptions,
    required this.onSortChanged,
    super.key,
  });

  @override
  State<BucketsTableDatasource> createState() => _BucketsTableDatasourceState();
}

class _BucketsTableDatasourceState extends State<BucketsTableDatasource> {
  Map<String, double?> columnWidths = {
    'name': null,
    'objects': null,
    'size': null,
    'created_at': null,
    'actions': null,
  };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;

        final nameWidth = totalWidth * 0.4;
        final objectsWidth = totalWidth * 0.15;
        final sizeWidth = totalWidth * 0.2;
        final actionsWidth = 50.0;

        final createdAtWidth =
            (totalWidth - (nameWidth + objectsWidth + sizeWidth + actionsWidth))
                .clamp(130.0, totalWidth);

        final sort = widget.state.sort;

        // Clicking it sorts by its column: ascending, descending, then the
        // manual order again. The arrow marks the active one
        Widget header(String text, BucketSortColumn column) {
          final active = sort.column == column;
          return Tooltip(
            message: app.intl.buckets.sortBy(column: text),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onSortChanged(sort.next(column)),
                child: Padding(
                  padding: EdgeInsets.all(app.dimensions.padding.s),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          text,
                          overflow: TextOverflow.ellipsis,
                          style: app.textTheme.bodyLarge!.copyWith(
                            color: active
                                ? app.colors.neutral.white
                                : app.colors.neutral.grey3,
                          ),
                        ),
                      ),
                      if (active) ...[
                        app.dimensions.padding.xs.gap(),
                        RotatedBox(
                          quarterTurns: sort.ascending ? 0 : 2,
                          child: app.assets.icons.navigation.up.build(
                            size: 14,
                            color: app.colors.neutral.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        if (widget.filteredBuckets.isEmpty &&
            widget.state is BucketsSearchOkState) {
          return NoDataPage(
            title: widget.searchController.text.isEmpty
                ? app.intl.buckets.empty
                : app.intl.buckets.noMatch(query: widget.searchController.text),
          );
        }

        _BucketsDataSource dataSource = _BucketsDataSource(
          buckets: widget.filteredBuckets,
          onRowTap: widget.onSelected,
          onShowOptions: widget.onShowOptions,
        );

        return Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: app.colors.neutral.grey5, width: 0.5),
              right: BorderSide(color: app.colors.neutral.grey5, width: 0.5),
              bottom: BorderSide(color: app.colors.neutral.grey5, width: 0.5),
            ),
          ),
          child: SfDataGrid(
            source: dataSource,
            headerRowHeight: 42,
            rowHeight: 42,
            selectionMode: SelectionMode.single,
            navigationMode: GridNavigationMode.row,
            allowColumnsResizing: true,
            onColumnResizeUpdate: (details) {
              setState(() {
                columnWidths[details.column.columnName] = details.width;

                // Resizing any column that is NOT last_modified adjusts
                // last_modified so the table doesn't shrink.
                final othersWidth =
                    (columnWidths['name'] ?? nameWidth) +
                    (columnWidths['objects'] ?? objectsWidth) +
                    (columnWidths['size'] ?? sizeWidth) +
                    (columnWidths['actions'] ?? actionsWidth);

                columnWidths['created_at'] = (totalWidth - othersWidth).clamp(
                  150.0,
                  totalWidth,
                );
              });
              return true;
            },
            columns: [
              GridColumn(
                columnName: 'bucket',
                width: 0,
                minimumWidth: 0,
                label: const SizedBox.shrink(),
              ),
              GridColumn(
                columnName: 'name',
                width: columnWidths['name'] ?? nameWidth,
                minimumWidth: 150,
                label: header(app.intl.common.name, BucketSortColumn.name),
              ),
              GridColumn(
                columnName: 'objects',
                width: columnWidths['objects'] ?? objectsWidth,
                minimumWidth: 100,
                label: header(
                  app.intl.common.objects,
                  BucketSortColumn.objects,
                ),
              ),
              GridColumn(
                columnName: 'size',
                width: columnWidths['size'] ?? sizeWidth,
                minimumWidth: 100,
                label: header(app.intl.common.size, BucketSortColumn.size),
              ),
              GridColumn(
                columnName: 'created_at',
                width: columnWidths['created_at'] ?? createdAtWidth,
                minimumWidth: 150,
                label: header(
                  app.intl.common.createdAt,
                  BucketSortColumn.createdAt,
                ),
              ),
              GridColumn(
                columnName: 'actions',
                width: actionsWidth,
                label: const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BucketsDataSource extends DataGridSource {
  final List<BucketModel> buckets;
  final void Function(BucketModel bucket) onRowTap;
  final void Function(BucketModel bucket, Rect anchor) onShowOptions;

  final ValueNotifier<BucketModel?> hoveredBucket = ValueNotifier(null);

  _BucketsDataSource({
    required this.buckets,
    required this.onRowTap,
    required this.onShowOptions,
  }) {
    _rows = buckets.map(_buildRow).toList();
  }

  late final List<DataGridRow> _rows;

  @override
  List<DataGridRow> get rows => _rows;

  @override
  DataGridRowAdapter buildRow(DataGridRow row) {
    final bucket = row.getCells()[0].value as BucketModel;

    return DataGridRowAdapter(
      cells: row.getCells().map<Widget>((cell) {
        final bool isActions = cell.columnName == 'actions';

        Widget content;

        if (isActions) {
          content = ValueListenableBuilder<BucketModel?>(
            valueListenable: hoveredBucket,
            builder: (context, hovered, _) {
              final isHovered = hovered == bucket;
              return Opacity(
                opacity: isHovered ? 1.0 : 0.0,
                child: Center(
                  child: Builder(
                    builder: (context) {
                      return IconButton(
                        icon: app.assets.icons.actions.more.build(
                          size: 18,
                          color: app.colors.neutral.grey2,
                        ),
                        onPressed: isHovered
                            ? () {
                                final box =
                                    context.findRenderObject() as RenderBox;
                                onShowOptions(
                                  bucket,
                                  box.localToGlobal(Offset.zero) & box.size,
                                );
                              }
                            : null,
                        padding: const EdgeInsets.all(4.0),
                        constraints: const BoxConstraints(),
                      );
                    },
                  ),
                ),
              );
            },
          );
        } else {
          final bool isName = cell.columnName == 'name';
          content = Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ValueListenableBuilder<BucketModel?>(
                valueListenable: hoveredBucket,
                builder: (context, hovered, _) => Text(
                  cell.value.toString(),
                  style: app.textTheme.bodyMedium?.copyWith(
                    color: app.colors.neutral.white,
                    // the name of the row under the mouse, like a link
                    decoration: isName && hovered == bucket
                        ? TextDecoration.underline
                        : null,
                  ),
                ),
              ),
            ),
          );
        }

        return MouseRegion(
          onEnter: (_) => hoveredBucket.value = bucket,
          onExit: (_) => hoveredBucket.value = null,
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onRowTap(bucket),
            onSecondaryTapDown: (d) =>
                onShowOptions(bucket, d.globalPosition & Size.zero),
            child: content,
          ),
        );
      }).toList(),
    );
  }

  DataGridRow _buildRow(BucketModel bucket) {
    return DataGridRow(
      cells: [
        DataGridCell<BucketModel>(columnName: 'bucket', value: bucket),
        DataGridCell<String>(columnName: 'name', value: bucket.name),
        DataGridCell<int>(columnName: 'objects', value: bucket.objectCount),
        DataGridCell<String>(
          columnName: 'size',
          value: app.storageFormatter.formatSize(bucket.sizeBytes),
        ),
        DataGridCell<String>(
          columnName: 'created_at',
          value: app.dateFormatter.l.format(bucket.creationDate),
        ),
        DataGridCell<BucketModel>(columnName: 'actions', value: bucket),
      ],
    );
  }
}
