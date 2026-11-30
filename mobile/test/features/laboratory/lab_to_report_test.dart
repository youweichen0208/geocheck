import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';

import '../../support/fake_experiment_repository.dart';

import 'package:geocheck/features/laboratory/lab_page.dart';
import 'package:geocheck/features/report/report_page.dart';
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
  Future<List<NetworkFixture>> fixtures() async => [
    NetworkFixture(
      id: 'fx-unknown-01',
      label: '未知区域（无坐标样本）',
      ip: '203.0.113.99',
      country: null,
      city: null,
      latitude: null,
      longitude: null,
      radiusKm: null,
      databaseVersion: 'fixture/1',
    ),
  ];

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) async => detail('LAB-UNKNOWN');

  @override
  Future<ExperimentDetail> detail(String id) async => ExperimentDetail(
    id: id,
    mode: ExperimentMode.synthetic,
    status: ExperimentStatus.evaluated,
    fixtureId: 'fx-unknown-01',
    createdAt: DateTime.utc(2026, 11, 30, 15),
    updatedAt: DateTime.utc(2026, 11, 30, 15, 1),
    location: null,
    network: null,
    evaluation: Evaluation(
      result: ExperimentResult.unknown,
      distanceKm: null,
      ruleVersion: 'geocheck-rule/1',
      reasons: const ['no_location', 'radius_not_boundary'],
      evaluatedAt: DateTime.utc(2026, 11, 30, 15, 1),
    ),
    photo: null,
  );

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) async =>
      const ExperimentPage(items: [], nextCursor: null);

  @override
  Future<void> delete(String id) async {}
}

void main() {
  testWidgets('running a lab sample opens the authoritative unknown report', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/lab',
      routes: [
        GoRoute(path: '/lab', builder: (context, state) => const LabPage()),
        GoRoute(
          path: '/lab/result/:id',
          builder: (context, state) =>
              ReportPage(experimentId: state.pathParameters['id']!),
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

    await tester.scrollUntilVisible(
      find.text('运行实验'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('运行实验'));
    await tester.pumpAndSettle();

    expect(find.text('实验结果'), findsOneWidget);
    expect(find.text('证据不足'), findsOneWidget);
    expect(find.text('模拟数据 · 不代表实际位置'), findsOneWidget);
    expect(find.textContaining('geocheck-rule/1'), findsOneWidget);
    expect(find.textContaining('radius_not_boundary'), findsNothing);
  });
}
