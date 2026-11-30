import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';

final observationRepositoryProvider = Provider<ObservationRepository>(
  (ref) => ApiObservationRepository(
    ApiClientFactory(ref.read(settingsStoreProvider)),
  ),
);

abstract interface class ObservationRepository {
  Future<HealthStatus> checkHealth();

  Future<NetworkObservation> observeNetwork();
}

final class ApiObservationRepository implements ObservationRepository {
  const ApiObservationRepository(this._clientFactory);

  final ApiClientFactory _clientFactory;

  @override
  Future<HealthStatus> checkHealth() {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create(authenticated: false);
      final response = await dio.get<dynamic>('/healthz');
      return HealthStatus.fromJson(apiObject(response.data));
    });
  }

  @override
  Future<NetworkObservation> observeNetwork() {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      final response = await dio.get<dynamic>('/api/v1/network/observe');
      return NetworkObservation.fromJson(apiObject(response.data));
    });
  }
}
