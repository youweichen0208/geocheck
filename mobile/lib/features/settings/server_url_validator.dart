import 'package:flutter/foundation.dart';

final class SettingsValidationException implements Exception {
  const SettingsValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract final class ServerUrlValidator {
  static String normalize(String input, {bool allowDebugHttp = kDebugMode}) {
    final value = input.trim();
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      throw const SettingsValidationException('请输入完整的服务地址');
    }
    const debugHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};
    final isDebugHttp =
        allowDebugHttp &&
        uri.scheme == 'http' &&
        debugHosts.contains(uri.host.toLowerCase());
    if (uri.scheme != 'https' && !isDebugHttp) {
      throw SettingsValidationException(
        allowDebugHttp ? 'HTTPS 以外仅允许明确的本机 Debug 测试地址' : '服务地址必须使用 HTTPS',
      );
    }
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const SettingsValidationException('服务地址不能包含用户信息、查询或片段');
    }
    if (uri.path.isNotEmpty && uri.path != '/') {
      throw const SettingsValidationException('服务地址应填写服务根地址，不含路径');
    }
    return '${uri.scheme}://${uri.authority}';
  }
}
