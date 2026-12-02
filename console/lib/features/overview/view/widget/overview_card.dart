import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// A panel of the *Overview*: `background2` with a `grey5` border
class OverviewCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const OverviewCard({required this.child, this.padding, super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding ?? EdgeInsets.all(app.dimensions.padding.l),
      decoration: BoxDecoration(
        color: app.colors.primary.background2,
        border: Border.all(color: app.colors.neutral.grey5),
        borderRadius: app.dimensions.border.borderRadius.m,
      ),
      child: child,
    );
  }
}

/// The title of a panel
class OverviewCardTitle extends StatelessWidget {
  final String title;

  const OverviewCardTitle(this.title, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: app.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

/// The mark of a series next to its name: a short line in its color
class OverviewSwatch extends StatelessWidget {
  final Color color;

  const OverviewSwatch(this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 3,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

/// A label and its value on one line (`Version` · `1.4.0`)
class OverviewDetailRow extends StatelessWidget {
  final String label;
  final String value;

  const OverviewDetailRow({
    required this.label,
    required this.value,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: app.textTheme.bodySmall?.copyWith(
              color: app.colors.neutral.grey3,
            ),
          ),
        ),
        app.dimensions.padding.s.gap(),
        Text(
          value,
          style: app.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
