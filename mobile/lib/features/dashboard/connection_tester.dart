import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:geocheck/features/settings/server_url_validator.dart';
import 'package:geocheck/features/settings/settings_store.dart';

abstract interface class ConnectionTester {
  Future<HealthStatus> test(String baseUrl, {String? newToken});
}

final connectionTesterProvider = Provider<ConnectionTester>(
  (ref) => ApiConnectionTester(
    ApiClientFactory(ref.read(settingsStoreProvider)),
    ref.read(settingsStoreProvider),
  ),
);

final class ApiConnectionTester implements ConnectionTester {
  const ApiConnectionTester(this._clientFactory, this._settingsStore);

  final ApiClientFactory _clientFactory;
  final SettingsStore _settingsStore;

  @override
  Future<HealthStatus> test(String baseUrl, {String? newToken}) {
    return guardApiRequest(() async {
      final current = await _settingsStore.load();
      final settings = current.copyWith(
        baseUrl: ServerUrlValidator.normalize(baseUrl),
        apiToken: newToken ?? current.apiToken,
      );
      final dio = _clientFactory.createFor(settings, authenticated: false);
      final response = await dio.get<dynamic>('/healthz');
      return HealthStatus.fromJson(apiObject(response.data));
    });
  }
}
