import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/features/camera/photo_saver.dart';
import 'package:geocheck/features/camera/watermark.dart';
import 'package:geocheck/features/camera/watermark_renderer.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';
import 'package:geocheck/features/settings/settings_controller.dart';
import 'package:uuid/uuid.dart';

final class PhotoDraftException implements Exception {
  const PhotoDraftException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'PhotoDraftException($code)';
}

final class PhotoDraftState {
  const PhotoDraftState({
    required this.cameraJpeg,
    required this.renderedJpeg,
    required this.spec,
    required this.uploadKey,
    this.eligible = const LoadState<List<ExperimentDetail>>.idle(),
    this.selectedExperiment,
    this.saving = false,
    this.uploading = false,
    this.saveError,
    this.uploadError,
    this.localSaveCount = 0,
    this.receipt,
  });

  final Uint8List cameraJpeg;
  final Uint8List renderedJpeg;
  final WatermarkSpec spec;
  final String uploadKey;
  final LoadState<List<ExperimentDetail>> eligible;
  final ExperimentDetail? selectedExperiment;
  final bool saving;
  final bool uploading;
  final Object? saveError;
  final Object? uploadError;
  final int localSaveCount;
  final PhotoReceipt? receipt;

  List<ExperimentDetail> get eligibleExperiments =>
      eligible.data ?? const <ExperimentDetail>[];

  bool get canUpload => selectedExperiment != null && receipt == null;

  PhotoDraftState copyWith({
    Uint8List? renderedJpeg,
    WatermarkSpec? spec,
    LoadState<List<ExperimentDetail>>? eligible,
    ExperimentDetail? selectedExperiment,
    bool? saving,
    bool? uploading,
    Object? saveError,
    Object? uploadError,
    int? localSaveCount,
    PhotoReceipt? receipt,
    bool clearSaveError = false,
    bool clearUploadError = false,
  }) {
    return PhotoDraftState(
      cameraJpeg: cameraJpeg,
      renderedJpeg: renderedJpeg ?? this.renderedJpeg,
      spec: spec ?? this.spec,
      uploadKey: uploadKey,
      eligible: eligible ?? this.eligible,
      selectedExperiment: selectedExperiment ?? this.selectedExperiment,
      saving: saving ?? this.saving,
      uploading: uploading ?? this.uploading,
      saveError: clearSaveError ? null : saveError ?? this.saveError,
      uploadError: clearUploadError ? null : uploadError ?? this.uploadError,
      localSaveCount: localSaveCount ?? this.localSaveCount,
      receipt: receipt ?? this.receipt,
    );
  }
}

final photoDraftControllerProvider =
    NotifierProvider<PhotoDraftController, PhotoDraftState?>(
      PhotoDraftController.new,
    );

final class PhotoDraftController extends Notifier<PhotoDraftState?> {
  static const _eligibleLimit = 20;

  @override
  PhotoDraftState? build() => null;

  Future<void> createDraft(Uint8List cameraJpeg) async {
    final capturedAt = DateTime.now().toUtc();
    state = PhotoDraftState(
      cameraJpeg: cameraJpeg,
      renderedJpeg: cameraJpeg,
      spec: WatermarkSpec.unassociated(capturedAt),
      uploadKey: const Uuid().v4(),
    );
    await _render(state!);
  }

  void clear() {
    state = null;
  }

