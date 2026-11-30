import 'package:bloc_test/bloc_test.dart';
import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fixtures.dart';

class _MockCubit extends MockCubit<BucketsState> implements BucketsCubit {}

void main() {
  late _MockCubit cubit;
  final state = BucketsSearchOkState(
    buckets: [bucket('media'), bucket('backups'), bucket('logs')],
  );

  setUp(() {
    cubit = _MockCubit();
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.reorder(any(), any())).thenAnswer((_) async {});
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1536, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: AppTheme.dark,
        localizationsDelegates: AppIntl.delegates,
        supportedLocales: AppIntl.supportedLocales,
        home: Scaffold(
          body: BlocProvider<BucketsCubit>.value(
            value: cubit,
            child: Row(
              children: [
                BucketAdminList(
                  state: state,
                  selected: null,
                  onSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double top(WidgetTester tester, String name) =>
      tester.getTopLeft(find.text(name)).dy;

  testWidgets(
    'A dropped bucket stays where it was dropped, before the cubit answers',
    (tester) async {
      await pump(tester);
      final handle = find.byType(ReorderableDragStartListener).first;

      // media (first) dragged below backups
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 9));
        await tester.pump();
      }
      // the bucket being dragged is rounded like the tile
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Material &&
              w.borderRadius == app.dimensions.border.borderRadius.m,
        ),
        findsOneWidget,
      );
      await gesture.up();
      // the frame of the drop: the cubit's state has not changed
      await tester.pump();

      expect(top(tester, 'backups'), lessThan(top(tester, 'media')));
      // the drop animation ends (the handle's tooltip never settles)
      await tester.pump(const Duration(seconds: 1));
      expect(top(tester, 'backups'), lessThan(top(tester, 'media')));
      expect(top(tester, 'media'), lessThan(top(tester, 'logs')));
      verify(() => cubit.reorder(0, 1)).called(1);
    },
  );
}
