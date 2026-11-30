import 'package:geocheck/features/laboratory/experiment_models.dart';

final class SampleValidationResult {
  const SampleValidationResult({required this.sample, required this.errors});

  final ExperimentLocationSample? sample;
  final Map<String, String> errors;
}

SampleValidationResult validateExperimentSample({
  required String latitude,
  required String longitude,
  required String accuracy,
}) {
  final errors = <String, String>{};
  final lat = _number(latitude, 'latitude', '纬度', errors);
  final lon = _number(longitude, 'longitude', '经度', errors);
  final accuracyValue = _number(accuracy, 'accuracy', '精度', errors);

  if (lat != null && (lat < -90 || lat > 90)) {
    errors['latitude'] = '纬度范围为 -90 至 90';
  }
  if (lon != null && (lon < -180 || lon > 180)) {
    errors['longitude'] = '经度范围为 -180 至 180';
  }
  if (accuracyValue != null && accuracyValue < 0) {
    errors['accuracy'] = '精度不能为负数';
  }
  if (errors.isNotEmpty) {
    return SampleValidationResult(sample: null, errors: errors);
  }
  return SampleValidationResult(
    sample: ExperimentLocationSample.synthetic(
      latitude: lat!,
      longitude: lon!,
      accuracyMeters: accuracyValue!,
      capturedAt: DateTime.now().toUtc(),
    ),
    errors: const {},
  );
}

double? _number(
  String input,
  String field,
  String label,
  Map<String, String> errors,
) {
  final value = input.trim();
  if (value.isEmpty) {
    errors[field] = '请输入$label';
    return null;
  }
  final parsed = double.tryParse(value);
  if (parsed == null || !parsed.isFinite) {
    errors[field] = '$label必须是有效的有限数值';
    return null;
  }
  return parsed;
}
