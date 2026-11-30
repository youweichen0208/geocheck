import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/features/camera/photo_draft_controller.dart';
import 'package:geocheck/features/camera/photo_preview_page.dart';
import 'package:geocheck/features/camera/photo_saver.dart';
import 'package:geocheck/features/camera/watermark.dart';
import 'package:geocheck/features/camera/watermark_renderer.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';
import 'package:geocheck/features/settings/settings_store.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final class _Store implements SettingsStore {
  @override
  Future<AppSettings> load() async => AppSettings.initial();

  @override
  Future<void> save(AppSettings settings) async {}
}

final class _Renderer implements WatermarkRenderer {
  @override
  Future<Uint8List> renderJpeg(
    Uint8List cameraJpeg,
    WatermarkSpec spec,
  ) async => cameraJpeg;
}

final class _Saver implements PhotoSaver {
  final saved = <Uint8List>[];

  @override
  Future<void> saveJpeg(Uint8List bytes) async => saved.add(bytes);
}

final class _Repository implements ExperimentRepository {
  final uploads = <String>[];

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async {
    if (cursor != null) {
      return const ExperimentPage(items: [], nextCursor: null);
    }
    return ExperimentPage(
      items: [
        ExperimentSummary(
          id: 'LAB-EVALUATED',
          mode: ExperimentMode.synthetic,
          status: ExperimentStatus.evaluated,
          createdAt: DateTime.utc(2026, 11, 30),
          result: ExperimentResult.compatible,
        ),
      ],
      nextCursor: null,
    );
  }

  @override
  Future<ExperimentDetail> detail(String id) async => ExperimentDetail(
    id: id,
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

  @override
  Future<PhotoReceipt> uploadPhoto(
    String experimentId,
    Uint8List jpeg, {
    required String idempotencyKey,
  }) async {
    uploads.add(experimentId);
    return PhotoReceipt(
      sha256: 'c' * 64,
      sizeBytes: jpeg.length,
      createdAt: DateTime.utc(2026, 11, 30, 17),
    );
  }

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<NetworkFixture>> fixtures() async => [];

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) => throw UnimplementedError();
}

Uint8List _jpeg() {
  final image = img.Image(width: 60, height: 80);
  img.fill(image, color: img.ColorRgb8(20, 40, 60));
  return Uint8List.fromList(img.encodeJpg(image));
}

void main() {
  testWidgets('preview blocks upload until an evaluated experiment is linked', (
    tester,
  ) async {
    final saver = _Saver();
    final repository = _Repository();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(_Store()),
        watermarkRendererProvider.overrideWithValue(_Renderer()),
        photoSaverProvider.overrideWithValue(saver),
        experimentRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(photoDraftControllerProvider.notifier)
        .createDraft(_jpeg());

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: PhotoPreviewPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('未关联实验'), findsOneWidget);
    expect(find.text('关联并上传'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '关联并上传'))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('saveLocallyButton')));
    await tester.pumpAndSettle();
    expect(saver.saved, hasLength(1));

    await tester.tap(find.byKey(const Key('experimentSelector')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('LAB-EVALUATED').last);
    await tester.pumpAndSettle();

    expect(find.text('已关联实验'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '关联并上传'));
    await tester.pumpAndSettle();

    expect(repository.uploads, ['LAB-EVALUATED']);
    expect(find.textContaining('c' * 16), findsOneWidget);
  });
}
