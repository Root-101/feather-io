/// What a reconciliation found in the volume and fixed in `object_meta`.
class ReconcileResult {
  /// Objects and folders seen on disk
  int files = 0;

  /// Rows created for files the table didn't know
  int added = 0;

  /// Rows whose size or date no longer matched their file
  int updated = 0;

  /// Rows whose file is gone
  int removed = 0;

  /// Files whose name is not a valid key: they can't be served
  int skipped = 0;

  /// Files or folders that could not be read
  int errors = 0;

  void add(ReconcileResult other) {
    files += other.files;
    added += other.added;
    updated += other.updated;
    removed += other.removed;
    skipped += other.skipped;
    errors += other.errors;
  }

  /// For the log
  Map<String, Object> get fields => {
    'files': files,
    'added': added,
    'updated': updated,
    'removed': removed,
    'skipped': skipped,
    'errors': errors,
  };
}
