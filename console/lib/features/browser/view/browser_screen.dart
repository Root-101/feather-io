import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class BrowserScreenNavigator {
  /// Its routes; `route_config.dart` only places them in the tree
  List<RouteBase> routes({List<RouteBase> children = const []}) => [
    GoRoute(name: name, path: path, builder: builder, routes: children),
  ];

  String get name => RouteNames.browser;

  String get path => '/browser';

  Widget builder(BuildContext context, GoRouterState state) {
    final params = state.uri.queryParameters;
    final viewType = ViewType.fromName(params[RouteNames.browserViewTypeParam]);

    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => BrowserCubit(
            auth: app.di.find(),
            repo: app.di.find(),
            initialViewType: viewType,
          ),
          lazy: false,
        ),
        BlocProvider(
          create: (context) => BucketsCubit(app.di.find(), app.di.find()),
        ),
      ],
      child: BrowserScreen(
        bucket: params[RouteNames.browserBucketParam],
        folder: _toPrefix(params[RouteNames.browserFolderParam]),
        viewType: viewType,
        sort: BucketSort.fromParams(
          params[RouteNames.browserSortParam],
          params[RouteNames.browserOrderParam],
        ),
        query: ObjectQuery.fromParams(params),
      ),
    );
  }

  /// Navigates to the bucket list, in the order [sort], or, with [bucket], to
  /// its folder [folder] (a prefix such as `photos/2026/`) searched, filtered
  /// and sorted as [query] says. The URL is the source of truth
  void show({
    String? bucket,
    String folder = '',
    ViewType? viewType,
    BucketSort sort = BucketSort.manual,
    ObjectQuery query = ObjectQuery.none,
  }) {
    final folderParam = _toParam(folder);
    app.navigator.go(
      name,
      queryParameters: {
        RouteNames.browserBucketParam: ?bucket,
        if (bucket != null && folderParam.isNotEmpty)
          RouteNames.browserFolderParam: folderParam,
        RouteNames.browserViewTypeParam: ?viewType?.name,
        if (bucket == null) ...sort.toParams() else ...query.toParams(),
      },
    );
  }

  /// Opens the browser at the root of [bucket]
  void openBucket(BucketModel bucket) => show(bucket: bucket.name);

  /// `photos/2026` (URL) → `photos/2026/` (S3 prefix)
  static String _toPrefix(String? folder) {
    final trimmed = (folder ?? '').replaceAll(RegExp(r'^/+|/+$'), '');
    return trimmed.isEmpty ? '' : '$trimmed/';
  }

  /// `photos/2026/` (S3 prefix) → `photos/2026` (URL)
  static String _toParam(String prefix) =>
      prefix.replaceAll(RegExp(r'^/+|/+$'), '');
}

/// Browser: the bucket list or the folders and objects of one. What is shown
/// comes from the URL (`?bucket=&folder=&view_type=&sort=&order=`, and inside
/// a bucket also `search=&type=&size=&date=`): every navigation changes the
/// URL and the screen follows it
class BrowserScreen extends StatefulWidget {
  static final BrowserScreenNavigator navigator = BrowserScreenNavigator();

  /// Open bucket; null shows the bucket list
  final String? bucket;

  /// Open folder as an S3 prefix (`photos/2026/`); empty is the root
  final String folder;
  final ViewType? viewType;

  /// Order of the bucket list
  final BucketSort sort;

  /// Search, filter and order of the open folder
  final ObjectQuery query;

  const BrowserScreen({
    this.bucket,
    this.folder = '',
    this.viewType,
    this.sort = BucketSort.manual,
    this.query = ObjectQuery.none,
    super.key,
  });

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  late final BrowserCubit cubit;
  late final BucketsCubit bucketCubit;

  @override
  void initState() {
    super.initState();
    cubit = context.read<BrowserCubit>();
    bucketCubit = context.read<BucketsCubit>();
    _sync();
  }

