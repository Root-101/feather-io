import 'package:bloc_test/bloc_test.dart';
import 'package:console/app_exporter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fixtures.dart';

class _MockOverview extends MockCubit<OverviewState> implements OverviewCubit {}

class _MockBuckets extends MockCubit<BucketsState> implements BucketsCubit {}

void main() {
  late _MockOverview cubit;
  late _MockBuckets buckets;
  final intl = AppIntl.of(AppLocale.en);

  setUpAll(() => registerFallbackValue(OverviewRange.day));

  setUp(() {
    AppIntl.current = AppLocale.en;
    cubit = _MockOverview();
    buckets = _MockBuckets();
    when(() => buckets.load()).thenAnswer((_) async {});
    when(() => buckets.state).thenReturn(
      BucketsSearchOkState(buckets: [bucket('backups'), bucket('media')]),
    );
  });

  OverviewState loaded({
    String? bucket,
    bool live = true,
    OverviewStatsModel? stats,
    OverviewHistoryModel? history,
  }) => OverviewSearchOkState(
    bucket: bucket,
    stats: stats ?? overviewStats(),
    history: history ?? overviewHistory(),
    live: live,
  );

  Future<void> pump(
    WidgetTester tester,
    OverviewState state, {
    String? bucket,
    OverviewRange range = OverviewRange.day,
  }) async {
    when(() => cubit.state).thenReturn(state);
    tester.view.physicalSize = const Size(1536, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: AppTheme.dark,
        localizationsDelegates: AppIntl.delegates,
        supportedLocales: AppIntl.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<OverviewCubit>.value(value: cubit),
            BlocProvider<BucketsCubit>.value(value: buckets),
          ],
          child: OverviewScreen(bucket: bucket, range: range),
        ),
      ),
    );
    await tester.pump();
  }

  group('OverviewScreen', () {
    testWidgets(
      'Should open the bucket and the range of the URL, and start asking',
      (tester) async {
        await pump(
          tester,
          loaded(bucket: 'media'),
          bucket: 'media',
          range: OverviewRange.week,
        );
        verify(() => cubit.open(bucket: 'media', range: OverviewRange.week))
            .called(1);
        verify(() => cubit.setActive(true)).called(greaterThanOrEqualTo(1));
        verify(() => buckets.load()).called(1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Should show what is happening now', (tester) async {
      await pump(
        tester,
        loaded(
          stats: overviewStats(
            uploadsInProgress: 7,
            downloadsInProgress: 1,
            // The last slot: 4096 bytes in 2 s
            bytesIn: [0, 2048, 4096],
            requests: [0, 4, 10],
          ),
        ),
      );
      expect(find.text(intl.overview.uploadsInProgress), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text(intl.overview.incoming), findsOneWidget);
      expect(find.text('2.00'), findsOneWidget);
      expect(find.text('KB/s'), findsWidgets);
      // 10 requests in 2 s
      expect(find.text('5'), findsOneWidget);
      expect(find.text(intl.overview.live), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Should show the totals of the range and what is stored', (
      tester,
    ) async {
      await pump(tester, loaded());
      expect(find.text(intl.overview.lastRanges.day), findsOneWidget);
      expect(find.text('3.00 MB'), findsWidgets);
      expect(
        find.text(intl.overview.objects(count: 3, formatted: '3')),
        findsOneWidget,
      );
      expect(
        find.text(intl.overview.ofRequests(count: 40, formatted: '40')),
        findsOneWidget,
      );
      // Storage: every bucket, the biggest first
      expect(find.text('5.00 GB'), findsOneWidget);
      expect(find.text('backups'), findsOneWidget);
      expect(find.text('4.00 GB'), findsOneWidget);
      expect(find.text(intl.overview.pendingUploads), findsOneWidget);
      // The process
      expect(find.text(intl.overview.service), findsOneWidget);
      expect(find.text('1.4.0'), findsOneWidget);
      expect(
        find.text(intl.overview.uptimeDays(days: 12, hours: 4)),
        findsOneWidget,
      );
    });

    testWidgets('Should list the recent activity with who did it', (
      tester,
    ) async {
      await pump(
        tester,
        loaded(
          stats: overviewStats(
            activity: [
              activityEntry(
                key: 'nas/db.tar.zst',
                bucket: 'backups',
                sizeBytes: 7 * 1024 * 1024,
                actor: ActivityActor.accessKey,
                actorName: 'Backups NAS',
              ),
              activityEntry(
                operation: ActivityOperation.delete,
                bucket: 'media',
                key: null,
                objects: 340,
                actor: ActivityActor.anonymous,
              ),
              activityEntry(
                operation: ActivityOperation.bucketCreated,
                bucket: 'invoices',
                key: null,
              ),
            ],
          ),
        ),
      );
      expect(find.text('nas/db.tar.zst'), findsOneWidget);
      expect(find.text('backups · Backups NAS'), findsOneWidget);
      expect(find.text('7.00 MB'), findsOneWidget);
      expect(
        find.text(intl.overview.objectsDeleted(count: 340)),
        findsOneWidget,
      );
      expect(
        find.text('media · ${intl.overview.actors.anonymous}'),
        findsOneWidget,
      );
      expect(find.text(intl.overview.operations.bucketCreated), findsOneWidget);
      expect(
        find.text('invoices · ${intl.overview.actors.console}'),
        findsOneWidget,
      );
    });

    testWidgets('Should say so when nothing changed yet', (tester) async {
      await pump(tester, loaded());
      expect(find.text(intl.overview.noChanges), findsOneWidget);
    });

    testWidgets('Should say there was no activity in an empty range', (
      tester,
    ) async {
      await pump(
        tester,
        loaded(
          history: OverviewHistoryModel(
            range: OverviewRange.day,
            step: const Duration(minutes: 15),
            points: [
              for (var i = 0; i < 4; i++)
                OverviewPointModel(
                  start: DateTime(2026, 12, 1, 10, 15 * i),
                  counters: const OverviewCountersModel(),
                ),
            ],
            totals: const OverviewCountersModel(),
            storage: overviewHistory().storage,
          ),
        ),
      );
      expect(find.text(intl.overview.noActivity), findsOneWidget);
    });

    testWidgets(
      'Should hide the process and name the bucket when one is shown',
      (tester) async {
        await pump(
          tester,
          loaded(
            bucket: 'media',
            history: overviewHistory(largest: []),
          ),
          bucket: 'media',
        );
        expect(find.text(intl.overview.service), findsNothing);
        expect(find.text('media'), findsOneWidget);
        expect(find.text(intl.overview.allBuckets), findsNothing);
        // Only its objects, without the count of buckets
        expect(
          find.text(intl.overview.objects(count: 48210, formatted: '48,210')),
          findsOneWidget,
        );
      },
    );

    testWidgets('Should say when the service stopped answering', (
      tester,
    ) async {
      await pump(tester, loaded(live: false));
      expect(find.text(intl.overview.offline), findsOneWidget);
      expect(find.text(intl.overview.offlineNote), findsOneWidget);
      expect(find.text(intl.overview.live), findsNothing);
    });

    testWidgets(
      'Should show a not-found page for a bucket that does not exist',
      (tester) async {
        await pump(tester, loaded(bucket: 'ghost'), bucket: 'ghost');
        expect(
          find.text(intl.browser.bucketNotFound(name: 'ghost')),
          findsOneWidget,
        );
        expect(find.text(intl.overview.allBuckets), findsOneWidget);
      },
    );

    testWidgets('Should show the error with a way to retry', (tester) async {
      await pump(
        tester,
        OverviewSearchErrorState(apiError('The service is down')),
      );
      expect(find.text('The service is down'), findsOneWidget);
      await tester.tap(find.text(intl.common.tryAgain));
      verify(() => cubit.retry()).called(1);
    });

    testWidgets('Should show a skeleton of its panels until the first answer', (
      tester,
    ) async {
      await pump(tester, const OverviewSearchingState());
      expect(find.byType(OverviewSkeleton), findsOneWidget);
      // The bar is already the real one: the bucket and the range can change
      expect(find.text(intl.overview.allBuckets), findsOneWidget);
      expect(find.text(intl.overview.ranges.day), findsOneWidget);
      expect(find.byType(OverviewTiles), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // It breathes without ever settling, and without errors
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Should show blocks in the panels of a range that is loading', (
      tester,
    ) async {
      await pump(
        tester,
        OverviewSearchingState(stats: overviewStats(), live: true),
      );
      // What is happening now is there; the chart and the storage are coming
      expect(find.byType(OverviewTiles), findsOneWidget);
      expect(find.byType(OverviewSkeleton), findsNothing);
      expect(find.byType(OverviewTransferSkeleton), findsOneWidget);
      expect(find.byType(OverviewStorageSkeleton), findsOneWidget);
      expect(find.text(intl.overview.transfer), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Should keep the range selector at the right edge', (
      tester,
    ) async {
      await pump(tester, loaded());
      final toolbar = tester.getRect(find.byType(OverviewToolbar));
      final last = tester.getRect(find.text(intl.overview.ranges.month));
      // The last segment ends a few pixels from the edge (its padding)
      expect(toolbar.right - last.right, lessThan(24));
    });

    testWidgets('Should show the values of the period under the pointer', (
      tester,
    ) async {
      await pump(tester, loaded());
      // On the axis only (its top is 3 MB)
      expect(find.text('2.00 MB'), findsOneWidget);
      expect(find.text('0 B'), findsOneWidget);

      final chart = tester.getRect(find.byType(OverviewChart));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      // The right end of the plot: its last point, with 2 MB uploaded
      await mouse.moveTo(Offset(chart.right - 4, chart.center.dy));
      await tester.pump();
      expect(find.text('2.00 MB'), findsNWidgets(2));
      expect(find.text(intl.overview.downloaded), findsNWidgets(2));

      // Its left end: the first one, with nothing downloaded
      await mouse.moveTo(Offset(chart.left + 80, chart.center.dy));
      await tester.pump();
      expect(find.text('2.00 MB'), findsOneWidget);
      expect(find.text('0 B'), findsNWidgets(2));

      // Outside the chart the values go away
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.text('0 B'), findsOneWidget);
      expect(find.text(intl.overview.downloaded), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Should fit a small window by scrolling', (tester) async {
      when(() => cubit.state).thenReturn(loaded());
      await pump(tester, loaded());
      tester.view.physicalSize = const Size(900, 500);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
