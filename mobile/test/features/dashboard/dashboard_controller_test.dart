import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/features/dashboard/dashboard_controller.dart';
import 'package:geocheck/features/dashboard/device_location_provider.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:geocheck/features/dashboard/observation_repository.dart';

final class _DeniedLocation implements DeviceLocationProvider {
  @override
  Future<DeviceLocationObservation> read() {
    throw const LocationReadException(
      'permanently_denied',
      '定位权限已永久拒绝',
    );
  }
}

final class _WorkingObservations implements ObservationRepository {
  @override
  Future<HealthStatus> checkHealth() async {
    return const HealthStatus(
      isHealthy: true,
      version: '0.1.0',
      geoIpLoaded: false,
      geoIpVersion: null,
    );
  }

  @override
  Future<NetworkObservation> observeNetwork() async {
    return NetworkObservation(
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
}

void main() {
  test('denied GPS does not block or fabricate network observation', () async {
    final container = ProviderContainer(
      overrides: [
        deviceLocationProvider.overrideWithValue(_DeniedLocation()),
        observationRepositoryProvider.overrideWithValue(_WorkingObservations()),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(dashboardControllerProvider.notifier);

    await controller.refresh();

    final state = container.read(dashboardControllerProvider);
    expect(state.location.status, LoadStatus.error);
    expect(state.location.data, isNull);
    expect(state.location.error, isA<LocationReadException>());
    expect(state.network.status, LoadStatus.success);
    expect(state.network.data?.observedIpMasked, '203.0.113.x');
    expect(state.health.status, LoadStatus.success);
  });

  test('network failure preserves a successful device observation', () async {
    final location = DeviceLocationObservation(
      latitude: 30.1,
      longitude: 120.2,
      accuracyMeters: 15,
      capturedAt: DateTime.utc(2026, 11, 30, 15),
    );
    final container = ProviderContainer(
      overrides: [
        deviceLocationProvider.overrideWithValue(
          _FixedLocation(location),
        ),
        observationRepositoryProvider.overrideWithValue(_OfflineObservations()),
      ],
    );
    addTearDown(container.dispose);

    await container.read(dashboardControllerProvider.notifier).refresh();

    final state = container.read(dashboardControllerProvider);
    expect(state.location.data, same(location));
    expect(state.location.status, LoadStatus.success);
    expect(state.network.status, LoadStatus.error);
    expect(state.network.data, isNull);
    expect(state.health.status, LoadStatus.error);
  });
}

final class _FixedLocation implements DeviceLocationProvider {
  _FixedLocation(this.value);

  final DeviceLocationObservation value;

  @override
  Future<DeviceLocationObservation> read() async => value;
}

final class _OfflineObservations implements ObservationRepository {
  @override
  Future<HealthStatus> checkHealth() {
    throw const ApiException('network_unavailable', 'offline');
  }

  @override
  Future<NetworkObservation> observeNetwork() {
    throw const ApiException('network_unavailable', 'offline');
  }
}
