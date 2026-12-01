import 'package:console/app_exporter.dart';

class BucketsRepo {
  final BucketsClient _client;

  BucketsRepo(this._client);

  Future<List<BucketModel>> listBuckets({
    BucketSort sort = BucketSort.manual,
    String? token,
  }) async {
    try {
      final response = await _client.listBuckets(
        sort: sort.toParams(),
        token: token,
      );
      return response.map((e) => e.toModel()).toList();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<void> createBucket({
    required String name,
    String? description,
    int? color,
    String? token,
  }) async {
    try {
      await _client.createBucket(
        name: name,
        request: BucketCreateRequest(description: description, color: color),
        token: token,
      );
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<BucketModel> updateBucket({
    required String name,
    String? description,
    int? color,
    String? token,
  }) async {
    try {
      final response = await _client.updateBucket(
        name: name,
        request: BucketUpdateRequest(description: description, color: color),
        token: token,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<void> emptyBucket({required String name, String? token}) async {
    try {
      await _client.emptyBucket(name: name, token: token);
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<void> deleteBucket({required String name, String? token}) async {
    try {
      await _client.deleteBucket(name: name, token: token);
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<void> reorderBuckets({
    required List<String> names,
    String? token,
  }) async {
    try {
      await _client.reorderBuckets(
        request: BucketOrderRequest(buckets: names),
        token: token,
      );
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }
}

extension BucketResponseToModel on BucketResponse {
  BucketModel toModel() {
    return BucketModel(
      name: name,
      description: description,
      color: color,
      objectCount: objectCount,
      sizeBytes: sizeBytes,
      creationDate: creationDate,
      lastModified: lastModified,
    );
  }
}
