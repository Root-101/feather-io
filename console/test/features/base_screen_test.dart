import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockTransferRepo extends Mock implements TransfersRepo {}

class _MockAuth extends Mock implements AuthCubit {}

class _MockLanguageRepo extends Mock implements LanguageRepo {}

void main() {
  final languages = _MockLanguageRepo();
  when(languages.loadKey).thenAnswer((_) async => null);
  app.di.put<TransfersCubit>(TransfersCubit(_MockTransferRepo(), _MockAuth()));

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1536, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GoRoute page(String path) =>
        GoRoute(path: path, builder: (_, _) => Text(path));
    final router = GoRouter(
      initialLocation: '/browser',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => BaseScreen(shell),
          branches: [
            StatefulShellBranch(routes: [page('/overview')]),
            StatefulShellBranch(routes: [page('/browser')]),
            StatefulShellBranch(routes: [page('/buckets')]),
            StatefulShellBranch(routes: [page('/keys')]),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => LanguageCubit(repo: languages),
        child: MaterialApp.router(
          theme: AppTheme.dark,
          localizationsDelegates: AppIntl.delegates,
          supportedLocales: AppIntl.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Should expand and collapse the rail with the notch, showing the name expanded',
    (tester) async {
      await pump(tester);
      final intl = AppIntl.of(AppLocale.en);
      final rail = find.byType(NavigationRail);
      expect(find.byTooltip(intl.nav.expand), findsOneWidget);
      expect(find.byType(AppWordmark), findsNothing);
      final collapsed = tester.getSize(rail).width;

      await tester.tap(find.byTooltip(intl.nav.expand));
      await tester.pumpAndSettle();
      expect(find.byTooltip(intl.nav.collapse), findsOneWidget);
      expect(find.byType(AppWordmark), findsOneWidget);
      expect(tester.getSize(rail).width, greaterThan(collapsed));

      await tester.tap(find.byTooltip(intl.nav.collapse));
      await tester.pumpAndSettle();
      expect(find.byType(AppWordmark), findsNothing);
      expect(tester.getSize(rail).width, collapsed);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Should open each section from the rail, in its order', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('/browser'), findsOneWidget);
    const sections = {
      'navigation/overview.svg': '/overview',
      'actions/key.svg': '/keys',
      'storage/bucket.svg': '/buckets',
      'storage/folder.svg': '/browser',
    };
    for (final MapEntry(key: icon, value: path) in sections.entries) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.bySemanticsLabel('assets/icons/$icon'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(path), findsOneWidget, reason: icon);
    }
  });

  testWidgets('Should list the overview first', (tester) async {
    await pump(tester);
    double top(String icon) => tester
        .getTopLeft(
          find.descendant(
            of: find.byType(NavigationRail),
            matching: find.bySemanticsLabel('assets/icons/$icon'),
          ),
        )
        .dy;
    final order = [
      top('navigation/overview.svg'),
      top('storage/folder.svg'),
      top('storage/bucket.svg'),
      top('actions/key.svg'),
    ];
    expect(order, [...order]..sort());
  });

  testWidgets('Should put the notch on the rail\'s border', (tester) async {
    await pump(tester);
    final intl = AppIntl.of(AppLocale.en);
    final notch = tester.getRect(find.byTooltip(intl.nav.expand));
    final divider = tester.getRect(find.byType(VerticalDivider));
    expect(notch.right, divider.right);
  });
}