  Future<void> loadEligible() async {
    final current = state;
    if (current == null) return;
    state = current.copyWith(eligible: current.eligible.loading());
    try {
      final repository = ref.read(experimentRepositoryProvider);
      final summaries = <ExperimentSummary>[];
      final seen = <String>{};
      String? cursor;
      do {
        final page = await repository.page(limit: 50, cursor: cursor);
        summaries.addAll(
          page.items.where((item) => item.status == ExperimentStatus.evaluated),
        );
        cursor = page.nextCursor;
        if (cursor != null && !seen.add(cursor)) break;
      } while (cursor != null);
      final details = <ExperimentDetail>[];
      for (final summary in summaries.take(_eligibleLimit)) {
        details.add(await repository.detail(summary.id));
      }
      final updated = state;
      if (updated == null) return;
      state = updated.copyWith(
        eligible: details.isEmpty
            ? const LoadState(status: LoadStatus.empty, data: [])
            : updated.eligible.success(details),
      );
    } on Object catch (error) {
      final updated = state;
      if (updated == null) return;
      state = updated.copyWith(eligible: updated.eligible.failure(error));
    }
  }

  Future<void> selectExperiment(String? id) async {
    final current = state;
    if (current == null) return;
    if (id == null) {
      final spec = WatermarkSpec.unassociated(DateTime.now().toUtc());
      state = current.copyWith(
        selectedExperiment: null,
        spec: spec,
        clearUploadError: true,
      );
      await _render(state!);
      return;
    }
    final detail = current.eligibleExperiments
        .where((item) => item.id == id)
        .firstOrNull;
    if (detail == null) {
      throw const PhotoDraftException('unknown_experiment', '所选实验不可用');
    }
    if (detail.status != ExperimentStatus.evaluated) {
      throw const PhotoDraftException(
        'experiment_not_evaluated',
        '只有已评估的实验可以关联照片',
      );
    }
    final spec = WatermarkSpec.forExperiment(
      detail,
      capturedAt: DateTime.now().toUtc(),
      showSensitiveCoordinates:
          ref
              .read(settingsControllerProvider)
              .value
              ?.showSensitiveCoordinates ??
          false,
    );
    state = current.copyWith(
      selectedExperiment: detail,
      spec: spec,
      clearUploadError: true,
    );
    await _render(state!);
  }

  Future<bool> save() async {
    final current = state;
    if (current == null || current.saving) return false;
    state = current.copyWith(saving: true, clearSaveError: true);
    try {
      await ref.read(photoSaverProvider).saveJpeg(current.renderedJpeg);
      final updated = state;
      if (updated != null) {
        state = updated.copyWith(
          saving: false,
          localSaveCount: updated.localSaveCount + 1,
        );
      }
      return true;
    } on Object catch (error) {
      final updated = state;
      if (updated != null) {
        state = updated.copyWith(saving: false, saveError: error);
      }
      return false;
    }
  }

  Future<bool> upload() async {
    final current = state;
    if (current == null || current.uploading) return false;
    final experiment = current.selectedExperiment;
    if (experiment == null) {
      state = current.copyWith(
        uploadError: const PhotoDraftException(
          'unassociated_photo',
          '未关联实验的照片只能保存到本地，不能上传',
        ),
      );
      return false;
    }
    if (current.receipt != null) return true;
    state = current.copyWith(uploading: true, clearUploadError: true);
    try {
      final receipt = await ref
          .read(experimentRepositoryProvider)
          .uploadPhoto(
            experiment.id,
            current.renderedJpeg,
            idempotencyKey: current.uploadKey,
          );
      final updated = state;
      if (updated != null) {
        state = updated.copyWith(uploading: false, receipt: receipt);
      }
      return true;
    } on Object catch (error) {
      final updated = state;
      if (updated != null) {
        state = updated.copyWith(
          uploading: false,
          uploadError: error is ApiException
              ? PhotoDraftException(error.code, error.message)
              : error,
        );
      }
      return false;
    }
  }

  Future<void> _render(PhotoDraftState draft) async {
    try {
      final rendered = await ref
          .read(watermarkRendererProvider)
          .renderJpeg(draft.cameraJpeg, draft.spec);
      final current = state;
      if (current == null) return;
      state = current.copyWith(renderedJpeg: rendered);
    } on Object catch (error) {
      final current = state;
      if (current != null) {
        state = current.copyWith(uploadError: error);
      }
    }
  }
}
