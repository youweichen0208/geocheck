import 'dart:typed_data';

import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

/// Shared test double: override only the operations a test actually exercises.
///
/// Keeping the defaults here means adding a repository method does not force
/// every widget test to grow a stub.
class FakeExperimentRepository implements ExperimentRepository {
  @override
  Future<List<NetworkFixture>> fixtures() async => const [];

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<ExperimentDetail> detail(String id) => throw UnimplementedError();

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async =>
      const ExperimentPage(items: [], nextCursor: null);

  @override
  Future<void> delete(String id) => throw UnimplementedError();

  @override
  Future<PhotoReceipt> uploadPhoto(
    String experimentId,
    Uint8List jpeg, {
    required String idempotencyKey,
  }) => throw UnimplementedError();
}
