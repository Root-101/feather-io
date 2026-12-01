import 'package:console/app_exporter.dart';

class BrowserRepo {
  final BrowserClient client;

  BrowserRepo(this.client);

  Future<ListObjectsModel> listObjects({
    required String bucket,
    String? token,
    String? prefix,
    String? delimiter,
    int? maxKeys,
    String? continuationToken,
  }) async {
    try {
      final response = await client.listObjects(
        token: token,
        bucket: bucket,
        prefix: prefix,
        delimiter: delimiter,
        maxKeys: maxKeys,
        continuationToken: continuationToken,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  /// The page of [prefix] that starts at [offset], as [query] asks: the
  /// service searches, filters and sorts the whole folder
  Future<ListObjectsModel> searchObjects({
    required String bucket,
    required ObjectQuery query,
    required int offset,
    String? token,
    String? prefix,
    int? maxKeys,
  }) async {
    try {
      final response = await client.searchObjects(
        token: token,
        bucket: bucket,
        prefix: prefix,
        maxKeys: maxKeys,
        query: query.toParams(),
        offset: offset,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  /// Deletes objects and folders (keys ending in `/`) with all their content
  Future<void> deleteObjects({
    required String bucket,
    required List<String> keys,
    String? token,
  }) async {
    try {
      final objects = keys.where((key) => !key.endsWith('/')).toList();
      if (objects.isNotEmpty) {
        await client.deleteObjects(token: token, bucket: bucket, keys: objects);
      }
      for (final folder in keys.where((key) => key.endsWith('/'))) {
        await client.deleteFolder(token: token, bucket: bucket, prefix: folder);
      }
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<void> createFolder({
    required String bucket,
    required String key,
    String? token,
  }) async {
    try {
      await client.createFolder(bucket: bucket, key: key, token: token);
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<void> copyObject({
    required String sourceBucket,
    required String sourceKey,
    required String bucket,
    required String key,
    String? token,
  }) async {
    try {
      await client.copyObject(
        sourceBucket: sourceBucket,
        sourceKey: sourceKey,
        bucket: bucket,
        key: key,
        token: token,
      );
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<ObjectInfoModel> headObject({
    required String bucket,
    required String key,
    String? token,
  }) async {
    try {
      final response = await client.headObject(
        bucket: bucket,
        key: key,
        token: token,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<ObjectDataModel> getObject({
    required String bucket,
    required String key,
    String? token,
  }) async {
    try {
      final response = await client.getObject(
        token: token,
        bucket: bucket,
        key: key,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }

  Future<SharedLinkModel> presign({
    required String bucket,
    required String key,
    required Duration expiresIn,
    String? token,
  }) async {
    try {
      final response = await client.presign(
        bucket: bucket,
        key: key,
        expiresIn: expiresIn,
        token: token,
      );
      return response.toModel();
    } catch (e) {
      throw ExceptionConverter.parse(e);
    }
  }
}

extension ListObjectsResponseToModel on ListObjectsResponse {
  ListObjectsModel toModel() {
    return ListObjectsModel(
      bucketName: bucketName,
      prefix: prefix,
      delimiter: delimiter,
      objects: contents.map((e) => e.toModel()).toList(),
      commonPrefixes: commonPrefixes,
      isTruncated: isTruncated,
      nextContinuationToken: nextContinuationToken,
      totalKeys: totalKeys,
    );
  }
}

extension ObjectResponseToModel on ObjectResponse {
  BrowserObjectModel toModel() {
    return BrowserObjectModel(
      key: key,
      sizeBytes: sizeBytes,
      lastModified: lastModified,
    );
  }
}

extension PresignResponseToModel on PresignResponse {
  SharedLinkModel toModel() {
    return SharedLinkModel(url: url, expiresAt: expiresAt.toLocal());
  }
}

extension ObjectInfoResponseToModel on ObjectInfoResponse {
  ObjectInfoModel toModel() {
    return ObjectInfoModel(
      contentType: contentType,
      sizeBytes: sizeBytes,
      lastModified: lastModified,
    );
  }
}

extension ObjectDataResponseToModel on ObjectDataResponse {
  ObjectDataModel toModel() {
    return ObjectDataModel(bytes: bytes, contentType: contentType);
  }
}
