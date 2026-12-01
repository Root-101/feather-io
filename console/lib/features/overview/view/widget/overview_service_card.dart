import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// The process of the service: its version, how long it has been up and what
/// it takes
class OverviewServiceCard extends StatelessWidget {
  final ServiceInfoModel service;

  const OverviewServiceCard({required this.service, super.key});

  @override
  Widget build(BuildContext context) {
    final intl = app.intl.overview;
    final rows = [
      (intl.version, service.version),
      (intl.uptime, OverviewFormat.uptime(service.uptime)),
      (intl.memory, app.storageFormatter.formatSize(service.memoryBytes)),
      (intl.database, app.storageFormatter.formatSize(service.databaseBytes)),
    ];
    return OverviewCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          OverviewCardTitle(intl.service),
          app.dimensions.padding.xs.gap(),
          for (final (label, value) in rows) ...[
            app.dimensions.padding.xs.gap(),
            OverviewDetailRow(label: label, value: value),
          ],
        ],
      ),
    );
  }
}
