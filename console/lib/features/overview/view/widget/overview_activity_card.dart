import 'package:console/app_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// The last changes of the storage, newest first. A row opens the folder of
/// its object in the browser
class OverviewActivityCard extends StatelessWidget {
  final List<ActivityEntryModel> activity;

  const OverviewActivityCard({required this.activity, super.key});

  @override
  Widget build(BuildContext context) {
    final padding = app.dimensions.padding.l;
    return OverviewCard(
      padding: EdgeInsets.only(top: padding, bottom: app.dimensions.padding.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              padding,
              0,
              padding,
              app.dimensions.padding.s,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OverviewCardTitle(app.intl.overview.activity),
                Text(
                  app.intl.overview.activityNote,
                  style: app.textTheme.bodySmall?.copyWith(
                    color: app.colors.neutral.grey3,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: activity.isEmpty
                ? Center(
                    child: Text(
                      app.intl.overview.noChanges,
                      style: app.textTheme.bodyMedium?.copyWith(
                        color: app.colors.neutral.grey3,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: activity.length,
                    itemBuilder: (context, index) =>
                        _ActivityRow(entry: activity[index]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatefulWidget {
  final ActivityEntryModel entry;

  const _ActivityRow({required this.entry});

  @override
  State<_ActivityRow> createState() => _ActivityRowState();
}

class _ActivityRowState extends State<_ActivityRow> {
  bool _hovered = false;

  ActivityEntryModel get entry => widget.entry;

  /// The object, the folder or, for what has neither, what happened
  String get _title {
    final intl = app.intl.overview;
    return switch (entry.operation) {
      ActivityOperation.bucketCreated => intl.operations.bucketCreated,
      ActivityOperation.bucketDeleted => intl.operations.bucketDeleted,
      ActivityOperation.bucketEmptied => intl.operations.bucketEmptied,
      _ => entry.key ?? intl.objectsDeleted(count: entry.objects ?? 0),
    };
  }

  String get _operation {
    final operations = app.intl.overview.operations;
    return switch (entry.operation) {
      ActivityOperation.upload => operations.upload,
      ActivityOperation.copy => operations.copy,
      ActivityOperation.delete => operations.delete,
      ActivityOperation.deleteFolder => operations.deleteFolder,
      ActivityOperation.bucketCreated => operations.bucketCreated,
      ActivityOperation.bucketDeleted => operations.bucketDeleted,
      ActivityOperation.bucketEmptied => operations.bucketEmptied,
    };
  }

  String get _actor {
    final actors = app.intl.overview.actors;
    return switch (entry.actor) {
      ActivityActor.accessKey => entry.actorName ?? actors.rootKey,
      ActivityActor.console => actors.console,
      ActivityActor.rootKey => actors.rootKey,
      ActivityActor.anonymous => actors.anonymous,
    };
  }

  /// The size of what was written or, for a folder or a bucket, how many
  /// objects went away with it
  String get _amount {
    if (entry.sizeBytes != null) {
      return app.storageFormatter.formatSize(entry.sizeBytes!);
    }
    final objects = entry.objects;
    final several =
        entry.operation == ActivityOperation.deleteFolder ||
        entry.operation == ActivityOperation.bucketEmptied;
    if (several && objects != null) {
      return app.intl.overview.objects(
        count: objects,
        formatted: OverviewFormat.number(objects),
      );
    }
    return '';
  }

  (SvgAsset, Color, Color) get _icon {
    final icons = app.assets.icons;
    return switch (entry.operation) {
      ActivityOperation.upload => (
        icons.actions.upload,
        app.colors.chart.incoming.withValues(alpha: 0.18),
        app.colors.neutral.grey2,
      ),
      ActivityOperation.copy => (
        icons.actions.copy,
        app.colors.primary.background3,
        app.colors.neutral.grey2,
      ),
      ActivityOperation.bucketCreated => (
        icons.storage.bucket,
        app.colors.primary.background3,
        app.colors.neutral.grey2,
      ),
      _ => (
        icons.actions.delete,
        app.colors.primary.error.withValues(alpha: 0.2),
        app.colors.primary.error,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (icon, chip, tint) = _icon;
    final muted = app.textTheme.bodySmall?.copyWith(
      color: app.colors.neutral.grey3,
    );
    // A deleted bucket has nothing to open
    final opens = entry.operation != ActivityOperation.bucketDeleted;
    return InkWell(
      onTap: opens
          ? () => RouteNames.openBrowserFolder(entry.bucket, entry.folder)
          : null,
      onHover: (hovered) => setState(() => _hovered = hovered),
      child: Container(
        height: 50,
        padding: EdgeInsets.symmetric(horizontal: app.dimensions.padding.l),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: app.colors.neutral.white.withValues(alpha: 0.08),
            ),
          ),
        ),
        child: Row(
          children: [
            Tooltip(
              message: _operation,
              child: Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: chip, shape: BoxShape.circle),
                child: icon.build(size: 16, color: tint),
              ),
            ),
            app.dimensions.padding.m.gap(),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title,
                    overflow: TextOverflow.ellipsis,
                    style: app.textTheme.bodyMedium?.copyWith(
                      decoration: _hovered && opens
                          ? TextDecoration.underline
                          : null,
                    ),
                  ),
                  Text(
                    '${entry.bucket} · $_actor',
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ],
              ),
            ),
            app.dimensions.padding.m.gap(),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _amount,
                  style: app.textTheme.bodySmall?.copyWith(
                    color: app.colors.neutral.grey2,
                  ),
                ),
                Text(OverviewFormat.age(entry.at), style: muted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
