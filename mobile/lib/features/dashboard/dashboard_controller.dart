import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/features/dashboard/device_location_provider.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:geocheck/features/dashboard/observation_repository.dart';

final class DashboardState {
  const DashboardState({
    this.location = const LoadState<DeviceLocationObservation>.idle(),
    this.network = const LoadState<NetworkObservation>.idle(),
    this.health = const LoadState<HealthStatus>.idle(),
  });

  final LoadState<DeviceLocationObservation> location;
  final LoadState<NetworkObservation> network;
  final LoadState<HealthStatus> health;

  DashboardState copyWith({
    LoadState<DeviceLocationObservation>? location,
    LoadState<NetworkObservation>? network,
    LoadState<HealthStatus>? health,
  }) {
    return DashboardState(
      location: location ?? this.location,
      network: network ?? this.network,
      health: health ?? this.health,
    );
  }

  bool get isRefreshing =>
      location.status == LoadStatus.loading ||
      network.status == LoadStatus.loading ||
      health.status == LoadStatus.loading;

  bool get isConnected {
    final networkUp = network.data != null;
    final healthUp = health.data?.isHealthy ?? false;
    return networkUp || healthUp;
  }
}

final dashboardControllerProvider =
    NotifierProvider<DashboardController, DashboardState>(
      DashboardController.new,
    );

final class DashboardController extends Notifier<DashboardState> {
  int _generation = 0;

  @override
  DashboardState build() => const DashboardState();

  Future<void> refresh() async {
    final generation = ++_generation;
    state = state.copyWith(
      location: state.location.loading(),
      network: state.network.loading(),
      health: state.health.loading(),
    );
    await Future.wait<void>([
      _readLocation(generation),
      _readNetwork(generation),
      _readHealth(generation),
    ]);
  }

  Future<void> _readLocation(int generation) async {
    try {
      final value = await ref.read(deviceLocationProvider).read();
      if (generation == _generation) {
        state = state.copyWith(location: state.location.success(value));
      }
    } on Object catch (error) {
      if (generation == _generation) {
        state = state.copyWith(location: state.location.failure(error));
      }
    }
  }

  Future<void> _readNetwork(int generation) async {
    try {
      final value = await ref
          .read(observationRepositoryProvider)
          .observeNetwork();
      if (generation == _generation) {
        state = state.copyWith(network: state.network.success(value));
      }
    } on Object catch (error) {
      if (generation == _generation) {
        state = state.copyWith(network: state.network.failure(error));
      }
    }
  }

  Future<void> _readHealth(int generation) async {
    try {
      final value = await ref.read(observationRepositoryProvider).checkHealth();
      if (generation == _generation) {
        state = state.copyWith(health: state.health.success(value));
      }
    } on Object catch (error) {
      if (generation == _generation) {
        state = state.copyWith(health: state.health.failure(error));
      }
    }
  }
}
