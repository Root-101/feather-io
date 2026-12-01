import 'dart:async';

import 'package:console/app_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fixtures.dart';

class _MockRepo extends Mock implements OverviewRepo {}

class _MockAuth extends Mock implements AuthCubit {}

void main() {
  late _MockRepo repo;
  late _MockAuth auth;
  late OverviewCubit cubit;

  setUpAll(() => registerFallbackValue(OverviewRange.day));

  Future<OverviewStatsModel> anyStats() => repo.getStats(
    bucket: any(named: 'bucket'),
    token: any(named: 'token'),
  );
  Future<OverviewHistoryModel> anyHistory() => repo.getHistory(
    range: any(named: 'range'),
    bucket: any(named: 'bucket'),
    token: any(named: 'token'),
  );

  // How many times each endpoint was asked since the last count
  int statsCalls() => verify(anyStats).callCount;
  int historyCalls() => verify(anyHistory).callCount;

  setUp(() {
    repo = _MockRepo();
    auth = _MockAuth();
    when(() => auth.auth).thenReturn(session());
    when(anyStats).thenAnswer((_) async => overviewStats());
    when(anyHistory).thenAnswer((_) async => overviewHistory());
    cubit = OverviewCubit(repo, auth);
  });

  // testWidgets: its clock is fake, so the timers run without waiting. A test
  // can't end with a timer running, so each one closes its cubit
  void cubitTest(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) {
    testWidgets(description, (tester) async {
      await body(tester);
      unawaited(cubit.close());
      await tester.pump();
    });
  }

  group('OverviewCubit', () {
    cubitTest('Asks nothing until it is active', (tester) async {
      cubit.open(range: OverviewRange.day);
      await tester.pump(const Duration(minutes: 2));
      expect(cubit.state, isA<OverviewSearchingState>());
      verifyNever(anyStats);
      verifyNever(anyHistory);
    });

    cubitTest(
      'Asks for both at once, with the bucket, the range and the token',
      (tester) async {
        cubit
          ..open(bucket: 'media', range: OverviewRange.week)
          ..setActive(true);
        await tester.pump();

        verify(() => repo.getStats(bucket: 'media', token: 'jwt')).called(1);
        verify(
          () => repo.getHistory(
            range: OverviewRange.week,
            bucket: 'media',
            token: 'jwt',
          ),
        ).called(1);
        final state = cubit.state;
        expect(state, isA<OverviewSearchOkState>());
        expect(state.bucket, 'media');
        expect(state.range, OverviewRange.week);
        expect(state.stats, isNotNull);
        expect(state.history, isNotNull);
        expect(state.live, isTrue);
      },
    );

    cubitTest('Asks for now every 2 s and for the history every minute', (
      tester,
    ) async {
      cubit
        ..open(range: OverviewRange.day)
        ..setActive(true);
      await tester.pump();
      expect(statsCalls(), 1);
      expect(historyCalls(), 1);

      await tester.pump(const Duration(seconds: 6));
      expect(statsCalls(), 3);
      verifyNever(anyHistory);

      await tester.pump(const Duration(seconds: 54));
      expect(statsCalls(), 27);
      expect(historyCalls(), 1);
    });

    cubitTest(
      'Stops asking while it is not active, and asks at once when it is again',
      (tester) async {
        cubit
          ..open(range: OverviewRange.day)
          ..setActive(true);
        await tester.pump();
        expect(statsCalls(), 1);
        expect(historyCalls(), 1);

        // The tab is hidden, or another section is shown
        cubit.setActive(false);
        await tester.pump(const Duration(minutes: 5));
        verifyNever(anyStats);
        verifyNever(anyHistory);

        cubit.setActive(true);
        await tester.pump();
        expect(statsCalls(), 1);
        expect(historyCalls(), 1);
      },
    );

    cubitTest('Stops asking when it is closed', (tester) async {
      cubit
        ..open(range: OverviewRange.day)
        ..setActive(true);
      await tester.pump();
      expect(statsCalls(), 1);

      unawaited(cubit.close());
      await tester.pump(const Duration(minutes: 5));
      verifyNever(anyStats);
    });

    cubitTest(
      'Another range keeps what is happening now and asks for its history',
      (tester) async {
        cubit
          ..open(range: OverviewRange.day)
          ..setActive(true);
        await tester.pump();
        final stats = cubit.state.stats;

        final pending = Completer<OverviewHistoryModel>();
        when(anyHistory).thenAnswer((_) => pending.future);
        cubit.open(range: OverviewRange.month);
        await tester.pump();
        expect(cubit.state, isA<OverviewSearchingState>());
        expect(cubit.state.range, OverviewRange.month);
        expect(cubit.state.stats, isNotNull);
        expect(cubit.state.stats!.service.version, stats!.service.version);
        expect(cubit.state.history, isNull);

        pending.complete(overviewHistory(range: OverviewRange.month));
        await tester.pump();
        expect(cubit.state, isA<OverviewSearchOkState>());
        expect(cubit.state.history!.range, OverviewRange.month);
      },
    );

    cubitTest('Another bucket shows nothing of the one before', (tester) async {
      cubit
        ..open(range: OverviewRange.day)
        ..setActive(true);
      await tester.pump();

      final pending = Completer<OverviewStatsModel>();
      when(anyStats).thenAnswer((_) => pending.future);
      cubit.open(bucket: 'media', range: OverviewRange.day);
      await tester.pump();
      expect(cubit.state.bucket, 'media');
      expect(cubit.state.stats, isNull);
      expect(cubit.state.live, isFalse);
      pending.complete(overviewStats());
    });

    cubitTest('Ignores the answer of a bucket that is no longer shown', (
      tester,
    ) async {
      final old = Completer<OverviewStatsModel>();
      when(anyStats).thenAnswer((_) => old.future);
      when(anyHistory)
          .thenAnswer((_) => Completer<OverviewHistoryModel>().future);
      cubit
        ..open(bucket: 'old', range: OverviewRange.day)
        ..setActive(true);
      await tester.pump();

      cubit.open(bucket: 'media', range: OverviewRange.day);
      old.complete(overviewStats(uploadsInProgress: 99));
      await tester.pump();
      expect(cubit.state.bucket, 'media');
      expect(cubit.state.stats, isNull);
    });

    cubitTest('Does not ask again while an answer is still on its way', (
      tester,
    ) async {
      final slow = Completer<OverviewStatsModel>();
      when(anyStats).thenAnswer((_) => slow.future);
      cubit
        ..open(range: OverviewRange.day)
        ..setActive(true);
      await tester.pump(const Duration(seconds: 10));
      expect(statsCalls(), 1);

      slow.complete(overviewStats());
      await tester.pump(const Duration(seconds: 2));
      expect(statsCalls(), 1);
    });

    cubitTest(
      'Without anything to show, an error stops it until it is retried',
      (tester) async {
        when(anyStats).thenAnswer((_) async => throw apiError('down'));
        when(anyHistory).thenAnswer((_) async => throw apiError('down'));
        cubit
          ..open(range: OverviewRange.day)
          ..setActive(true);
        await tester.pump();
        expect(
          cubit.state,
          isA<OverviewSearchErrorState>().having(
            (s) => s.exception.message,
            'message',
            'down',
          ),
        );
        expect(statsCalls(), 1);
        await tester.pump(const Duration(seconds: 10));
        verifyNever(anyStats);

        when(anyStats).thenAnswer((_) async => overviewStats());
        when(anyHistory).thenAnswer((_) async => overviewHistory());
        cubit.retry();
        await tester.pump();
        expect(cubit.state, isA<OverviewSearchOkState>());
        expect(cubit.state.live, isTrue);
      },
    );

    cubitTest(
      'With something to show, an error keeps it as not live and keeps asking',
      (tester) async {
        cubit
          ..open(range: OverviewRange.day)
          ..setActive(true);
        await tester.pump();
        expect(cubit.state.live, isTrue);

        when(anyStats).thenAnswer((_) async => throw apiError());
        await tester.pump(const Duration(seconds: 2));
        expect(cubit.state, isA<OverviewSearchOkState>());
        expect(cubit.state.live, isFalse);
        expect(cubit.state.stats, isNotNull);

        // The service answers again
        when(anyStats)
            .thenAnswer((_) async => overviewStats(uploadsInProgress: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(cubit.state.live, isTrue);
        expect(cubit.state.stats!.uploadsInProgress, 2);
      },
    );
  });
}
