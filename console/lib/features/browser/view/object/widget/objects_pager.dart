import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// Footer of the object list: rows per page and *‹ Page X of N ›*
class ObjectsPager extends StatelessWidget {
  final BrowserSearchState state;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onPageSizeChanged;

  const ObjectsPager({
    required this.state,
    required this.onPrevious,
    required this.onNext,
    required this.onPageSizeChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final busy = state is! BrowserSearchOkState;
    final totalPages = state.totalPages;
    return Container(
      height: 52,
      padding: EdgeInsets.symmetric(horizontal: app.dimensions.padding.l),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: app.colors.neutral.grey5, width: 0.5),
          right: BorderSide(color: app.colors.neutral.grey5, width: 0.5),
          top: BorderSide(color: app.colors.neutral.grey5),
          bottom: BorderSide(color: app.colors.neutral.grey5, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          const Spacer(),
          Text(
            app.intl.objects.pageSize,
            style: app.textTheme.bodyMedium?.copyWith(
              color: app.colors.neutral.grey2,
            ),
          ),
          app.dimensions.padding.m.gap(),
          DropdownButton<int>(
            value: state.pageSize,
            isDense: true,
            dropdownColor: app.colors.primary.background2,
            style: app.textTheme.bodyMedium,
            onChanged: busy
                ? null
                : (size) {
                    if (size != null) onPageSizeChanged(size);
                  },
            items: [
              for (final size in BrowserPagination.pageSizes)
                DropdownMenuItem(value: size, child: Text('$size')),
            ],
          ),
          (2 * app.dimensions.padding.l).gap(),
          IconButton(
            tooltip: app.intl.objects.previousPage,
            onPressed: !busy && state.canGoPrevious ? onPrevious : null,
            icon: app.assets.icons.navigation.left.build(
              size: 18,
              color: !busy && state.canGoPrevious
                  ? app.colors.neutral.grey2
                  : app.colors.neutral.grey5,
            ),
          ),
          SizedBox(
            width: 120,
            child: Text(
              app.intl.objects.pageOf(
                page: state.pageIndex + 1,
                total: totalPages,
              ),
              textAlign: TextAlign.center,
              style: app.textTheme.bodyMedium,
            ),
          ),
          IconButton(
            tooltip: app.intl.objects.nextPage,
            onPressed: !busy && state.canGoNext ? onNext : null,
            icon: app.assets.icons.navigation.right.build(
              size: 18,
              color: !busy && state.canGoNext
                  ? app.colors.neutral.grey2
                  : app.colors.neutral.grey5,
            ),
          ),
        ],
      ),
    );
  }
}
