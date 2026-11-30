import 'package:geocheck/core/network/api_client.dart';

enum ExperimentMode { observed, synthetic }

enum ExperimentStatus { created, evaluated, completed }

enum ExperimentResult { compatible, different, unknown }

enum LocationEvidenceSource { device, synthetic }

enum NetworkEvidenceSource { serverObserved, fixture }

enum NetworkFixtureSource { fixture }

final class ExperimentLocationSample {
  const ExperimentLocationSample.synthetic({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAt;

  Map<String, dynamic> toJson() => {
    'lat': latitude,
    'lon': longitude,
    'accuracy_m': accuracyMeters,
    'source': 'synthetic',
    'permission_state': 'granted',
    'captured_at': capturedAt.toUtc().toIso8601String(),
  };
}

final class NetworkFixture {
  const NetworkFixture({
    required this.id,
    required this.label,
    required this.ip,
    required this.country,
    required this.city,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
    required this.databaseVersion,
  });

  final String id;
  final String label;
  final String ip;
  final String? country;
  final String? city;
  final double? latitude;
  final double? longitude;
  final double? radiusKm;
  final String? databaseVersion;

  NetworkFixtureSource get source => NetworkFixtureSource.fixture;

  factory NetworkFixture.fromJson(Map<String, dynamic> json) => NetworkFixture(
    id: json['id'] as String,
    label: json['label'] as String,
    ip: json['ip'] as String,
    country: json['country']?.toString(),
    city: json['city']?.toString(),
    latitude: (json['lat'] as num?)?.toDouble(),
    longitude: (json['lon'] as num?)?.toDouble(),
    radiusKm: (json['radius_km'] as num?)?.toDouble(),
    databaseVersion: json['db_version']?.toString(),
  );
}

final class LocationEvidence {
  const LocationEvidence({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.source,
    required this.permissionState,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final LocationEvidenceSource source;
  final String permissionState;
  final DateTime capturedAt;

  factory LocationEvidence.fromJson(Map<String, dynamic> json) {
    final source = switch (json['source']) {
      'device' => LocationEvidenceSource.device,
      'synthetic' => LocationEvidenceSource.synthetic,
      _ => throw const FormatException('invalid location source'),
    };
    return LocationEvidence(
      latitude: (json['lat'] as num).toDouble(),
      longitude: (json['lon'] as num).toDouble(),
      accuracyMeters: (json['accuracy_m'] as num).toDouble(),
      source: source,
      permissionState: json['permission_state'] as String,
      capturedAt: DateTime.parse(json['captured_at'] as String).toUtc(),
    );
  }
}

final class NetworkEvidence {
  const NetworkEvidence({
    required this.source,
    required this.maskedIp,
    required this.fixtureId,
    required this.country,
    required this.city,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
    required this.databaseVersion,
    required this.capturedAt,
  });

  final NetworkEvidenceSource source;
  final String maskedIp;
  final String? fixtureId;
  final String? country;
  final String? city;
  final double? latitude;
  final double? longitude;
  final double? radiusKm;
  final String? databaseVersion;
  final DateTime capturedAt;

  bool get hasLocation => latitude != null && longitude != null;

  factory NetworkEvidence.fromJson(Map<String, dynamic> json) {
    final source = switch (json['source']) {
      'server_observed' => NetworkEvidenceSource.serverObserved,
      'fixture' => NetworkEvidenceSource.fixture,
      _ => throw const FormatException('invalid network source'),
    };
    return NetworkEvidence(
      source: source,
      maskedIp: json['masked_ip'] as String,
      fixtureId: json['fixture_id']?.toString(),
      country: json['country']?.toString(),
      city: json['city']?.toString(),
      latitude: (json['lat'] as num?)?.toDouble(),
      longitude: (json['lon'] as num?)?.toDouble(),
      radiusKm: (json['radius_km'] as num?)?.toDouble(),
      databaseVersion: json['db_version']?.toString(),
      capturedAt: DateTime.parse(json['captured_at'] as String).toUtc(),
    );
  }
}

final class Evaluation {
  const Evaluation({
    required this.result,
    required this.distanceKm,
    required this.ruleVersion,
    required this.reasons,
    required this.evaluatedAt,
  });

  final ExperimentResult result;
  final double? distanceKm;
  final String ruleVersion;
  final List<String> reasons;
  final DateTime evaluatedAt;

  factory Evaluation.fromJson(Map<String, dynamic> json) => Evaluation(
    result: parseExperimentResult(json['result']),
    distanceKm: (json['distance_km'] as num?)?.toDouble(),
    ruleVersion: json['rule_version'] as String,
    reasons: (json['reasons'] as List).whereType<String>().toList(),
    evaluatedAt: DateTime.parse(json['evaluated_at'] as String).toUtc(),
  );
}

ExperimentResult parseExperimentResult(dynamic value) => switch (value) {
  'compatible' => ExperimentResult.compatible,
  'different' => ExperimentResult.different,
  'unknown' => ExperimentResult.unknown,
  _ => throw const FormatException('invalid evaluation result'),
};

final class PhotoReceipt {
  const PhotoReceipt({
    required this.sha256,
    required this.sizeBytes,
    required this.createdAt,
  });

  final String sha256;
  final int sizeBytes;
  final DateTime createdAt;

  factory PhotoReceipt.fromJson(Map<String, dynamic> json) => PhotoReceipt(
    sha256: json['sha256'] as String,
    sizeBytes: json['size_bytes'] as int,
    createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
  );
}

final class ExperimentDetail {
  const ExperimentDetail({
    required this.id,
    required this.mode,
    required this.status,
    required this.fixtureId,
    required this.createdAt,
    required this.updatedAt,
    required this.location,
    required this.network,
    required this.evaluation,
    required this.photo,
  });

  final String id;
  final ExperimentMode mode;
  final ExperimentStatus status;
  final String? fixtureId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final LocationEvidence? location;
  final NetworkEvidence? network;
  final Evaluation? evaluation;
  final PhotoReceipt? photo;

  factory ExperimentDetail.fromJson(Map<String, dynamic> json) =>
      ExperimentDetail(
        id: json['id'] as String,
        mode: parseMode(json['mode']),
        status: parseStatus(json['status']),
        fixtureId: json['fixture_id']?.toString(),
        createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
        updatedAt: DateTime.parse(json['updated_at'] as String).toUtc(),
        location: json['location_sample'] == null
            ? null
            : LocationEvidence.fromJson(apiObject(json['location_sample'])),
        network: json['network_sample'] == null
            ? null
            : NetworkEvidence.fromJson(apiObject(json['network_sample'])),
        evaluation: json['evaluation'] == null
            ? null
            : Evaluation.fromJson(apiObject(json['evaluation'])),
        photo: json['photo'] == null
            ? null
            : PhotoReceipt.fromJson(apiObject(json['photo'])),
      );
}

final class ExperimentSummary {
  const ExperimentSummary({
    required this.id,
    required this.mode,
    required this.status,
    required this.createdAt,
    required this.result,
  });

  final String id;
  final ExperimentMode mode;
  final ExperimentStatus status;
  final DateTime createdAt;
  final ExperimentResult? result;

  factory ExperimentSummary.fromJson(Map<String, dynamic> json) =>
      ExperimentSummary(
        id: json['id'] as String,
        mode: parseMode(json['mode']),
        status: parseStatus(json['status']),
        createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
        result: json['evaluation'] == null
            ? null
            : parseExperimentResult(apiObject(json['evaluation'])['result']),
      );
}

final class ExperimentPage {
  const ExperimentPage({required this.items, required this.nextCursor});

  final List<ExperimentSummary> items;
  final String? nextCursor;
}

ExperimentMode parseMode(dynamic value) => switch (value) {
  'observed' => ExperimentMode.observed,
  'synthetic' => ExperimentMode.synthetic,
  _ => throw const FormatException('invalid experiment mode'),
};

ExperimentStatus parseStatus(dynamic value) => switch (value) {
  'created' => ExperimentStatus.created,
  'evaluated' => ExperimentStatus.evaluated,
  'completed' => ExperimentStatus.completed,
  _ => throw const FormatException('invalid experiment status'),
};
