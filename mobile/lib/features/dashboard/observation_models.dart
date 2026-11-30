import 'package:geocheck/core/network/api_client.dart';

final class HealthStatus {
  const HealthStatus({
    required this.isHealthy,
    required this.version,
    required this.geoIpLoaded,
    required this.geoIpVersion,
  });

  final bool isHealthy;
  final String version;
  final bool geoIpLoaded;
  final String? geoIpVersion;

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    final geoIp = apiObject(json['geoip']);
    return HealthStatus(
      isHealthy: json['status'] == 'ok',
      version: json['version']?.toString() ?? '未知',
      geoIpLoaded: geoIp['loaded'] == true,
      geoIpVersion: geoIp['db_version']?.toString(),
    );
  }
}

enum NetworkSource { serverObserved }

final class GeoEstimate {
  const GeoEstimate({
    required this.country,
    required this.city,
    required this.latitude,
    required this.longitude,
    required this.radiusKm,
    required this.databaseVersion,
  });

  final String? country;
  final String? city;
  final double? latitude;
  final double? longitude;
  final double? radiusKm;
  final String? databaseVersion;

  bool get hasLocation => latitude != null && longitude != null;
}

final class NetworkObservation {
  const NetworkObservation({
    required this.observedIpMasked,
    required this.source,
    required this.resolved,
    required this.estimate,
    required this.capturedAt,
    required this.previewOnly,
    required this.notes,
  });

  final String? observedIpMasked;
  final NetworkSource source;
  final bool resolved;
  final GeoEstimate estimate;
  final DateTime capturedAt;
  final bool previewOnly;
  final List<String> notes;

  factory NetworkObservation.fromJson(Map<String, dynamic> json) {
    if (json['source'] != 'server_observed') {
      throw const FormatException('unexpected network source');
    }
    return NetworkObservation(
      observedIpMasked: json['observed_ip_masked']?.toString(),
      source: NetworkSource.serverObserved,
      resolved: json['resolved'] == true,
      estimate: GeoEstimate(
        country: json['country']?.toString(),
        city: json['city']?.toString(),
        latitude: (json['lat'] as num?)?.toDouble(),
        longitude: (json['lon'] as num?)?.toDouble(),
        radiusKm: (json['radius_km'] as num?)?.toDouble(),
        databaseVersion: json['db_version']?.toString(),
      ),
      capturedAt: DateTime.parse(json['captured_at'] as String).toUtc(),
      previewOnly: json['preview_only'] == true,
      notes: (json['notes'] as List? ?? const []).whereType<String>().toList(),
    );
  }
}
