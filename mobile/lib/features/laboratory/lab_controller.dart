import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';
import 'package:geocheck/features/laboratory/sample_validator.dart';
import 'package:uuid/uuid.dart';

final class LabState {
  const LabState({
    this.fixtures = const LoadState<List<NetworkFixture>>.idle(),
    this.selectedFixtureId,
    this.fieldErrors = const {},
    this.submitting = false,
    this.submissionError,
  });

  final LoadState<List<NetworkFixture>> fixtures;
  final String? selectedFixtureId;
  final Map<String, String> fieldErrors;
  final bool submitting;
  final Object? submissionError;

  LabState copyWith({
    LoadState<List<NetworkFixture>>? fixtures,
    String? selectedFixtureId,
    Map<String, String>? fieldErrors,
    bool? submitting,
    Object? submissionError,
    bool clearSubmissionError = false,
  }) {
    return LabState(
      fixtures: fixtures ?? this.fixtures,
      selectedFixtureId: selectedFixtureId ?? this.selectedFixtureId,
      fieldErrors: fieldErrors ?? this.fieldErrors,
      submitting: submitting ?? this.submitting,
      submissionError: clearSubmissionError
          ? null
          : submissionError ?? this.submissionError,
    );
  }
}

final class _PendingSubmission {
  const _PendingSubmission(
    this.sample,
    this.fixtureId,
    this.key,
    this.fingerprint,
  );

  final ExperimentLocationSample sample;
  final String fixtureId;
  final String key;
  final String fingerprint;
}

final labControllerProvider = NotifierProvider<LabController, LabState>(
  LabController.new,
);

final class LabController extends Notifier<LabState> {
  _PendingSubmission? _pending;

  @override
  LabState build() => const LabState();

  Future<void> loadFixtures() async {
    state = state.copyWith(fixtures: state.fixtures.loading());
    try {
      final items = await ref.read(experimentRepositoryProvider).fixtures();
      state = state.copyWith(
        fixtures: items.isEmpty
            ? const LoadState(status: LoadStatus.empty, data: [])
            : state.fixtures.success(items),
        selectedFixtureId:
            state.selectedFixtureId ?? (items.isEmpty ? null : items.first.id),
      );
    } on Object catch (error) {
      state = state.copyWith(fixtures: state.fixtures.failure(error));
    }
  }

  void selectFixture(String id) {
    state = state.copyWith(selectedFixtureId: id);
  }

  Future<ExperimentDetail?> submit({
    required String latitude,
    required String longitude,
    required String accuracy,
  }) async {
    if (state.submitting) return null;
    final result = validateExperimentSample(
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
    );
    final fixtureId = state.selectedFixtureId;
    final errors = Map<String, String>.of(result.errors);
    if (fixtureId == null || fixtureId.isEmpty) {
      errors['fixture'] = '请选择网络样本';
    }
    final sample = result.sample;
    if (sample == null || errors.isNotEmpty) {
      state = state.copyWith(fieldErrors: errors, clearSubmissionError: true);
      return null;
    }

    final fingerprint =
        '${sample.latitude}|${sample.longitude}|'
        '${sample.accuracyMeters}|$fixtureId';
    final pending = _pending?.fingerprint == fingerprint
        ? _pending!
        : _PendingSubmission(
            sample,
            fixtureId!,
            const Uuid().v4(),
            fingerprint,
          );
    _pending = pending;
    state = state.copyWith(
      fieldErrors: const {},
      submitting: true,
      clearSubmissionError: true,
    );
    try {
      final detail = await ref
          .read(experimentRepositoryProvider)
          .runSynthetic(
            pending.sample,
            pending.fixtureId,
            idempotencyKey: pending.key,
          );
      _pending = null;
      state = state.copyWith(submitting: false);
      return detail;
    } on Object catch (error) {
      state = state.copyWith(submitting: false, submissionError: error);
      return null;
    }
  }
}
