import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

enum HistoryModeFilter { all, observed, synthetic }

enum HistoryResultFilter { all, compatible, different, unknown, unevaluated }

final class HistoryState {
  const HistoryState({
    this.records = const LoadState<List<ExperimentSummary>>.idle(),
    this.modeFilter = HistoryModeFilter.all,
    this.resultFilter = HistoryResultFilter.all,
    this.deletingIds = const {},
    this.deletionError,
  });

  final LoadState<List<ExperimentSummary>> records;
  final HistoryModeFilter modeFilter;
  final HistoryResultFilter resultFilter;
  final Set<String> deletingIds;
  final Object? deletionError;

  List<ExperimentSummary> get filteredRecords {
    final items = records.data ?? const <ExperimentSummary>[];
    return items.where((item) {
      final modeMatches = switch (modeFilter) {
        HistoryModeFilter.all => true,
        HistoryModeFilter.observed => item.mode == ExperimentMode.observed,
        HistoryModeFilter.synthetic => item.mode == ExperimentMode.synthetic,
      };
      final resultMatches = switch (resultFilter) {
        HistoryResultFilter.all => true,
        HistoryResultFilter.unevaluated => item.result == null,
        HistoryResultFilter.compatible =>
          item.result == ExperimentResult.compatible,
        HistoryResultFilter.different =>
          item.result == ExperimentResult.different,
        HistoryResultFilter.unknown => item.result == ExperimentResult.unknown,
      };
      return modeMatches && resultMatches;
    }).toList();
  }

  HistoryState copyWith({
    LoadState<List<ExperimentSummary>>? records,
    HistoryModeFilter? modeFilter,
    HistoryResultFilter? resultFilter,
    Set<String>? deletingIds,
    Object? deletionError,
    bool clearDeletionError = false,
  }) {
    return HistoryState(
      records: records ?? this.records,
      modeFilter: modeFilter ?? this.modeFilter,
      resultFilter: resultFilter ?? this.resultFilter,
      deletingIds: deletingIds ?? this.deletingIds,
      deletionError: clearDeletionError
          ? null
          : deletionError ?? this.deletionError,
    );
  }
}

final historyControllerProvider =
    NotifierProvider<HistoryController, HistoryState>(HistoryController.new);

final class HistoryController extends Notifier<HistoryState> {
  int _generation = 0;

  @override
  HistoryState build() => const HistoryState();

  Future<void> refresh() async {
    final generation = ++_generation;
    state = state.copyWith(records: state.records.loading());
    try {
      final all = <ExperimentSummary>[];
      final seenCursors = <String>{};
      String? cursor;
      do {
        final page = await ref
            .read(experimentRepositoryProvider)
            .page(limit: 50, cursor: cursor);
        all.addAll(page.items);
        cursor = page.nextCursor;
        if (cursor != null && !seenCursors.add(cursor)) {
          throw const ApiException('invalid_response', '分页游标重复');
        }
      } while (cursor != null);
      if (generation != _generation) return;
      state = state.copyWith(
        records: all.isEmpty
            ? const LoadState(status: LoadStatus.empty, data: [])
            : state.records.success(all),
      );
    } on Object catch (error) {
      if (generation == _generation) {
        state = state.copyWith(records: state.records.failure(error));
      }
    }
  }

  void setModeFilter(HistoryModeFilter value) {
    state = state.copyWith(modeFilter: value);
  }

  void setResultFilter(HistoryResultFilter value) {
    state = state.copyWith(resultFilter: value);
  }

  Future<bool> delete(String id) async {
    if (state.deletingIds.contains(id)) return false;
    state = state.copyWith(
      deletingIds: {...state.deletingIds, id},
      clearDeletionError: true,
    );
    try {
      await ref.read(experimentRepositoryProvider).delete(id);
      final remaining = (state.records.data ?? const <ExperimentSummary>[])
          .where((item) => item.id != id)
          .toList();
      state = state.copyWith(
        records: remaining.isEmpty
            ? const LoadState(status: LoadStatus.empty, data: [])
            : state.records.success(remaining),
        deletingIds: {...state.deletingIds}..remove(id),
      );
      return true;
    } on Object catch (error) {
      state = state.copyWith(
        deletingIds: {...state.deletingIds}..remove(id),
        deletionError: error,
      );
      return false;
    }
  }
}
