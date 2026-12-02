import 'dart:async';

import 'package:console/app_exporter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The *Overview*: what the service is doing now, asked every few seconds,
/// and the history of a range, asked when it opens, when the bucket or the
/// range change and once a minute. It only asks while it is active (the
/// section is the one shown and the tab is visible)
class OverviewCubit extends Cubit<OverviewState>
    with GlobalEventBusCommunication<OverviewState> {
  /// How often it asks for what is happening now
  static const Duration statsEvery = Duration(seconds: 2);

  /// How often it asks for the history: its finest point is a minute
  static const Duration historyEvery = Duration(minutes: 1);

  final OverviewRepo _repo;
  final AuthCubit _auth;

  Timer? _statsTimer;
  Timer? _historyTimer;
  bool _active = false;

  /// One request of each kind at a time: a slow answer is not asked again
  bool _loadingStats = false;
  bool _loadingHistory = false;

  OverviewCubit(this._repo, this._auth) : super(const OverviewInitialState());

  /// Shows [bucket] (null for every bucket) in [range]. What was loaded for
  /// another bucket is not shown meanwhile; another range keeps what is
  /// happening now
  void open({required OverviewRange range, String? bucket}) {
    final sameBucket = state.opened && bucket == state.bucket;
    if (sameBucket && range == state.range) return;
    emit(
      OverviewSearchingState(
        bucket: bucket,
        range: range,
        stats: sameBucket ? state.stats : null,
        live: sameBucket && state.live,
      ),
    );
    if (_active) _restart();
  }

  /// Starts asking (at once, then by its timers) or stops
  void setActive(bool active) {
    if (active == _active) return;
    _active = active;
    if (active && state.opened) {
      _restart();
    } else {
      _stop();
    }
  }

  /// After an error: asks again
  void retry() {
    if (!state.opened) return;
    emit(
      OverviewSearchingState(
        bucket: state.bucket,
        range: state.range,
        stats: state.stats,
        history: state.history,
        live: state.live,
      ),
    );
    if (_active) _restart();
  }

  void _restart() {
    _stop();
    _loadStats();
    _loadHistory();
    _statsTimer = Timer.periodic(statsEvery, (_) => _loadStats());
    _historyTimer = Timer.periodic(historyEvery, (_) => _loadHistory());
  }

  void _stop() {
    _statsTimer?.cancel();
    _historyTimer?.cancel();
  }

  Future<void> _loadStats() async {
    if (_loadingStats) return;
    _loadingStats = true;
    final bucket = state.bucket;
    try {
      final stats = await _repo.getStats(
        bucket: bucket,
        token: _auth.auth?.accessToken,
      );
      // Another bucket was picked meanwhile: this answer is stale
      if (isClosed || bucket != state.bucket) return;
      _show(stats: stats, live: true);
    } catch (e) {
      if (isClosed || bucket != state.bucket) return;
      _fail(ExceptionConverter.parse(e));
    } finally {
      _loadingStats = false;
    }
  }

  Future<void> _loadHistory() async {
    if (_loadingHistory) return;
    _loadingHistory = true;
    final bucket = state.bucket;
    final range = state.range;
    try {
      final history = await _repo.getHistory(
        range: range,
        bucket: bucket,
        token: _auth.auth?.accessToken,
      );
      if (isClosed || bucket != state.bucket || range != state.range) return;
      _show(history: history);
    } catch (e) {
      if (isClosed || bucket != state.bucket || range != state.range) return;
      _fail(ExceptionConverter.parse(e));
    } finally {
      _loadingHistory = false;
    }
  }

  /// New data: once both halves are there the screen has what it shows
  void _show({
    OverviewStatsModel? stats,
    OverviewHistoryModel? history,
    bool? live,
  }) {
    final newStats = stats ?? state.stats;
    final newHistory = history ?? state.history;
    final ready = newStats != null && newHistory != null;
    emit(
      ready
          ? OverviewSearchOkState(
              bucket: state.bucket,
              range: state.range,
              stats: newStats,
              history: newHistory,
              live: live ?? state.live,
            )
          : OverviewSearchingState(
              bucket: state.bucket,
              range: state.range,
              stats: newStats,
              history: newHistory,
              live: live ?? state.live,
            ),
    );
  }

  /// A request failed. With something to show it stays, marked as not live,
  /// and the timers keep asking; with nothing, the screen shows the error
  void _fail(GlobalException exception) {
    if (state.stats != null && state.history != null) {
      emit(
        OverviewSearchOkState(
          bucket: state.bucket,
          range: state.range,
          stats: state.stats,
          history: state.history,
          live: false,
        ),
      );
    } else {
      _stop();
      emit(
        OverviewSearchErrorState(
          exception,
          bucket: state.bucket,
          range: state.range,
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _stop();
    return super.close();
  }
}

abstract class OverviewState {
  /// Null for every bucket
  final String? bucket;
  final OverviewRange range;
  final OverviewStatsModel? stats;
  final OverviewHistoryModel? history;

  /// Whether the last answer about now arrived; false while the service
  /// doesn't answer
  final bool live;

  const OverviewState({
    this.bucket,
    this.range = OverviewRange.day,
    this.stats,
    this.history,
    this.live = false,
  });

  /// Whether a bucket and a range were asked for
  bool get opened => this is! OverviewInitialState;
}

final class OverviewInitialState extends OverviewState {
  const OverviewInitialState();
}

//------------------------- LOADING -------------------------\
final class OverviewSearchingState extends OverviewState {
  const OverviewSearchingState({
    super.bucket,
    super.range,
    super.stats,
    super.history,
    super.live,
  });
}

final class OverviewSearchOkState extends OverviewState {
  const OverviewSearchOkState({
    super.bucket,
    super.range,
    super.stats,
    super.history,
    super.live,
  });
}

final class OverviewSearchErrorState extends OverviewState {
  final GlobalException exception;

  const OverviewSearchErrorState(this.exception, {super.bucket, super.range});
}
