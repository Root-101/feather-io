import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// What is loading, breathing: its [child] fades in and out slowly. With
/// "reduce motion" it stays still
class OverviewPulse extends StatefulWidget {
  final Widget child;

  const OverviewPulse({required this.child, super.key});

  @override
  State<OverviewPulse> createState() => _OverviewPulseState();
}

class _OverviewPulseState extends State<OverviewPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: app.intl.common.loading,
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.45, end: 1).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
        ),
        child: widget.child,
      ),
    );
  }
}

/// The place of a text or a figure that is loading: a rounded block
class OverviewBone extends StatelessWidget {
  final double? width;
  final double height;

  /// A circle of [height] instead of a block
  final bool round;

  const OverviewBone({
    required this.height,
    this.width,
    this.round = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: round ? height : width,
      height: height,
      decoration: BoxDecoration(
        color: app.colors.primary.background3,
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round ? null : app.dimensions.border.borderRadius.xs,
      ),
    );
  }
}

/// The *Overview* while its first answer is on its way: the same panels, with
/// blocks where their numbers will be
class OverviewSkeleton extends StatelessWidget {
  /// Whether the panel of the process is shown (only with every bucket)
  final bool service;

  const OverviewSkeleton({required this.service, super.key});

  @override
  Widget build(BuildContext context) {
    final gap = app.dimensions.padding.l;
    return OverviewPulse(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: OverviewTiles.height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 5; i++) ...[
                  if (i > 0) gap.gap(),
                  const Expanded(child: _TileSkeleton()),
                ],
              ],
            ),
          ),
          gap.gap(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Expanded(
                  child: OverviewCard(child: OverviewTransferSkeleton()),
                ),
                gap.gap(),
                const SizedBox(width: 380, child: _ActivitySkeleton()),
                gap.gap(),
                SizedBox(
                  width: 300,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Expanded(
                        child: OverviewCard(child: OverviewStorageSkeleton()),
                      ),
                      if (service) ...[
                        gap.gap(),
                        const OverviewCard(child: _LinesSkeleton(lines: 5)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TileSkeleton extends StatelessWidget {
  const _TileSkeleton();

  @override
  Widget build(BuildContext context) {
    return OverviewCard(
      padding: EdgeInsets.symmetric(
        horizontal: app.dimensions.padding.l,
        vertical: app.dimensions.padding.m,
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          OverviewBone(width: 110, height: 10),
          OverviewBone(width: 70, height: 24),
          OverviewBone(width: 80, height: 10),
        ],
      ),
    );
  }
}

/// The inside of the transfer panel while its range loads: its title, its
/// four totals and the place of the chart
class OverviewTransferSkeleton extends StatelessWidget {
  /// Whether the title is a block too (the panel shows its real one when
  /// only its range is loading)
  final bool title;

  const OverviewTransferSkeleton({this.title = true, super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title) ...[
          const OverviewBone(width: 180, height: 16),
          app.dimensions.padding.l.gap(),
        ],
        Row(
          children: [
            for (var i = 0; i < 4; i++)
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverviewBone(width: 70, height: 10),
                    SizedBox(height: 8),
                    OverviewBone(width: 100, height: 20),
                    SizedBox(height: 8),
                    OverviewBone(width: 80, height: 10),
                  ],
                ),
              ),
          ],
        ),
        app.dimensions.padding.l.gap(),
        const Expanded(
          child: OverviewBone(width: double.infinity, height: double.infinity),
        ),
      ],
    );
  }
}

/// The inside of the storage panel while it loads: its size and its buckets
class OverviewStorageSkeleton extends StatelessWidget {
  /// Whether the title is a block too
  final bool title;

  const OverviewStorageSkeleton({this.title = true, super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title) const OverviewBone(width: 90, height: 16),
        app.dimensions.padding.m.gap(),
        const OverviewBone(width: 140, height: 28),
        app.dimensions.padding.s.gap(),
        const OverviewBone(width: 120, height: 10),
        app.dimensions.padding.l.gap(),
        const Expanded(child: _LinesSkeleton(lines: 4, title: false)),
      ],
    );
  }
}

class _ActivitySkeleton extends StatelessWidget {
  const _ActivitySkeleton();

  @override
  Widget build(BuildContext context) {
    return OverviewCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const OverviewBone(width: 140, height: 16),
          app.dimensions.padding.s.gap(),
          const OverviewBone(width: 200, height: 10),
          app.dimensions.padding.l.gap(),
          // As many rows as fit: the panel is as tall as the window allows
          Expanded(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: double.infinity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 12; i++)
                      Padding(
                        padding: EdgeInsets.only(
                          bottom: app.dimensions.padding.l,
                        ),
                        child: Row(
                          children: [
                            const OverviewBone(height: 32, round: true),
                            app.dimensions.padding.m.gap(),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  OverviewBone(width: 170, height: 12),
                                  SizedBox(height: 8),
                                  OverviewBone(width: 110, height: 10),
                                ],
                              ),
                            ),
                            const OverviewBone(width: 50, height: 10),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A title and some lines of a label and its value
class _LinesSkeleton extends StatelessWidget {
  final int lines;
  final bool title;

  const _LinesSkeleton({required this.lines, this.title = true});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < lines; i++) ...[
          if (i > 0) app.dimensions.padding.m.gap(),
          if (i == 0 && title)
            const OverviewBone(width: 80, height: 16)
          else
            const Row(
              children: [
                OverviewBone(width: 90, height: 10),
                Spacer(),
                OverviewBone(width: 50, height: 10),
              ],
            ),
        ],
      ],
    );
  }
}
