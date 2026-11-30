import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/features/laboratory/sample_validator.dart';

void main() {
  test('accepts coordinate boundaries and zero accuracy', () {
    final result = validateExperimentSample(
      latitude: '90',
      longitude: '-180',
      accuracy: '0',
    );

    expect(result.errors, isEmpty);
    expect(result.sample?.latitude, 90);
    expect(result.sample?.longitude, -180);
    expect(result.sample?.accuracyMeters, 0);
  });

  test('rejects empty out-of-range and non-finite input in place', () {
    expect(
      validateExperimentSample(
        latitude: '',
        longitude: '0',
        accuracy: '0',
      ).errors['latitude'],
      isNotNull,
    );
    expect(
      validateExperimentSample(
        latitude: '90.1',
        longitude: '0',
        accuracy: '0',
      ).errors['latitude'],
      isNotNull,
    );
    expect(
      validateExperimentSample(
        latitude: '0',
        longitude: 'abc',
        accuracy: '0',
      ).errors['longitude'],
      isNotNull,
    );
    expect(
      validateExperimentSample(
        latitude: '0',
        longitude: '181',
        accuracy: '0',
      ).errors['longitude'],
      isNotNull,
    );
    for (final value in ['', '-1', 'NaN', 'Infinity']) {
      expect(
        validateExperimentSample(
          latitude: '0',
          longitude: '0',
          accuracy: value,
        ).errors['accuracy'],
        isNotNull,
        reason: value,
      );
    }
  });
}
