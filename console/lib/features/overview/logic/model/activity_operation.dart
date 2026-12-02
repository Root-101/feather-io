/// A change of the storage, as the service names it
enum ActivityOperation {
  upload('upload'),
  copy('copy'),
  delete('delete'),
  deleteFolder('delete_folder'),
  bucketCreated('bucket_created'),
  bucketDeleted('bucket_deleted'),
  bucketEmptied('bucket_emptied');

  final String json;

  const ActivityOperation(this.json);

  /// An operation this console doesn't know yet is shown as an upload
  static ActivityOperation fromJson(String json) =>
      values.where((operation) => operation.json == json).firstOrNull ?? upload;
}
