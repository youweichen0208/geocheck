import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';
import 'package:geocheck/features/settings/settings_store.dart';

final class _Store implements SettingsStore {
  _Store(this.settings);

  AppSettings settings;

  @override
  Future<AppSettings> load() async => settings;

  @override
  Future<void> save(AppSettings value) async => settings = value;
}

void main() {
  test(
    'runSynthetic uses the real create evaluate and detail contract',
    () async {
      String? idempotencyKey;
      Map<String, dynamic>? createBody;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.headers.contentType = ContentType.json;
        if (request.uri.path == '/api/v1/fixtures') {
          request.response.write(
            jsonEncode({
              'items': [
                {
                  'id': 'fx-tokyo-01',
                  'label': '东京（虚构样本）',
                  'ip': '192.0.2.10',
                  'country': 'JP',
                  'city': 'Tokyo',
                  'lat': 35.6895,
                  'lon': 139.6917,
                  'radius_km': 80,
                  'db_version': 'fixture/1',
                },
              ],
            }),
          );
        } else if (request.uri.path == '/api/v1/experiments' &&
            request.method == 'POST') {
          idempotencyKey = request.headers.value('idempotency-key');
          createBody = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          request.response.statusCode = 201;
          request.response.write(jsonEncode(_detail(status: 'created')));
        } else if (request.uri.path == '/api/v1/experiments/LAB-001/evaluate' &&
            request.method == 'POST') {
          request.response.write(jsonEncode(_evaluation()));
        } else if (request.uri.path == '/api/v1/experiments/LAB-001' &&
            request.method == 'GET') {
          request.response.write(jsonEncode(_detail(status: 'evaluated')));
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });
      final store = _Store(
        AppSettings.initial().copyWith(
          baseUrl: 'http://127.0.0.1:${server.port}',
          apiToken: 'token',
        ),
      );
      final repository = ApiExperimentRepository(ApiClientFactory(store));

      final fixtures = await repository.fixtures();
      final detail = await repository.runSynthetic(
        ExperimentLocationSample.synthetic(
          latitude: 35.68,
          longitude: 139.76,
          accuracyMeters: 30,
          capturedAt: DateTime.parse('2026-11-29T10:00:00+08:00'),
        ),
        'fx-tokyo-01',
        idempotencyKey: 'stable-key',
      );

      expect(fixtures.single.id, 'fx-tokyo-01');
      expect(fixtures.single.source, NetworkFixtureSource.fixture);
      expect(idempotencyKey, 'stable-key');
      expect(createBody, {
        'mode': 'synthetic',
        'fixture_id': 'fx-tokyo-01',
        'location': {
          'lat': 35.68,
          'lon': 139.76,
          'accuracy_m': 30.0,
          'source': 'synthetic',
          'permission_state': 'granted',
          'captured_at': '2026-11-29T02:00:00.000Z',
        },
      });
      expect(detail.id, 'LAB-001');
      expect(detail.status, ExperimentStatus.evaluated);
      expect(detail.mode, ExperimentMode.synthetic);
      expect(detail.location?.source, LocationEvidenceSource.synthetic);
      expect(detail.network?.source, NetworkEvidenceSource.fixture);
      expect(detail.evaluation?.result, ExperimentResult.compatible);
      expect(detail.evaluation?.ruleVersion, 'geocheck-rule/1');
    },
  );

  test(
    'history follows cursor pages and deletes only after server response',
    () async {
      final methods = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        methods.add('${request.method} ${request.uri}');
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/experiments') {
          request.response.headers.contentType = ContentType.json;
          final second = request.uri.queryParameters['cursor'] == 'cursor-2';
          request.response.write(
            jsonEncode({
              'items': [_summary(second ? 'LAB-001' : 'LAB-002')],
              'next_cursor': second ? null : 'cursor-2',
            }),
          );
        } else if (request.method == 'DELETE' &&
            request.uri.path == '/api/v1/experiments/LAB-001') {
          request.response.statusCode = 204;
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });
      final store = _Store(
        AppSettings.initial().copyWith(
          baseUrl: 'http://127.0.0.1:${server.port}',
          apiToken: 'token',
        ),
      );
      final repository = ApiExperimentRepository(ApiClientFactory(store));

      final first = await repository.page(limit: 1);
      final second = await repository.page(limit: 1, cursor: first.nextCursor);
      await repository.delete('LAB-001');

      expect(first.items.single.id, 'LAB-002');
      expect(first.nextCursor, 'cursor-2');
      expect(second.items.single.id, 'LAB-001');
      expect(second.nextCursor, isNull);
      expect(methods.last, 'DELETE /api/v1/experiments/LAB-001');
    },
  );
}

Map<String, dynamic> _summary(String id) => {
  'id': id,
  'mode': 'synthetic',
  'status': 'evaluated',
  'created_at': '2026-11-29T10:00:00Z',
  'evaluation': {'result': 'compatible'},
};

Map<String, dynamic> _evaluation() => {
  'result': 'compatible',
  'distance_km': 6.279,
  'rule_version': 'geocheck-rule/1',
  'reasons': ['radius_not_boundary'],
  'evaluated_at': '2026-11-29T10:01:00Z',
};

Map<String, dynamic> _detail({required String status}) => {
  'id': 'LAB-001',
  'mode': 'synthetic',
  'status': status,
  'fixture_id': 'fx-tokyo-01',
  'created_at': '2026-11-29T10:00:00Z',
  'updated_at': '2026-11-29T10:01:00Z',
  'location_sample': {
    'lat': 35.68,
    'lon': 139.76,
    'accuracy_m': 30,
    'source': 'synthetic',
    'permission_state': 'granted',
    'captured_at': '2026-11-29T10:00:00Z',
  },
  'network_sample': {
    'source': 'fixture',
    'masked_ip': '192.0.2.x',
    'fixture_id': 'fx-tokyo-01',
    'country': 'JP',
    'city': 'Tokyo',
    'lat': 35.6895,
    'lon': 139.6917,
    'radius_km': 80,
    'db_version': 'fixture/1',
    'captured_at': '2026-11-29T10:00:00Z',
  },
  'evaluation': status == 'created' ? null : _evaluation(),
  'photo': null,
};
