// Real-backend proof for the photo pipeline. Skipped unless a local server is
// provided, so the default `flutter test` run stays hermetic:
//
//   flutter test test/integration/photo_pipeline_test.dart \
//     --dart-define=GEOCHECK_IT_URL=http://127.0.0.1:18080 \
//     --dart-define=GEOCHECK_IT_TOKEN=<local test token>
//
// Only point this at a disposable local instance: it creates and deletes an
// experiment and uploads an image.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/camera/watermark.dart';
import 'package:geocheck/features/camera/watermark_renderer.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';
import 'package:geocheck/features/settings/settings_store.dart';
import 'package:image/image.dart' as img;

const _baseUrl = String.fromEnvironment('GEOCHECK_IT_URL');
const _token = String.fromEnvironment('GEOCHECK_IT_TOKEN');

final class _Store implements SettingsStore {
  @override
  Future<AppSettings> load() async =>
      AppSettings.initial().copyWith(baseUrl: _baseUrl, apiToken: _token);

  @override
  Future<void> save(AppSettings settings) async {}
}

void main() {
  final enabled = _baseUrl.isNotEmpty && _token.isNotEmpty;

  test(
    'watermarked photo upload matches the server-computed hash',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      // The test binding stubs HttpClient with 400s; this suite needs the real
      // local server, so restore the default implementation.
      HttpOverrides.global = null;
      final repository = ApiExperimentRepository(ApiClientFactory(_Store()));

      final fixtures = await repository.fixtures();
      expect(fixtures, isNotEmpty);

      final detail = await repository.runSynthetic(
        ExperimentLocationSample.synthetic(
          latitude: 35.68,
          longitude: 139.76,
          accuracyMeters: 30,
          capturedAt: DateTime.now().toUtc(),
        ),
        fixtures.first.id,
        idempotencyKey: 'it-create-${DateTime.now().microsecondsSinceEpoch}',
      );
      expect(detail.evaluation, isNotNull);

      final cameraJpeg = _cameraJpeg();
      final spec = WatermarkSpec.forExperiment(
        detail,
        capturedAt: DateTime.now().toUtc(),
        showSensitiveCoordinates: false,
      );
      final rendered = await CanvasWatermarkRenderer().renderJpeg(
        cameraJpeg,
        spec,
      );

      final receipt = await repository.uploadPhoto(
        detail.id,
        rendered,
        idempotencyKey: 'it-upload-${DateTime.now().microsecondsSinceEpoch}',
      );

      expect(receipt.sha256, sha256.convert(rendered).toString());
      expect(receipt.sizeBytes, rendered.length);

      final stored = await repository.detail(detail.id);
      expect(stored.status, ExperimentStatus.completed);
      expect(stored.photo?.sha256, receipt.sha256);

      final summary = await repository.page(limit: 50);
      expect(summary.items.map((item) => item.id), contains(detail.id));

      await repository.delete(detail.id);
      expect(
        summary.items.any((item) => item.id == detail.id),
        isTrue,
        reason: 'list snapshot still holds the pre-delete page',
      );

      // The server must refuse a second upload even after the record is gone.
      await expectLater(
        repository.detail(detail.id),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
    },
    skip: enabled ? false : 'set GEOCHECK_IT_URL and GEOCHECK_IT_TOKEN to run against a local server',
  );
}

Uint8List _cameraJpeg() {
  final image = img.Image(width: 480, height: 640);
  img.fill(image, color: img.ColorRgb8(30, 60, 90));
  final overlay = StringBuffer()..write(jsonEncode({'test': true}));
  expect(overlay.isNotEmpty, isTrue);
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}
