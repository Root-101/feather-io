import 'package:console/app_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('RouteConfig.afterLogin', () {
    final home = OverviewScreen.navigator.path;

    test('Goes back to the page asked for, with its query', () {
      expect(RouteConfig.afterLogin('/keys'), '/keys');
      expect(
        RouteConfig.afterLogin('/buckets?bucket=backups&tab=access'),
        '/buckets?bucket=backups&tab=access',
      );
    });

    test('Without a page, goes to the overview, the home', () {
      expect(RouteConfig.afterLogin(null), home);
      expect(RouteConfig.afterLogin(''), home);
    });

    test('Never leaves the console (no open redirect)', () {
      expect(RouteConfig.afterLogin('https://evil.example/phish'), home);
      expect(RouteConfig.afterLogin('//evil.example/phish'), home);
      expect(RouteConfig.afterLogin('javascript:alert(1)'), home);
      expect(RouteConfig.afterLogin('keys'), home);
    });

    test('Never goes back to the login itself', () {
      expect(RouteConfig.afterLogin(LoginScreen.navigator.path), home);
    });
  });

  group('RouteConfig.afterLogin (home)', () {
    test('The home is the root of the console', () {
      expect(OverviewScreen.navigator.path, '/');
      expect(RouteConfig.afterLogin('/'), '/');
      expect(
        RouteConfig.afterLogin('/?bucket=media&range=7d'),
        '/?bucket=media&range=7d',
      );
    });
  });

  group('RouteConfig.notFound', () {
    Future<GoRouter> pump(WidgetTester tester, String location) async {
      AppIntl.current = AppLocale.en;
      tester.view.physicalSize = const Size(1536, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        navigatorKey: navigatorKey,
        initialLocation: location,
        errorBuilder: RouteConfig.notFound,
        routes: [
          GoRoute(
            name: RouteNames.overview,
            path: '/',
            builder: (_, _) => const Text('home'),
          ),
          GoRoute(path: '/keys', builder: (_, _) => const Text('keys')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.dark,
          localizationsDelegates: AppIntl.delegates,
          supportedLocales: AppIntl.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('Shows its own page for an address that is none of ours', (
      tester,
    ) async {
      final intl = AppIntl.of(AppLocale.en);
      await pump(tester, '/bukets?bucket=media');
      expect(find.byType(NotFoundScreen), findsOneWidget);
      expect(find.text(intl.notFound.title), findsOneWidget);
      // What was asked for, with its query
      expect(find.text('/bukets?bucket=media'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Its button goes home, which exists', (tester) async {
      final intl = AppIntl.of(AppLocale.en);
      final router = await pump(tester, '/nope');
      await tester.tap(find.text(intl.notFound.action));
      await tester.pumpAndSettle();
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/');
    });

    testWidgets('Leaves the addresses that exist alone', (tester) async {
      await pump(tester, '/keys');
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(find.text('keys'), findsOneWidget);
    });
  });

  group('RouteConfig.closePopupsOnNavigation', () {
    late GlobalKey<NavigatorState> key;
    late GoRouter router;

    Future<void> openDialog(WidgetTester tester) async {
      showGeneralDialog(
        context: key.currentContext!,
        pageBuilder: (_, _, _) => const Text('dialog'),
      );
      await tester.pumpAndSettle();
      expect(find.text('dialog'), findsOneWidget);
    }

    setUp(() {
      key = GlobalKey<NavigatorState>();
      router = RouteConfig.closePopupsOnNavigation(
        GoRouter(
          navigatorKey: key,
          initialLocation: '/a',
          routes: [
            GoRoute(path: '/a', builder: (_, _) => const Text('page a')),
            GoRoute(path: '/b', builder: (_, _) => const Text('page b')),
          ],
        ),
        key,
      );
    });

    testWidgets('Closes a dialog left open when the location changes', (
      tester,
    ) async {
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await openDialog(tester);

      router.go('/b');
      await tester.pumpAndSettle();

      expect(find.text('dialog'), findsNothing);
      expect(find.text('page b'), findsOneWidget);
    });

    testWidgets('Keeps it while the location stays', (tester) async {
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await openDialog(tester);

      router.refresh();
      await tester.pumpAndSettle();

      expect(find.text('dialog'), findsOneWidget);
    });
  });
}
