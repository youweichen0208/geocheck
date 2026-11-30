import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/history/history_controller.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

import '../../support/fake_experiment_repository.dart';

final class _Repository extends FakeExperimentRepository {
  bool failDelete = true;

  final records = [
    _summary(
      'LAB-SYNTHETIC',
      ExperimentMode.synthetic,
      ExperimentResult.compatible,
    ),
    _summary('LAB-OBSERVED', ExperimentMode.observed, ExperimentResult.unknown),
  ];

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async {
    if (cursor == null) {
      return ExperimentPage(items: [records[0]], nextCursor: 'next');
    }
    return ExperimentPage(items: [records[1]], nextCursor: null);
  }

  @override
  Future<void> delete(String id) async {
    if (failDelete) throw const ApiException('network_unavailable', 'offline');
  }

  @override
  Future<List<NetworkFixture>> fixtures() async => [];

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<ExperimentDetail> detail(String id) => throw UnimplementedError();
}

void main() {
  test('filters apply across all fetched pages', () async {
    final repository = _Repository();
    final container = ProviderContainer(
      overrides: [experimentRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final controller = container.read(historyControllerProvider.notifier);
    await controller.refresh();

    controller.setModeFilter(HistoryModeFilter.observed);
    expect(
      container.read(historyControllerProvider).filteredRecords.single.id,
      'LAB-OBSERVED',
    );
    controller.setModeFilter(HistoryModeFilter.all);
    controller.setResultFilter(HistoryResultFilter.compatible);
    expect(
      container.read(historyControllerProvider).filteredRecords.single.id,
      'LAB-SYNTHETIC',
    );
  });

  test(
    'failed delete preserves records and successful delete removes one',
    () async {
      final repository = _Repository();
      final container = ProviderContainer(
        overrides: [experimentRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      final controller = container.read(historyControllerProvider.notifier);
      await controller.refresh();

      expect(await controller.delete('LAB-SYNTHETIC'), isFalse);
      expect(
        container.read(historyControllerProvider).records.data,
        hasLength(2),
      );
      repository.failDelete = false;
      expect(await controller.delete('LAB-SYNTHETIC'), isTrue);
      expect(
        container.read(historyControllerProvider).records.data?.single.id,
        'LAB-OBSERVED',
      );
    },
  );
}

ExperimentSummary _summary(
  String id,
  ExperimentMode mode,
  ExperimentResult result,
) => ExperimentSummary(
  id: id,
  mode: mode,
  status: ExperimentStatus.evaluated,
  createdAt: DateTime.utc(2026, 11, 30),
  result: result,
);
