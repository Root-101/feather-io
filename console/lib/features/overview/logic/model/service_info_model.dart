/// The process of the service
class ServiceInfoModel {
  final String version;
  final Duration uptime;
  final int memoryBytes;
  final int databaseBytes;

  ServiceInfoModel({
    required this.version,
    required this.uptime,
    required this.memoryBytes,
    required this.databaseBytes,
  });
}
