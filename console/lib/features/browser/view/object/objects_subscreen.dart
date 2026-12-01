import 'package:console/app_exporter.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import 'form/move_objects_dialog.dart';
import 'form/object_details_drawer.dart';
import 'form/object_name_dialog.dart';
import 'form/share_link_dialog.dart';
import 'objects_grid_datasource.dart';
import 'objects_table_datasource.dart';

class ObjectsSubscreen extends StatefulWidget {
  final BrowserSearchState state;

  /// Search, filter and order of the folder, from the URL; the service
  /// applies them to the whole folder
  final ObjectQuery query;

  /// The user searched, filtered or sorted: the URL takes the new query
  final ValueChanged<ObjectQuery> onQueryChanged;
  final Function(String prefix) onNavigate;
  final VoidCallback onRefresh;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final Function(ViewType) onViewTypeChanged;
  final Function(List<String> keys) onDelete;
  final Function(List<UploadFile> files) onUpload;
  final Function(List<String> keys, {String? zipName}) onDownload;
  final Function(String key) onView;
  final void Function() onExit;
  final VoidCallback onNextPage;
  final VoidCallback onPreviousPage;
  final ValueChanged<int> onPageSizeChanged;

  /// Buckets objects can be moved to
  final List<String> bucketNames;

  const ObjectsSubscreen({
    required this.state,
    required this.query,
    required this.onQueryChanged,
    required this.onNavigate,
    required this.onRefresh,
    required this.onBack,
    required this.onForward,
    required this.onViewTypeChanged,
    required this.onDelete,
    required this.onUpload,
    required this.onDownload,
    required this.onView,
    required this.onExit,
    required this.onNextPage,
    required this.onPreviousPage,
    required this.onPageSizeChanged,
    required this.bucketNames,
    super.key,
  });

  @override
  State<ObjectsSubscreen> createState() => _ObjectsSubscreenState();
}

