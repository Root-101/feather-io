import 'dart:math';

import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class OverviewScreenNavigator {
  /// Its routes; `route_config.dart` only places them in the tree
  List<RouteBase> routes({List<RouteBase> children = const []}) => [
    GoRoute(name: name, path: path, builder: builder, routes: children),
  ];

  String get name => RouteNames.overview;

  /// The home: where the console opens and where a lost visitor is sent
  String get path => '/';

  Widget builder(BuildContext context, GoRouterState state) {
    final params = state.uri.queryParameters;
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => OverviewCubit(app.di.find(), app.di.find()),
        ),
        // the bucket selector lists them
        BlocProvider(
          create: (context) => BucketsCubit(app.di.find(), app.di.find()),
        ),
      ],
      child: OverviewScreen(
        bucket: params[RouteNames.overviewBucketParam],
        range: OverviewRange.fromParam(params[RouteNames.overviewRangeParam]),
      ),
    );
  }

  /// Changes the bucket (none for every bucket) or the range shown; the URL
  /// is the source of truth
  void show({String? bucket, OverviewRange range = OverviewRange.day}) {
    app.navigator.go(
      name,
      queryParameters: {
        RouteNames.overviewBucketParam: ?bucket,
        if (range != OverviewRange.day)
          RouteNames.overviewRangeParam: range.param,
      },
    );
  }
}

/// *Overview* section: what the service is doing now and what it did in a
/// range, for every bucket or for one. The bucket and the range come from the
/// URL (`?bucket=&range=`): picking another one navigates
class OverviewScreen extends StatefulWidget {
  static final OverviewScreenNavigator navigator = OverviewScreenNavigator();

  /// Below this the content scrolls instead of shrinking
  static const Size minContent = Size(1200, 600);

  /// The bucket shown; without one, every bucket, and one that doesn't exist
  /// shows a not-found page
  final String? bucket;
  final OverviewRange range;

  const OverviewScreen({required this.range, this.bucket, super.key});

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  late final OverviewCubit cubit;
  late final BucketsCubit buckets;
  late final AppLifecycleListener _lifecycle;

  /// Whether the tab of the browser is the one shown
  bool _tabVisible = true;

  @override
  void initState() {
    super.initState();
    cubit = context.read<OverviewCubit>()
      ..open(bucket: widget.bucket, range: widget.range);
    buckets = context.read<BucketsCubit>()..load();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _tabVisible =
            state == AppLifecycleState.resumed ||
            state == AppLifecycleState.inactive;
        _syncActive();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncActive();
  }

  @override
  void didUpdateWidget(covariant OverviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.bucket != oldWidget.bucket || widget.range != oldWidget.range) {
      cubit.open(bucket: widget.bucket, range: widget.range);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// It only asks while it is looked at: the tab is visible and this is the
  /// section shown (the others stay built, with their tickers off)
  void _syncActive() =>
      cubit.setActive(_tabVisible && TickerMode.valuesOf(context).enabled);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppBar.build(title: app.intl.nav.overview),
      body: BlocBuilder<BucketsCubit, BucketsState>(
        builder: (context, bucketsState) {
          return BlocBuilder<OverviewCubit, OverviewState>(
            builder: (context, state) => _buildBody(bucketsState, state),
          );
        },
      ),
    );
  }

  Widget _buildBody(BucketsState bucketsState, OverviewState state) {
    final bucket = widget.bucket;
    if (bucket != null &&
        bucketsState is BucketsSearchOkState &&
        !bucketsState.buckets.any((b) => b.name == bucket)) {
      return BrowserNotFoundPage(
        title: app.intl.browser.bucketNotFound(name: bucket),
        description: app.intl.browser.bucketNotFoundDescription,
        action: app.intl.overview.allBuckets,
        onAction: () => OverviewScreen.navigator.show(range: widget.range),
      );
    }
    if (state is OverviewSearchErrorState) {
      return ErrorPage(
        message: state.exception.intlMessage,
        onRetry: cubit.retry,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Smaller than the content needs: it scrolls both ways
        return SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: max(constraints.maxWidth, OverviewScreen.minContent.width),
              height: max(
                constraints.maxHeight,
                OverviewScreen.minContent.height,
              ),
              child: _buildContent(bucketsState.buckets, state),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(List<BucketModel> allBuckets, OverviewState state) {
    final gap = app.dimensions.padding.l;
    final stats = state.stats;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: app.dimensions.padding.xxl,
        vertical: app.dimensions.padding.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OverviewToolbar(
            bucket: widget.bucket,
            buckets: allBuckets,
            range: widget.range,
            live: state.live,
            onBucketChanged: (bucket) => OverviewScreen.navigator.show(
              bucket: bucket,
              range: widget.range,
            ),
            onRangeChanged: (range) => OverviewScreen.navigator.show(
              bucket: widget.bucket,
              range: range,
            ),
          ),
          gap.gap(),
          // Until the first answer, the same panels with blocks for numbers
          if (stats == null)
            Expanded(child: OverviewSkeleton(service: widget.bucket == null))
          else ...[
            OverviewTiles(stats: stats),
            gap.gap(),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: OverviewTransferCard(
                      range: widget.range,
                      history: state.history,
                    ),
                  ),
                  gap.gap(),
                  SizedBox(
                    width: 380,
                    child: OverviewActivityCard(activity: stats.activity),
                  ),
                  gap.gap(),
                  SizedBox(
                    width: 300,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: OverviewStorageCard(
                            storage: state.history?.storage,
                            onBucketSelected: (bucket) => OverviewScreen
                                .navigator
                                .show(bucket: bucket, range: widget.range),
                          ),
                        ),
                        // The process is the same whatever the bucket
                        if (widget.bucket == null) ...[
                          gap.gap(),
                          OverviewServiceCard(service: stats.service),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
