import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class BucketsCubit extends Cubit<BucketsState>
    with GlobalEventBusCommunication<BucketsState> {
  final BucketsRepo _repo;
  final AuthCubit _auth;

  BucketsCubit(this._repo, this._auth) : super(const BucketsInitialState()) {
    // each section (browser, Buckets) has its own BucketsCubit: if another one
    // changes the buckets, this one reloads its list
    onBus<BucketChangedEvent>((event) {
      if (!identical(event.source, this)) load();
    });
  }

  /// Reloads the list after a change made from this section and notifies the
  /// others (the other bucket lists and the browser)
  Future<void> reloadAfterChange({
    required BucketChange change,
    required String bucketName,
    BucketModel? bucket,
  }) async {
    GlobalEventBus().fire(
      BucketChangedEvent(
        source: this,
        change: change,
        bucketName: bucketName,
        bucket: bucket,
      ),
    );
    await load();
  }

  /// Loads the list sorted by the service; without [sort], the one of the last
  /// load (so a reload from the bus keeps it)
  Future<void> load({BucketSort? sort}) async {
    final order = sort ?? state.sort;
    emit(BucketsSearchingState(buckets: state.buckets, sort: order));
    try {
      final buckets = await _repo.listBuckets(
        sort: order,
        token: _auth.auth?.accessToken,
      );
      emit(BucketsSearchOkState(buckets: buckets, sort: order));
    } catch (e) {
      emit(
        BucketsSearchErrorState(
          ExceptionConverter.parse(e),
          buckets: state.buckets,
          sort: order,
        ),
      );
    }
  }

  /// Moves the bucket at [oldIndex] to [newIndex] (its index once moved, as
  /// `onReorderItem` gives it) and saves the new manual order. The list changes
  /// at once; if saving fails, it is reloaded as the service has it
  Future<void> reorder(int oldIndex, int newIndex) async {
    final buckets = [...state.buckets];
    final moved = buckets.removeAt(oldIndex);
    buckets.insert(newIndex, moved);
    emit(BucketsReorderingState(buckets: buckets, sort: state.sort));
    try {
      await _repo.reorderBuckets(
        names: [for (final bucket in buckets) bucket.name],
        token: _auth.auth?.accessToken,
      );
      emit(BucketsReorderedOkState(buckets: buckets, sort: state.sort));
      GlobalEventBus().fire(
        BucketChangedEvent(
          source: this,
          change: BucketChange.reordered,
          bucketName: moved.name,
        ),
      );
    } catch (e) {
      emit(
        BucketsReorderingErrorState(
          ExceptionConverter.parse(e).intlMessage,
          buckets: buckets,
          sort: state.sort,
        ),
      );
      await load();
    }
  }

  Future<void> deleteBucket({required BucketModel bucket}) async {
    await _process(
      bucket: bucket,
      change: BucketChange.deleted,
      deleted: true,
      () =>
          _repo.deleteBucket(name: bucket.name, token: _auth.auth?.accessToken),
    );
  }

  Future<void> emptyBucket({required BucketModel bucket}) async {
    await _process(
      bucket: bucket,
      change: BucketChange.emptied,
      () =>
          _repo.emptyBucket(name: bucket.name, token: _auth.auth?.accessToken),
    );
  }

  /// Runs an action on the buckets and, if it succeeds, reloads the list
  Future<void> _process(
    Future<void> Function() action, {
    required BucketModel bucket,
    required BucketChange change,
    bool deleted = false,
  }) async {
    emit(BucketsUpdatingState(buckets: state.buckets, sort: state.sort));
    try {
      await action();
      emit(
        BucketsUpdatedOkState(
          buckets: state.buckets,
          sort: state.sort,
          deletedBucket: deleted ? bucket.name : null,
        ),
      );
    } catch (e) {
      emit(
        BucketsUpdatingErrorState(
          ExceptionConverter.parse(e).intlMessage,
          buckets: state.buckets,
          sort: state.sort,
        ),
      );
      return;
    }
    await reloadAfterChange(change: change, bucketName: bucket.name);
  }
}

abstract class BucketsState {
  final List<BucketModel> buckets;

  /// The order the list was loaded in
  final BucketSort sort;

  const BucketsState({this.buckets = const [], this.sort = BucketSort.manual});
}

final class BucketsInitialState extends BucketsState {
  const BucketsInitialState();
}

//------------------------- LOADING -------------------------\\
final class BucketsSearchingState extends BucketsState {
  const BucketsSearchingState({super.buckets, super.sort});
}

final class BucketsSearchOkState extends BucketsState {
  const BucketsSearchOkState({super.buckets, super.sort});
}

final class BucketsSearchErrorState extends BucketsState {
  final GlobalException exception;

  const BucketsSearchErrorState(this.exception, {super.buckets, super.sort});
}

//------------------------- PROCESSING -------------------------\\
final class BucketsUpdatingState extends BucketsState {
  const BucketsUpdatingState({super.buckets, super.sort});
}

final class BucketsUpdatedOkState extends BucketsState {
  /// The bucket the action deleted, so a screen showing it can move on
  final String? deletedBucket;

  const BucketsUpdatedOkState({super.buckets, super.sort, this.deletedBucket});
}

final class BucketsUpdatingErrorState extends BucketsState {
  final String message;

  const BucketsUpdatingErrorState(this.message, {super.buckets, super.sort});
}

//------------------------- REORDERING -------------------------\\
/// The list already shows the new order while it is saved (no loading veil)
final class BucketsReorderingState extends BucketsState {
  const BucketsReorderingState({super.buckets, super.sort});
}

final class BucketsReorderedOkState extends BucketsState {
  const BucketsReorderedOkState({super.buckets, super.sort});
}

final class BucketsReorderingErrorState extends BucketsState {
  final String message;

  const BucketsReorderingErrorState(this.message, {super.buckets, super.sort});
}
