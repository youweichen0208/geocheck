import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/features/dashboard/dashboard_page.dart';
import 'package:geocheck/features/dashboard/device_location_provider.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:geocheck/features/dashboard/observation_repository.dart';
import 'package:geocheck/features/settings/settings_store.dart';
import 'package:geocheck/app/dependencies.dart';
import 'package:material_ui/material_ui.dart';

final class _Store implements SettingsStore {
  @override
  Future<AppSettings> load() async => AppSettings.initial();

  @override
  Future<void> save(AppSettings settings) async {}
}

final class _Location implements DeviceLocationProvider {
  @override
  Future<DeviceLocationObservation> read() async {
    return DeviceLocationObservation(
      latitude: 30.123456,
      longitude: 120.654321,
      accuracyMeters: 15,
      capturedAt: DateTime.utc(2026, 11, 30, 15),
    );
  }
}

final class _Observations implements ObservationRepository {
  @override
  Future<HealthStatus> checkHealth() async => const HealthStatus(
    isHealthy: true,
    version: '0.1.0',
    geoIpLoaded: false,
    geoIpVersion: null,
  );

  @override
  Future<NetworkObservation> observeNetwork() async => NetworkObservation(
    observedIpMasked: '203.0.113.x',
    source: NetworkSource.serverObserved,
    resolved: false,
    estimate: const GeoEstimate(
      country: null,
      city: null,
      latitude: null,
      longitude: null,
      radiusKm: null,
      databaseVersion: null,
    ),
    capturedAt: DateTime.utc(2026, 11, 30, 15),
    previewOnly: true,
    notes: const ['geoip_unavailable'],
  );
}

void main() {
  testWidgets('dashboard masks actual GPS while showing network preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(_Store()),
          deviceLocationProvider.overrideWithValue(_Location()),
          observationRepositoryProvider.overrideWithValue(_Observations()),
        ],
        child: const MaterialApp(home: DashboardPage()),
      ),
    );

    await tester.tap(find.text('重新检测'));
    await tester.pumpAndSettle();

    expect(find.text('203.0.113.x'), findsOneWidget);
    expect(find.text('地理位置未知'), findsOneWidget);
    expect(find.text('设备观测'), findsOneWidget);
    expect(find.text('仅预览 · 未保存'), findsOneWidget);
    expect(find.text('已隐藏'), findsOneWidget);
    expect(find.textContaining('30.'), findsNothing);
  });
}
