import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:geocheck/features/dashboard/observation_repository.dart';
import 'package:geocheck/features/settings/settings_store.dart';

class _SettingsStore implements SettingsStore {
  _SettingsStore(this.settings);

  AppSettings settings;

  @override
  Future<AppSettings> load() async => settings;

  @override
  Future<void> save(AppSettings value) async => settings = value;
}

void main() {
  test(
    'repository reads health and authenticated masked network observation',
    () async {
      final requests = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requests.add(
          '${request.uri.path}|${request.headers.value('authorization')}',
        );
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path == '/healthz') {
          request.response.write(
            jsonEncode({
              'status': 'ok',
              'version': '0.1.0',
              'geoip': {'loaded': false, 'db_version': null},
            }),
          );
        } else if (request.uri.path == '/api/v1/network/observe') {
          request.response.write(
            jsonEncode({
              'observed_ip_masked': '172.23.0.x',
              'source': 'server_observed',
              'resolved': false,
              'country': null,
              'city': null,
              'lat': null,
              'lon': null,
              'radius_km': null,
              'db_version': null,
              'captured_at': '2026-11-30T14:33:33Z',
              'preview_only': true,
              'notes': ['private_address'],
            }),
          );
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });

      final store = _SettingsStore(
        AppSettings.initial().copyWith(
          baseUrl: 'http://127.0.0.1:${server.port}',
          apiToken: 'test-token',
        ),
      );
      final repository = ApiObservationRepository(ApiClientFactory(store));

      final health = await repository.checkHealth();
      final observation = await repository.observeNetwork();

      expect(health.version, '0.1.0');
      expect(health.geoIpLoaded, isFalse);
      expect(observation.observedIpMasked, '172.23.0.x');
      expect(observation.source, NetworkSource.serverObserved);
      expect(observation.previewOnly, isTrue);
      expect(observation.resolved, isFalse);
      expect(observation.notes, ['private_address']);
      expect(observation.capturedAt, DateTime.utc(2026, 11, 30, 14, 33, 33));
      expect(requests, [
        '/healthz|null',
        '/api/v1/network/observe|Bearer test-token',
      ]);
    },
  );
}
