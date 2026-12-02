import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// The page of an address the console doesn't have (a misspelled or an old
/// link): what was asked for and a way home. It stands alone, without the
/// rail, like the login
class NotFoundScreen extends StatelessWidget {
  /// The address asked for, as it is in the URL (`/bukets?bucket=a`)
  final String location;

  const NotFoundScreen({required this.location, super.key});

  @override
  Widget build(BuildContext context) {
    final intl = app.intl.notFound;
    return Scaffold(
      backgroundColor: app.colors.primary.background1,
      // Scaffold gives its body loose constraints: the dots cover it all
      body: SizedBox.expand(
        child: CustomPaint(
          painter: GridDotPainter(
            radius: 1.5,
            color: app.colors.neutral.white.withValues(alpha: 0.07),
          ),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(app.dimensions.padding.xxl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(app.assets.appIcon, width: 64, height: 64),
                    app.dimensions.padding.xxl.gap(),
                    Text(
                      intl.code,
                      style: app.textTheme.labelLarge?.copyWith(
                        color: app.colors.primary.secondary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    app.dimensions.padding.s.gap(),
                    Text(
                      intl.title,
                      textAlign: TextAlign.center,
                      style: app.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    app.dimensions.padding.m.gap(),
                    Text(
                      intl.description,
                      textAlign: TextAlign.center,
                      style: app.textTheme.bodyLarge?.copyWith(
                        color: app.colors.neutral.grey3,
                      ),
                    ),
                    app.dimensions.padding.xl.gap(),
                    // What was asked for, as it was typed
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: app.dimensions.padding.m,
                        vertical: app.dimensions.padding.s,
                      ),
                      decoration: BoxDecoration(
                        color: app.colors.primary.background3,
                        borderRadius: app.dimensions.border.borderRadius.s,
                        border: Border.all(color: app.colors.neutral.grey5),
                      ),
                      child: Text(
                        location,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: app.textTheme.bodyMedium?.copyWith(
                          fontFamily: 'monospace',
                          color: app.colors.neutral.grey2,
                        ),
                      ),
                    ),
                    (2 * app.dimensions.padding.xl).gap(),
                    PrimaryButton.primary(
                      title: intl.action,
                      onPressed: () => app.navigator.go(RouteNames.overview),
                      w: 320,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