  @override
  void didUpdateWidget(covariant BrowserScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.viewType != oldWidget.viewType) {
      cubit.changeViewType(widget.viewType ?? ViewType.list);
    }
    if (widget.bucket != oldWidget.bucket ||
        widget.folder != oldWidget.folder ||
        widget.query != oldWidget.query) {
      _sync();
    }
  }

  /// The bucket of the URL, if the bucket list is already known and it exists
  BucketModel? _urlBucket(BucketsState state) {
    for (final bucket in state.buckets) {
      if (bucket.name == widget.bucket) return bucket;
    }
    return null;
  }

  /// Matches the [BrowserCubit] to the URL. Opening a bucket needs its model,
  /// so the bucket list is loaded first
  void _sync() {
    if (widget.bucket == null) {
      cubit.init();
      return;
    }
    final bucketState = bucketCubit.state;
    if (bucketState is BucketsInitialState) {
      bucketCubit.load();
      return;
    }
    final bucket = _urlBucket(bucketState);
    if (bucket != null) {
      cubit.open(bucket: bucket, prefix: widget.folder, query: widget.query);
    }
  }

  /// The search, the filter and the order stay while moving inside a bucket
  void _navigate({String? bucket, String folder = '', ObjectQuery? query}) {
    BrowserScreen.navigator.show(
      bucket: bucket,
      folder: folder,
      viewType: widget.viewType,
      query:
          query ?? (bucket == widget.bucket ? widget.query : ObjectQuery.none),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<BucketsCubit, BucketsState>(
      listenWhen: (previous, current) => current is BucketsSearchOkState,
      listener: (context, state) => _sync(),
      child: Scaffold(
        appBar: CustomAppBar.build(
          title: app.intl.nav.browser,
          leading: widget.bucket == null
              ? null
              : IconButton(
                  icon: app.assets.icons.navigation.left.build(
                    size: 22,
                    color: app.colors.neutral.white,
                  ),
                  onPressed: () => _navigate(),
                ),
        ),
        body: Padding(
          padding: EdgeInsets.only(
            left: app.dimensions.padding.l,
            right: app.dimensions.padding.l,
            top: app.dimensions.padding.l,
          ),
          child: widget.bucket == null ? _buildBuckets() : _buildBucket(),
        ),
      ),
    );
  }

  Widget _buildBuckets() {
    return BlocBuilder<BrowserCubit, BrowserState>(
      builder: (context, state) {
        final viewType = state is BrowserSearchState
            ? state.viewType
            : widget.viewType ?? ViewType.list;
        return BucketsSubScreen(
          viewType: viewType,
          sort: widget.sort,
          onSelected: (bucket) => _navigate(bucket: bucket.name),
          onViewTypeChanged: (type) =>
              BrowserScreen.navigator.show(viewType: type, sort: widget.sort),
          onSortChanged: (sort) => BrowserScreen.navigator.show(
            viewType: widget.viewType,
            sort: sort,
          ),
        );
      },
    );
  }

  Widget _buildBucket() {
    return BlocBuilder<BucketsCubit, BucketsState>(
      builder: (context, bucketState) {
        if (_urlBucket(bucketState) == null) {
          if (bucketState is BucketsSearchOkState) {
            return BrowserNotFoundPage(
              title: app.intl.browser.bucketNotFound(name: widget.bucket!),
              description: app.intl.browser.bucketNotFoundDescription,
              action: app.intl.browser.backToBuckets,
              onAction: () => _navigate(),
            );
          }
          if (bucketState is BucketsSearchErrorState) {
            return ErrorPage(
              message: bucketState.exception.intlMessage,
              onRetry: bucketCubit.load,
            );
          }
          return const LoadingPage();
        }
        return BlocBuilder<BrowserCubit, BrowserState>(
          builder: (context, state) {
            if (state is! BrowserSearchState ||
                state.selectedBucket?.name != widget.bucket) {
              return const LoadingPage();
            }
            final bucket = state.selectedBucket!;
            return ObjectsSubscreen(
              state: state,
              query: widget.query,
              onQueryChanged: (query) => _navigate(
                bucket: bucket.name,
                folder: state.prefix,
                query: query,
              ),
              onNavigate: (prefix) =>
                  _navigate(bucket: bucket.name, folder: prefix),
              onRefresh: cubit.refresh,
              onBack: () {
                final parent = cubit.goUp();
                if (parent == null) {
                  _navigate();
                } else {
                  _navigate(bucket: bucket.name, folder: parent);
                }
              },
              onForward: () {
                final next = cubit.goForward();
                if (next != null) _navigate(bucket: bucket.name, folder: next);
              },
              onExit: () => _navigate(),
              onDelete: (keys) =>
                  cubit.deleteObjects(bucket: bucket, keys: keys),
              onUpload: (files) {
                app.di.find<TransfersCubit>().upload(
                  bucket: bucket.name,
                  prefix: state.prefix,
                  files: files,
                );
                app.toast.success(
                  app.intl.transfers.uploadsAdded(count: files.length),
                );
              },
              onDownload: (keys, {zipName}) {
                // Once: without a name it carries the time, and the snackbar
                // must show the same one as the transfers panel
                final name = TransfersCubit.zipFileName(keys, zipName: zipName);
                app.di.find<TransfersCubit>().download(
                  bucket: bucket.name,
                  keys: keys,
                  zipName: name,
                );
                app.toast.success(app.intl.transfers.downloadAdded(name: name));
              },
              onView: (key) => cubit.viewObject(bucket: bucket, key: key),
              onViewTypeChanged: (type) => BrowserScreen.navigator.show(
                bucket: bucket.name,
                folder: state.prefix,
                viewType: type,
                query: widget.query,
              ),
              onNextPage: cubit.nextPage,
              onPreviousPage: cubit.previousPage,
              onPageSizeChanged: cubit.changePageSize,
              bucketNames: [for (final b in bucketCubit.state.buckets) b.name],
            );
          },
        );
      },
    );
  }
}
