import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

import '../../support/fake_experiment_repository.dart';

import 'package:geocheck/features/laboratory/lab_controller.dart';

final class _Attempt {
  _Attempt(this.key, this.sample);

  final String key;
  final ExperimentLocationSample sample;
}

final class _RetryRepository extends FakeExperimentRepository {
  final attempts = <_Attempt>[];

  @override
  Future<List<NetworkFixture>> fixtures() async => [];

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) async {
    attempts.add(_Attempt(idempotencyKey, sample));
    if (attempts.length == 1) {
      throw const ApiException('timeout', 'result unknown');
    }
    return _detail();
  }

  @override
  Future<ExperimentDetail> detail(String id) async => _detail();

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async =>
      const ExperimentPage(items: [], nextCursor: null);

  @override
  Future<void> delete(String id) async {}
}

void main() {
  test(
    'retry after timeout reuses the key and original captured timestamp',
    () async {
      final repository = _RetryRepository();
      final container = ProviderContainer(
        overrides: [experimentRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      final controller = container.read(labControllerProvider.notifier);
      controller.selectFixture('fx-tokyo-01');

      final first = await controller.submit(
        latitude: '35.68',
        longitude: '139.76',
        accuracy: '30',
      );
      final second = await controller.submit(
        latitude: '35.68',
        longitude: '139.76',
        accuracy: '30',
      );

      expect(first, isNull);
      expect(second, isNotNull);
      expect(repository.attempts, hasLength(2));
      expect(repository.attempts[0].key, repository.attempts[1].key);
      expect(
        repository.attempts[0].sample.capturedAt,
        repository.attempts[1].sample.capturedAt,
      );
    },
  );

  test('invalid form never reaches the repository', () async {
    final repository = _RetryRepository();
    final container = ProviderContainer(
      overrides: [experimentRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    final controller = container.read(labControllerProvider.notifier);
    controller.selectFixture('fx-tokyo-01');

    final result = await controller.submit(
      latitude: 'NaN',
      longitude: '0',
      accuracy: '-1',
    );

    expect(result, isNull);
    expect(
      container.read(labControllerProvider).fieldErrors.keys,
      containsAll(['latitude', 'accuracy']),
    );
    expect(repository.attempts, isEmpty);
  });
}

ExperimentDetail _detail() => ExperimentDetail(
  id: 'LAB-001',
  mode: ExperimentMode.synthetic,
  status: ExperimentStatus.evaluated,
  fixtureId: 'fx-tokyo-01',
  createdAt: DateTime.utc(2026, 11, 30),
  updatedAt: DateTime.utc(2026, 11, 30),
  location: null,
  network: null,
  evaluation: null,
  photo: null,
);
