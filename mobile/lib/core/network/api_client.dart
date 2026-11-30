import 'package:dio/dio.dart';
import 'package:geocheck/features/settings/settings_store.dart';

final class ApiException implements Exception {
  const ApiException(
    this.code,
    this.message, {
    this.statusCode,
    this.fields = const {},
  });

  final String code;
  final String message;
  final int? statusCode;
  final Map<String, String> fields;

  @override
  String toString() => 'ApiException(code: $code, statusCode: $statusCode)';
}

final class ApiClientFactory {
  ApiClientFactory(this._settingsStore);

  final SettingsStore _settingsStore;

  Future<Dio> create({bool authenticated = true}) async {
    return createFor(await _settingsStore.load(), authenticated: authenticated);
  }

  Dio createFor(AppSettings settings, {bool authenticated = true}) {
    if (settings.baseUrl.isEmpty) {
      throw const ApiException('configuration_missing', '尚未配置服务地址');
    }
    if (authenticated && !settings.hasApiToken) {
      throw const ApiException('credentials_missing', '尚未配置 API Token');
    }
    final dio = Dio(
      BaseOptions(
        baseUrl: settings.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'accept': 'application/json'},
      ),
    );
    if (authenticated) {
      dio.options.headers['authorization'] = 'Bearer ${settings.apiToken}';
    }
    return dio;
  }
}

Future<T> guardApiRequest<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on DioException catch (error) {
    throw _fromDio(error);
  } on FormatException {
    throw const ApiException('invalid_response', '服务端响应格式无效');
  }
}

ApiException _fromDio(DioException error) {
  final response = error.response;
  final data = response?.data;
  if (data is Map) {
    final rawError = data['error'];
    if (rawError is Map) {
      final rawFields = rawError['fields'];
      final fields = <String, String>{};
      if (rawFields is Map) {
        for (final entry in rawFields.entries) {
          fields[entry.key.toString()] = entry.value.toString();
        }
      }
      return ApiException(
        rawError['code']?.toString() ?? 'http_error',
        rawError['message']?.toString() ?? '请求失败',
        statusCode: response?.statusCode,
        fields: fields,
      );
    }
  }
  final code = switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => 'timeout',
    DioExceptionType.connectionError => 'network_unavailable',
    _ => 'http_error',
  };
  return ApiException(code, '网络请求失败', statusCode: response?.statusCode);
}

Map<String, dynamic> apiObject(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, value) => MapEntry('$key', value));
  throw const FormatException('expected object');
}