class _ObjectsSubscreenState extends State<ObjectsSubscreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _breadcrumbScrollController = ScrollController();

  /// Folders and objects of the page shown, already searched, filtered and
  /// sorted by the service
  List<BrowserObjectWrapper> _pageWrappers = [];
  List<BrowserObjectWrapper> _selectedWrappers = [];
  bool _isDragging = false;

  /// The URL asks for a folder with nothing inside, not even its own `folder/`
  /// key (an empty folder keeps it), so for the user it doesn't exist. A
  /// search or a filter that finds nothing says nothing about the folder
  bool get _isMissingFolder {
    final state = widget.state;
    final objects = state.objects;
    return state is BrowserSearchOkState &&
        !widget.query.isActive &&
        state.prefix.endsWith('/') &&
        objects != null &&
        objects.objects.isEmpty &&
        objects.commonPrefixes.isEmpty;
  }

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.query.search;
    _initializeWrappers();
    _scrollBreadcrumbsToEnd();
  }

  @override
  void didUpdateWidget(covariant ObjectsSubscreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The search of the URL changed without typing (back, a link)
    if (oldWidget.query.search != widget.query.search &&
        _searchController.text != widget.query.search) {
      _searchController.text = widget.query.search;
    }
    if (oldWidget.state.pages != widget.state.pages ||
        oldWidget.state.pageIndex != widget.state.pageIndex ||
        oldWidget.state.prefix != widget.state.prefix) {
      _initializeWrappers();
      if (oldWidget.state.prefix != widget.state.prefix) {
        _scrollBreadcrumbsToEnd();
      }
    }
  }

  void _scrollBreadcrumbsToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_breadcrumbScrollController.hasClients) {
        _breadcrumbScrollController.animateTo(
          _breadcrumbScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _breadcrumbScrollController.dispose();
    super.dispose();
  }

  void _initializeWrappers() {
    final page = widget.state.objects;
    setState(() {
      _pageWrappers = page == null
          ? []
          : _wrappersOf(page.commonPrefixes, page.objects);
      // Only what is visible can be deleted or downloaded
      _selectedWrappers = [];
    });
  }

  List<BrowserObjectWrapper> _wrappersOf(
    List<String> prefixes,
    List<BrowserObjectModel> objects,
  ) {
    return [
      for (final cp in prefixes)
        BrowserObjectWrapper(
          name: cp.split('/').where((s) => s.isNotEmpty).last,
          isFolder: true,
          fullPath: cp,
        ),
      for (final obj in objects)
        // the folder itself ("photos/") arrives as an object without a name
        if (obj.key.split('/').last.isNotEmpty)
          BrowserObjectWrapper(
            name: obj.key.split('/').last,
            isFolder: false,
            size: obj.sizeBytes,
            lastModified: obj.lastModified,
            fullPath: obj.key,
          ),
    ];
  }

  /// Names already used in the folder (by the page shown), to avoid repeating them
  Set<String> get _usedNames => {for (final w in _pageWrappers) w.name};

  void _onSelectionChanged(List<BrowserObjectWrapper> selected) {
    setState(() {
      _selectedWrappers = selected;
    });
  }

  void _onDeleteSelected(List<BrowserObjectWrapper> selected) {
    final bucket = widget.state.selectedBucket;
    if (bucket == null) return;

    final keys = selected.map((w) => w.fullPath).toList();

    ConfirmDialog.show(
      title: app.intl.objects.deleteTitle,
      description: app.intl.objects.deleteConfirm(count: keys.length),
      confirmTitle: app.intl.common.delete,
      confirmColor: app.colors.primary.errorAction,
      confirmAction: () => widget.onDelete(keys),
    );
  }

  void _onRename(BrowserObjectWrapper wrapper) {
    final bucket = widget.state.selectedBucket;
    if (bucket == null) return;
    ObjectNameDialog.navigator.rename(
      bucket: bucket.name,
      key: wrapper.fullPath,
      existingNames: _usedNames,
    );
  }

  void _onMove(List<BrowserObjectWrapper> wrappers) {
    final bucket = widget.state.selectedBucket;
    if (bucket == null) return;
    MoveObjectsDialog.navigator.open(
      bucket: bucket.name,
      prefix: widget.state.prefix,
      keys: wrappers.map((w) => w.fullPath).toList(),
      buckets: widget.bucketNames,
    );
  }

  void _onCreateFolder() {
    final bucket = widget.state.selectedBucket;
    if (bucket == null) return;
    ObjectNameDialog.navigator.createFolder(
      bucket: bucket.name,
      prefix: widget.state.prefix,
      existingNames: _usedNames,
    );
  }

  void _onDetails(BrowserObjectWrapper wrapper) {
    final bucket = widget.state.selectedBucket;
    if (bucket == null) return;
    ObjectDetailsDrawer.navigator.open(
      bucket: bucket.name,
      object: wrapper,
      onDelete: () => _onDeleteSelected([wrapper]),
      onRename: () => _onRename(wrapper),
      onMove: () => _onMove([wrapper]),
      onDownload: () =>
          widget.onDownload([wrapper.fullPath], zipName: wrapper.name),
    );
  }

  /// Only objects can be moved (folders not yet)
  bool get _canMoveSelection =>
      _selectedWrappers.isNotEmpty &&
      _selectedWrappers.every((w) => !w.isFolder);

  PopupMenuItem<String> _menuItem({
    required String value,
    required SvgAsset icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    final itemColor = color ?? app.colors.neutral.white;
    return PopupMenuItem(
      value: value,
      onTap: onTap,
      child: Row(
        children: [
          icon.build(size: 18, color: itemColor),
          app.dimensions.padding.m.gap(),
          Text(
            label,
            style: app.textTheme.bodyMedium?.copyWith(color: itemColor),
          ),
        ],
      ),
    );
  }

  void _onShowObjectOptions(BrowserObjectWrapper wrapper, Rect anchor) {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;

    final RelativeRect position = RelativeRect.fromRect(
      anchor.shift(overlay.globalToLocal(Offset.zero)),
      Offset.zero & overlay.size,
    );

    showMenu(
      context: context,
      position: position,
      color: app.colors.primary.background2,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: app.dimensions.border.borderRadius.s,
        side: BorderSide(color: app.colors.neutral.grey5),
      ),
      items: <PopupMenuEntry<String>>[
        if (!wrapper.isFolder)
          PopupMenuItem(
            value: 'view',
            onTap: () => widget.onView(wrapper.fullPath),
            child: Row(
              children: [
                app.assets.icons.actions.view.build(
                  size: 18,
                  color: app.colors.neutral.white,
                ),
                app.dimensions.padding.m.gap(),
                Text(
                  app.intl.common.preview,
                  style: app.textTheme.bodyMedium?.copyWith(
                    color: app.colors.neutral.white,
                  ),
                ),
              ],
            ),
          ),
        PopupMenuItem(
          value: 'download',
          onTap: () =>
              widget.onDownload([wrapper.fullPath], zipName: wrapper.name),
          child: Row(
            children: [
              app.assets.icons.actions.download.build(
                size: 18,
                color: app.colors.neutral.white,
              ),
              app.dimensions.padding.m.gap(),
              Text(
                app.intl.common.download,
                style: app.textTheme.bodyMedium?.copyWith(
                  color: app.colors.neutral.white,
                ),
              ),
            ],
          ),
        ),
        if (!wrapper.isFolder) ...[
          _menuItem(
            value: 'details',
            icon: app.assets.icons.actions.info,
            label: app.intl.objects.details,
            onTap: () => _onDetails(wrapper),
          ),
          _menuItem(
            value: 'share',
            icon: app.assets.icons.actions.link,
            label: app.intl.objects.shareLink,
            onTap: () {
              final bucket = widget.state.selectedBucket;
              if (bucket != null) {
                ShareLinkDialog.navigator.open(
                  bucket: bucket.name,
                  key: wrapper.fullPath,
                );
              }
            },
          ),
          _menuItem(
            value: 'rename',
            icon: app.assets.icons.actions.edit,
            label: app.intl.objects.rename,
            onTap: () => _onRename(wrapper),
          ),
          _menuItem(
            value: 'move',
            icon: app.assets.icons.storage.folder,
            label: app.intl.objects.move,
            onTap: () => _onMove([wrapper]),
          ),
        ],
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'delete',
          onTap: () => _onDeleteSelected([wrapper]),
          child: Row(
            children: [
              app.assets.icons.actions.delete.build(
                size: 18,
                color: app.colors.primary.error,
              ),
              app.dimensions.padding.m.gap(),
              Text(
                app.intl.common.delete,
                style: app.textTheme.bodyMedium?.copyWith(
                  color: app.colors.primary.error,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _onShowUploadMenu(BuildContext context) {
    final RenderBox buttonBox = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;

    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        buttonBox.localToGlobal(Offset.zero, ancestor: overlay),
        buttonBox.localToGlobal(
          buttonBox.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    showMenu(
      context: context,
      position: position,
      color: app.colors.primary.background2,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: app.dimensions.border.borderRadius.s,
        side: BorderSide(color: app.colors.neutral.grey5),
      ),
      items: [
        PopupMenuItem(
          onTap: () async {
            final xFiles = await FilePicker.pickFiles(multiple: true);
            if (xFiles.isNotEmpty) {
              widget.onUpload(xFiles);
            }
          },
          child: Row(
            children: [
              app.assets.icons.actions.uploadFile.build(
                size: 18,
                color: app.colors.neutral.white,
              ),
              app.dimensions.padding.m.gap(),
              Text(
                app.intl.objects.uploadFiles,
                style: app.textTheme.bodyMedium?.copyWith(
                  color: app.colors.neutral.white,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          onTap: () async {
            final xFiles = await FilePicker.pickDirectory();
            if (xFiles.isNotEmpty) {
              widget.onUpload(xFiles);
            }
          },
          child: Row(
            children: [
              app.assets.icons.actions.uploadFolder.build(
                size: 18,
                color: app.colors.neutral.white,
              ),
              app.dimensions.padding.m.gap(),
              Text(
                app.intl.objects.uploadDirectory,
                style: app.textTheme.bodyMedium?.copyWith(
                  color: app.colors.neutral.white,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefix = widget.state.prefix;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildBucketHeader(),
        Container(
          decoration: BoxDecoration(
            color: app.colors.primary.background2,
            borderRadius: BorderRadius.only(
              topLeft: app.dimensions.border.radius.m,
              topRight: app.dimensions.border.radius.m,
            ),
            border: Border.all(color: app.colors.neutral.grey5),
          ),
          child: Padding(
            padding: EdgeInsets.all(app.dimensions.padding.l),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: .spaceBetween,
                  crossAxisAlignment: .center,
                  children: [
                    // back button
                    Row(
                      children: [
                        PrimaryButton.svgIcon(
                          onPressed: prefix.isNotEmpty ? widget.onBack : null,
                          iconColor: prefix.isNotEmpty
                              ? null
                              : app.colors.neutral.grey5,
                          icon: app.assets.icons.navigation.left,
                          backgroundColor: app.colors.neutral.transparent,
                          buttonSize: 38,
                        ),
                        app.dimensions.padding.xs.gap(),
                        PrimaryButton.svgIcon(
                          onPressed: widget.state.canGoForward
                              ? widget.onForward
                              : null,
                          icon: app.assets.icons.navigation.right,
                          iconColor: widget.state.canGoForward
                              ? null
                              : app.colors.neutral.grey5,
                          backgroundColor: app.colors.neutral.transparent,
                          buttonSize: 38,
                        ),
                        app.dimensions.padding.xs.gap(),
                        PrimaryButton.svgIcon(
                          onPressed: widget.onRefresh,
                          icon: app.assets.icons.actions.refresh,
                          backgroundColor: app.colors.neutral.transparent,
                          buttonSize: 38,
                        ),
                      ],
                    ),
                    app.dimensions.padding.xl.gap(),
                    BrowserBreadcrumbs(
                      bucketName: widget.state.selectedBucket?.name ?? '',
                      prefix: widget.state.prefix,
                      onNavigate: widget.onNavigate,
                      scrollController: _breadcrumbScrollController,
                    ),
                    app.dimensions.padding.xl.gap(),
                    Row(
                      children: [
                        PrimaryButton.secondary(
                          title: app.intl.objects.newFolder,
                          icon: app.assets.icons.storage.folder,
                          onPressed: _onCreateFolder,
                          w: 170,
                          h: 38,
                        ),
                        app.dimensions.padding.m.gap(),
                        Builder(
                          builder: (context) {
                            return PrimaryButton.primary(
                              title: app.intl.common.upload,
                              icon: app.assets.icons.actions.upload,
                              onPressed: () => _onShowUploadMenu(context),
                              w: 150,
                              h: 38,
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                app.dimensions.padding.s.gap(),
                const Divider(),
                app.dimensions.padding.s.gap(),
                Row(
                  mainAxisAlignment: .center,
                  crossAxisAlignment: .center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppTextSearchField(
                            controller: _searchController,
                            // The service searches the whole folder
                            onSearch: (text) => widget.onQueryChanged(
                              widget.query.withSearch(text.trim()),
                            ),
                            hint: app.intl.objects.searchHint,
                          ),
                        ],
                      ),
                    ),
                    app.dimensions.padding.l.gap(),
                    ObjectsFilterButton(
                      filter: widget.query.filter,
                      onChanged: (filter) => widget.onQueryChanged(
                        widget.query.withFilter(filter),
                      ),
                    ),
                    app.dimensions.padding.l.gap(),
                    ViewTypeSelector(
                      currentType: widget.state.viewType,
                      onChanged: widget.onViewTypeChanged,
                    ),
                    app.dimensions.padding.m.gap(),
                    Container(
                      width: 1.5,
                      height: 30,
                      color: app.colors.neutral.grey3,
                    ),
                    app.dimensions.padding.m.gap(),
                    Row(
                      children: [
                        PrimaryButton.svgIcon(
                          icon: app.assets.icons.actions.download,
                          onPressed: _selectedWrappers.isNotEmpty
                              ? () => widget.onDownload(
                                  _selectedWrappers
                                      .map((w) => w.fullPath)
                                      .toList(),
                                )
                              : null,
                          buttonSize: 42,
                          iconSize: 18,
                          backgroundColor: app.colors.neutral.transparent,
                          iconColor: _selectedWrappers.isNotEmpty
                              ? app.colors.neutral.white
                              : app.colors.neutral.grey5,
                        ),
                        app.dimensions.padding.xs.gap(),
                        Tooltip(
                          message: app.intl.objects.moveSelection,
                          child: PrimaryButton.svgIcon(
                            icon: app.assets.icons.storage.folder,
                            onPressed: _canMoveSelection
                                ? () => _onMove(_selectedWrappers)
                                : null,
                            buttonSize: 42,
                            iconSize: 18,
                            backgroundColor: app.colors.neutral.transparent,
                            iconColor: _canMoveSelection
                                ? app.colors.neutral.white
                                : app.colors.neutral.grey5,
                          ),
                        ),
                        app.dimensions.padding.xs.gap(),
                        PrimaryButton.svgIcon(
                          icon: app.assets.icons.actions.delete,
                          onPressed: _selectedWrappers.isNotEmpty
                              ? () => _onDeleteSelected(_selectedWrappers)
                              : null,
                          buttonSize: 42,
                          iconSize: 18,
                          backgroundColor: app.colors.neutral.transparent,
                          iconColor: _selectedWrappers.isNotEmpty
                              ? app.colors.primary.error
                              : app.colors.neutral.grey5,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: DropTarget(
            onEnter: (details) => setState(() => _isDragging = true),
            onLeave: () => setState(() => _isDragging = false),
            // the folders can only be listed while onDrop runs
            onDrop: (details) async {
              final files = await _dropFiles(details.items);
              if (files.isNotEmpty) widget.onUpload(files);
            },
            child: ClipRect(
              child: Stack(
                children: [
                  LoadingOverlay(
                    visible:
                        widget.state is BrowserSearchingState ||
                        widget.state is BrowserUpdatingState,
                    overlayWidgetBuilder: LoadingOverlayStyles.table,
                    disableBackButton: false,
                    child: IgnorePointer(
                      ignoring: widget.state is! BrowserSearchOkState,
                      child: widget.state.viewType == ViewType.list
                          ? ObjectsTableDatasource(
                              state: widget.state,
                              filteredWrappers: _pageWrappers,
                              selectedWrappers: _selectedWrappers,
                              searchController: _searchController,
                              hasActiveFilter: widget.query.filter.isActive,
                              query: widget.query,
                              onSortChanged: (column) => widget.onQueryChanged(
                                widget.query.nextSort(column),
                              ),
                              onNavigate: widget.onNavigate,
                              onSelected: _onDetails,
                              onSelectionChanged: _onSelectionChanged,
                              onShowOptions: _onShowObjectOptions,
                            )
                          : ObjectsGridDatasource(
                              state: widget.state,
                              filteredWrappers: _pageWrappers,
                              selectedWrappers: _selectedWrappers,
                              searchController: _searchController,
                              hasActiveFilter: widget.query.filter.isActive,
                              onNavigate: widget.onNavigate,
                              onSelected: _onDetails,
                              onSelectionChanged: _onSelectionChanged,
                              onShowOptions: _onShowObjectOptions,
                            ),
                    ),
                  ),
                  if (_isMissingFolder)
                    Positioned.fill(
                      child: ColoredBox(
                        color: app.colors.primary.background1,
                        child: BrowserNotFoundPage(
                          title: app.intl.browser.folderNotFound(
                            folder: widget.state.prefix.substring(
                              0,
                              widget.state.prefix.length - 1,
                            ),
                          ),
                          description:
                              app.intl.browser.folderNotFoundDescription,
                          action: app.intl.browser.goToBucketRoot,
                          onAction: () => widget.onNavigate(''),
                        ),
                      ),
                    ),
                  if (_isDragging)
                    const Positioned.fill(child: DraggingZoneOverlay()),
                  if (widget.state is BrowserSearchErrorState)
                    Positioned.fill(
                      child: ErrorPage(
                        message: (widget.state as BrowserSearchErrorState)
                            .exception
                            .intlMessage,
                        onRetry: widget.onRefresh,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        ObjectsPager(
          state: widget.state,
          onPrevious: widget.onPreviousPage,
          onNext: widget.onNextPage,
          onPageSizeChanged: widget.onPageSizeChanged,
        ),
      ],
    );
  }

  Widget _buildBucketHeader() {
    final bucket = widget.state.selectedBucket;
    if (bucket == null) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(bottom: app.dimensions.padding.xl),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(app.dimensions.padding.m),
            decoration: BoxDecoration(
              color:
                  bucket.uiColor ??
                  Color.lerp(
                    app.colors.primary.purple,
                    app.colors.neutral.white,
                    0.1,
                  )!.withValues(alpha: 0.2),
              borderRadius: app.dimensions.border.borderRadius.m,
            ),
            child: app.assets.icons.storage.bucket.build(
              size: 40,
              color: app.colors.neutral.white,
            ),
          ),
          app.dimensions.padding.l.gap(),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      bucket.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: app.textTheme.headlineMedium?.copyWith(
                        color: app.colors.neutral.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (bucket.description?.isNotEmpty == true)
                      Text(
                        bucket.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: app.textTheme.bodyMedium?.copyWith(
                          color: app.colors.neutral.grey3,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          app.dimensions.padding.l.gap(),
          PrimaryButton.primary(
            title: app.intl.buckets.settings,
            icon: app.assets.icons.actions.settings,
            color: app.colors.primary.background3,
            onPressed: () => RouteNames.openBucketSettings(bucket.name),
            h: 42,
            w: 170,
          ),
        ],
      ),
    );
  }
}

/// The dropped files, those inside the dropped folders with their path
Future<List<UploadFile>> _dropFiles(List<DropItem> items) async {
  final result = <UploadFile>[];

  Future<void> addFile(XFile file, String name) async {
    result.add(
      UploadFile(
        name: name,
        size: await file.length() ?? 0,
        read: (start, end) => file.openRead(start, end),
      ),
    );
  }

  Future<void> walk(XDirectory directory, String path) async {
    await for (final entity in directory.list()) {
      if (entity is XFile) {
        await addFile(entity, '$path/${await entity.name() ?? ''}');
      } else if (entity is XDirectory) {
        // a listed folder has no name of its own: it is the last segment of its uri
        await walk(
          entity,
          '$path/${Uri.decodeComponent(entity.uri.split('/').last)}',
        );
      }
    }
  }

  for (final item in items) {
    switch (item) {
      case DropFileItem(:final file, :final name):
        await addFile(file, name);
      case DropDirectoryItem(:final directory, :final name):
        await walk(directory, name);
      case DropStringItem():
        break;
    }
  }
  return result;
}
