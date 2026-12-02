/// A bucket in the list of the biggest ones
class BucketSizeModel {
  final String name;
  final int objects;
  final int sizeBytes;

  BucketSizeModel({
    required this.name,
    required this.objects,
    required this.sizeBytes,
  });
}
