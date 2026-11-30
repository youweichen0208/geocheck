import 'dart:typed_data';

import 'package:dio/dio.dart' show FormData, MultipartFile, Options;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:http_parser/http_parser.dart' show MediaType;

final experimentRepositoryProvider = Provider<ExperimentRepository>(
  (ref) => ApiExperimentRepository(
    ApiClientFactory(ref.read(settingsStoreProvider)),
  ),
);

abstract interface class ExperimentRepository {
  Future<List<NetworkFixture>> fixtures();

  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  });

  Future<ExperimentDetail> detail(String id);

  Future<ExperimentPage> page({int limit = 50, String? cursor});

  Future<void> delete(String id);

  Future<PhotoReceipt> uploadPhoto(
    String experimentId,
    Uint8List jpeg, {
    required String idempotencyKey,
  });
}

final class ApiExperimentRepository implements ExperimentRepository {
  const ApiExperimentRepository(this._clientFactory);

  final ApiClientFactory _clientFactory;

  @override
  Future<List<NetworkFixture>> fixtures() {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      final response = await dio.get<dynamic>('/api/v1/fixtures');
      final items = apiObject(response.data)['items'] as List;
      return items
          .map((item) => NetworkFixture.fromJson(apiObject(item)))
          .toList();
    });
  }

  @override
  Future<ExperimentDetail> runSynthetic(
    ExperimentLocationSample sample,
    String fixtureId, {
    required String idempotencyKey,
  }) {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      final created = await dio.post<dynamic>(
        '/api/v1/experiments',
        data: {
          'mode': 'synthetic',
          'fixture_id': fixtureId,
          'location': sample.toJson(),
        },
        options: Options(headers: {'idempotency-key': idempotencyKey}),
      );
      final id = apiObject(created.data)['id'] as String;
      await dio.post<dynamic>('/api/v1/experiments/$id/evaluate');
      return detail(id);
    });
  }

  @override
  Future<PhotoReceipt> uploadPhoto(
    String experimentId,
    Uint8List jpeg, {
    required String idempotencyKey,
  }) {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      final response = await dio.post<dynamic>(
        '/api/v1/experiments/$experimentId/photo',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(
            jpeg,
            filename: 'experiment.jpg',
            contentType: MediaType('image', 'jpeg'),
          ),
        }),
        options: Options(headers: {'idempotency-key': idempotencyKey}),
      );
      return PhotoReceipt.fromJson(apiObject(response.data));
    });
  }

  @override
  Future<ExperimentPage> page({int limit = 50, String? cursor}) {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      final response = await dio.get<dynamic>(
        '/api/v1/experiments',
        queryParameters: {'limit': limit, 'cursor': ?cursor},
      );
      final json = apiObject(response.data);
      final items = (json['items'] as List)
          .map((item) => ExperimentSummary.fromJson(apiObject(item)))
          .toList();
      return ExperimentPage(
        items: items,
        nextCursor: json['next_cursor']?.toString(),
      );
    });
  }

  @override
  Future<void> delete(String id) {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      await dio.delete<dynamic>('/api/v1/experiments/$id');
    });
  }

  @override
  Future<ExperimentDetail> detail(String id) {
    return guardApiRequest(() async {
      final dio = await _clientFactory.create();
      final response = await dio.get<dynamic>('/api/v1/experiments/$id');
      return ExperimentDetail.fromJson(apiObject(response.data));
    });
  }
}
