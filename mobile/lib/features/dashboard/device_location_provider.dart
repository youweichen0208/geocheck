import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

enum LocationDataOrigin { device }

final class DeviceLocationObservation {
  const DeviceLocationObservation({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAt;

  LocationDataOrigin get source => LocationDataOrigin.device;
}

final class LocationReadException implements Exception {
  const LocationReadException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LocationReadException($code)';
}

abstract interface class DeviceLocationProvider {
  Future<DeviceLocationObservation> read();
}

final deviceLocationProvider = Provider<DeviceLocationProvider>(
  (ref) => GeolocatorDeviceLocationProvider(),
);

final class GeolocatorDeviceLocationProvider implements DeviceLocationProvider {
  const GeolocatorDeviceLocationProvider();

  @override
  Future<DeviceLocationObservation> read() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationReadException('unavailable', '系统定位服务不可用');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationReadException('permanently_denied', '定位权限已永久拒绝');
    }
    if (permission == LocationPermission.denied) {
      throw const LocationReadException('denied', '定位权限未授予');
    }
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return DeviceLocationObservation(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyMeters: position.accuracy,
        capturedAt: position.timestamp.toUtc(),
      );
    } on LocationReadException {
      rethrow;
    } on Object {
      throw const LocationReadException('unavailable', '暂时无法获取设备位置');
    }
  }
}
