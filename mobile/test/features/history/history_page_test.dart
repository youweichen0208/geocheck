import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/features/history/history_detail_page.dart';
import 'package:geocheck/features/history/history_page.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

import '../../support/fake_experiment_repository.dart';

import 'package:geocheck/features/settings/settings_store.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final class _Store implements SettingsStore {
  @override
  Future<AppSettings> load() async => AppSettings.initial();

  @override
  Future<void> save(AppSettings settings) async {}
}

final class _Repository extends FakeExperimentRepository {
  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async {
    if (cursor != null) {
      return const ExperimentPage(items: [], nextCursor: null);
    }
    return ExperimentPage(
      items: [
        _summary('LAB-SYNTHETIC', ExperimentMode.synthetic),
        _summary('LAB-OBSERVED', ExperimentMode.observed),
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
    createdAt: DateTime.now().toUtc(),
    updatedAt: DateTime.now().toUtc(),
    location: null,
    network: null,
    evaluation: Evaluation(
      result: ExperimentResult.compatible,
      distanceKm: 1.2,
      ruleVersion: 'geocheck-rule/1',
      reasons: const ['radius_not_boundary'],
      evaluatedAt: DateTime.now().toUtc(),
    ),
    photo: null,
  );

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

void main() {
  testWidgets('history filters records and opens reusable report detail', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/history',
      routes: [
        GoRoute(
          path: '/history',
          builder: (context, state) => const HistoryPage(),
        ),
        GoRoute(
          path: '/history/:id',
          builder: (context, state) =>
              HistoryDetailPage(experimentId: state.pathParameters['id']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(_Store()),
          experimentRepositoryProvider.overrideWithValue(_Repository()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('LAB-SYNTHETIC'), findsOneWidget);
    expect(find.textContaining('LAB-OBSERVED'), findsOneWidget);
    await tester.tap(find.text('模拟实验'));
    await tester.pumpAndSettle();
    expect(find.textContaining('LAB-OBSERVED'), findsNothing);

    await tester.tap(find.textContaining('LAB-SYNTHETIC'));
    await tester.pumpAndSettle();

    expect(find.text('记录详情'), findsOneWidget);
    expect(find.text('范围相容'), findsOneWidget);
  });
}

ExperimentSummary _summary(String id, ExperimentMode mode) => ExperimentSummary(
  id: id,
  mode: mode,
  status: ExperimentStatus.evaluated,
  createdAt: DateTime.now().toUtc(),
  result: ExperimentResult.compatible,
);
