import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/features/settings/server_url_validator.dart';

void main() {
  test('debug HTTP is limited to explicit local test hosts', () {
    expect(
      ServerUrlValidator.normalize(
        'http://127.0.0.1:8080/',
        allowDebugHttp: true,
      ),
      'http://127.0.0.1:8080',
    );
    expect(
      ServerUrlValidator.normalize(
        'http://10.0.2.2:18080',
        allowDebugHttp: true,
      ),
      'http://10.0.2.2:18080',
    );
    expect(
      () => ServerUrlValidator.normalize(
        'http://example.com',
        allowDebugHttp: true,
      ),
      throwsA(isA<SettingsValidationException>()),
    );
  });

  test('release validation rejects HTTP even for loopback', () {
    expect(
      () => ServerUrlValidator.normalize(
        'http://127.0.0.1:8080',
        allowDebugHttp: false,
      ),
      throwsA(isA<SettingsValidationException>()),
    );
  });
}
