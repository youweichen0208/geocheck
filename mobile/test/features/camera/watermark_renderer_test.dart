import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:geocheck/features/camera/watermark.dart';
import 'package:geocheck/features/camera/watermark_renderer.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'rendered JPEG contains watermark changes and mandatory experiment text',
    () async {
      final originalImage = img.Image(width: 320, height: 480);
      img.fill(originalImage, color: img.ColorRgb8(255, 255, 255));
      final original = Uint8List.fromList(img.encodeJpg(originalImage));
      final detail = ExperimentDetail(
        id: 'LAB-001',
        mode: ExperimentMode.synthetic,
        status: ExperimentStatus.evaluated,
        fixtureId: 'fx-tokyo-01',
        createdAt: DateTime.utc(2026, 11, 30, 15),
        updatedAt: DateTime.utc(2026, 11, 30, 15),
        location: LocationEvidence(
          latitude: 35.68,
          longitude: 139.76,
          accuracyMeters: 30,
          source: LocationEvidenceSource.synthetic,
          permissionState: 'granted',
          capturedAt: DateTime.utc(2026, 11, 30, 15),
        ),
        network: null,
        evaluation: null,
        photo: null,
      );
      final spec = WatermarkSpec.forExperiment(
        detail,
        capturedAt: DateTime.utc(2026, 11, 30, 15),
        showSensitiveCoordinates: false,
      );

      expect(spec.visibleLines.join('\n'), contains('实验数据'));
      expect(spec.visibleLines.join('\n'), contains('非出勤证明'));
      expect(spec.visibleLines.join('\n'), contains('模拟样本'));
      expect(spec.visibleLines.join('\n'), contains('本机拍摄'));
      expect(spec.visibleLines.join('\n'), contains('LAB-001'));
      expect(spec.visibleLines.join('\n'), contains('已隐藏'));
      expect(spec.visibleLines.join('\n'), isNot(contains('35.680000')));

      final rendered = await CanvasWatermarkRenderer().renderJpeg(
        original,
        spec,
      );
      final decoded = img.decodeImage(rendered);

      expect(decoded, isNotNull);
      expect(decoded?.width, 320);
      expect(decoded?.height, 480);
      expect(rendered, isNot(equals(original)));
    },
  );

  test(
    'unassociated photo remains explicitly experimental and not uploadable',
    () {
      final spec = WatermarkSpec.unassociated(DateTime.utc(2026, 11, 30));

      expect(spec.experimentId, isNull);
      expect(spec.visibleLines.join('\n'), contains('未关联实验'));
      expect(spec.visibleLines.join('\n'), contains('仅用于实验'));
    },
  );
}
