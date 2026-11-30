import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:geocheck/features/camera/camera_adapter.dart';
import 'package:geocheck/features/camera/photo_draft_controller.dart';
import 'package:geocheck/features/camera/photo_saver.dart';
import 'package:geocheck/features/camera/watermark.dart';
import 'package:geocheck/features/camera/watermark_renderer.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

final class _Renderer implements WatermarkRenderer {
  final specs = <WatermarkSpec>[];

  @override
  Future<Uint8List> renderJpeg(Uint8List cameraJpeg, WatermarkSpec spec) async {
    specs.add(spec);
    return Uint8List.fromList([
      ...cameraJpeg,
      spec.experimentId == null ? 0 : 1,
    ]);
  }
}

final class _Saver implements PhotoSaver {
  final saved = <Uint8List>[];

  @override
  Future<void> saveJpeg(Uint8List bytes) async {
    saved.add(Uint8List.fromList(bytes));
  }
}

final class _Upload {
  const _Upload(this.id, this.bytes, this.key);

  final String id;
  final Uint8List bytes;
  final String key;
}

final class _Repository implements ExperimentRepository {
  final uploads = <_Upload>[];
  bool failNextUpload = true;

  @override
  Future<List<NetworkFixture>> fixtures() async => [];

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async {
    if (cursor != null) {
      return const ExperimentPage(items: [], nextCursor: null);
    }
    return ExperimentPage(
      items: [
        _summary('LAB-EVALUATED', ExperimentStatus.evaluated),
        _summary('LAB-COMPLETED', ExperimentStatus.completed),
      ],
      nextCursor: null,
    );
  }

  @override
  Future<ExperimentDetail> detail(String id) async => _detail(id);

  @override
  Future<void> delete(String id) async {}

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<PhotoReceipt> uploadPhoto(
    String experimentId,
    Uint8List jpeg, {
    required String idempotencyKey,
  }) async {
    uploads.add(
      _Upload(experimentId, Uint8List.fromList(jpeg), idempotencyKey),
    );
    if (failNextUpload) {
      failNextUpload = false;
      throw const CameraAccessException('timeout', 'unknown result');
    }
    return PhotoReceipt(
      sha256: 'b' * 64,
      sizeBytes: jpeg.length,
      createdAt: DateTime.utc(2026, 11, 30, 16),
    );
  }
}

void main() {
  test('unassociated photo can be saved locally but never uploaded', () async {
    final renderer = _Renderer();
    final saver = _Saver();
    final repository = _Repository();
    final container = ProviderContainer(
      overrides: [
        watermarkRendererProvider.overrideWithValue(renderer),
        photoSaverProvider.overrideWithValue(saver),
        experimentRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(photoDraftControllerProvider.notifier);
    final cameraJpeg = Uint8List.fromList([10, 20, 30]);

    await controller.createDraft(cameraJpeg);
    final saved = await controller.save();
    final uploaded = await controller.upload();

    expect(saved, isTrue);
    expect(uploaded, isFalse);
    expect(saver.saved.single, [10, 20, 30, 0]);
    expect(repository.uploads, isEmpty);
    expect(
      container.read(photoDraftControllerProvider)?.uploadError,
      isA<PhotoDraftException>(),
    );
    expect(renderer.specs.single.experimentId, isNull);
  });

  test(
    'association re-renders and upload retries reuse the same bytes and key',
    () async {
      final renderer = _Renderer();
      final saver = _Saver();
      final repository = _Repository();
      final container = ProviderContainer(
        overrides: [
          watermarkRendererProvider.overrideWithValue(renderer),
          photoSaverProvider.overrideWithValue(saver),
          experimentRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(photoDraftControllerProvider.notifier);

      await controller.createDraft(Uint8List.fromList([7, 8]));
      await controller.loadEligible();
      final eligible = container
          .read(photoDraftControllerProvider)!
          .eligibleExperiments;
      expect(eligible.single.id, 'LAB-EVALUATED');

      await controller.selectExperiment('LAB-EVALUATED');
      expect(
        container.read(photoDraftControllerProvider)!.spec.experimentId,
        'LAB-EVALUATED',
      );

      expect(await controller.save(), isTrue);
      expect(await controller.upload(), isFalse);
      expect(await controller.upload(), isTrue);

      expect(repository.uploads, hasLength(2));
      expect(repository.uploads[0].key, repository.uploads[1].key);
      expect(repository.uploads[0].bytes, saver.saved.single);
      expect(repository.uploads[1].bytes, saver.saved.single);
      expect(repository.uploads.first.id, 'LAB-EVALUATED');
      expect(
        container.read(photoDraftControllerProvider)!.receipt!.sha256,
        'b' * 64,
      );
    },
  );
}

ExperimentSummary _summary(String id, ExperimentStatus status) =>
    ExperimentSummary(
      id: id,
      mode: ExperimentMode.synthetic,
      status: status,
      createdAt: DateTime.utc(2026, 11, 30, 15),
      result: ExperimentResult.compatible,
    );

ExperimentDetail _detail(String id) => ExperimentDetail(
  id: id,
  mode: ExperimentMode.synthetic,
  status: ExperimentStatus.evaluated,
  fixtureId: 'fx-tokyo-01',
  createdAt: DateTime.utc(2026, 11, 30, 15),
  updatedAt: DateTime.utc(2026, 11, 30, 15),
  location: null,
  network: null,
  evaluation: null,
  photo: null,
);
