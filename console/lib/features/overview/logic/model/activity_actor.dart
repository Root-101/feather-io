/// Who made a change: the console, an S3 client with the root key or with an
/// access key, or nobody (an anonymous rule)
enum ActivityActor {
  console('console'),
  rootKey('root_key'),
  accessKey('access_key'),
  anonymous('anonymous');

  final String json;

  const ActivityActor(this.json);

  static ActivityActor fromJson(String json) =>
      values.where((actor) => actor.json == json).firstOrNull ?? rootKey;
}
