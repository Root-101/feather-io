import 'package:console/app_exporter.dart';

/// One change of the storage in the recent activity
class ActivityEntryModel {
  final DateTime at;
  final ActivityOperation operation;
  final String bucket;

  /// The object or the folder; null for what changes a whole bucket and for a
  /// delete of several objects
  final String? key;

  /// The bytes of an upload or a copy
  final int? sizeBytes;

  /// The objects deleted
  final int? objects;
  final ActivityActor actor;

  /// The name of the access key
  final String? actorName;

  ActivityEntryModel({
    required this.at,
    required this.operation,
    required this.bucket,
    required this.actor,
    this.key,
    this.sizeBytes,
    this.objects,
    this.actorName,
  });

  /// The folder of [key] to open in the browser (`photos/2026/`, empty for the
  /// root of the bucket)
  String get folder {
    final path = key ?? '';
    if (path.isEmpty) return '';
    // A deleted folder is gone: its parent is the one to open
    final end = path.endsWith('/') ? path.length - 1 : path.length;
    final slash = path.lastIndexOf('/', end - 1);
    return slash < 0 ? '' : path.substring(0, slash + 1);
  }
}
