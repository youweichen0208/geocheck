import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final class CameraDevice {
  const CameraDevice({
    required this.id,
    required this.label,
    required this.isFront,
  });

  final String id;
  final String label;
  final bool isFront;
}

final class CameraAccessException implements Exception {
  const CameraAccessException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'CameraAccessException($code)';
}

abstract interface class CameraSession {
  double get aspectRatio;

  Widget buildPreview();

  Future<void> initialize();

  Future<Uint8List> captureJpeg();

  Future<void> dispose();
}

abstract interface class CameraAdapter {
  Future<List<CameraDevice>> devices();

  Future<CameraSession> open(CameraDevice device);
}

final cameraAdapterProvider = Provider<CameraAdapter>(
  (ref) => FlutterCameraAdapter(),
);

final class FlutterCameraAdapter implements CameraAdapter {
  final _descriptions = <String, CameraDescription>{};

  @override
  Future<List<CameraDevice>> devices() async {
    try {
      final cameras = await availableCameras();
      _descriptions
        ..clear()
        ..addEntries(cameras.map((camera) => MapEntry(camera.name, camera)));
      return cameras
          .map(
            (camera) => CameraDevice(
              id: camera.name,
              label: camera.lensDirection == CameraLensDirection.front
                  ? '前置相机'
                  : '后置相机',
              isFront: camera.lensDirection == CameraLensDirection.front,
            ),
          )
          .toList();
    } on CameraException catch (error) {
      throw _mapCameraError(error);
    }
  }

  @override
  Future<CameraSession> open(CameraDevice device) async {
    final description = _descriptions[device.id];
    if (description == null) {
      throw const CameraAccessException('unavailable', '相机设备不存在');
    }
    return FlutterCameraSession(description);
  }
}

final class FlutterCameraSession implements CameraSession {
  FlutterCameraSession(CameraDescription description)
    : _controller = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

  final CameraController _controller;

  @override
  double get aspectRatio =>
      _controller.value.isInitialized ? _controller.value.aspectRatio : 9 / 16;

  @override
  Widget buildPreview() {
    if (!_controller.value.isInitialized) return const SizedBox();
    return CameraPreview(_controller);
  }

  @override
  Future<void> initialize() async {
    try {
      await _controller.initialize();
    } on CameraException catch (error) {
      throw _mapCameraError(error);
    }
  }

  @override
  Future<Uint8List> captureJpeg() async {
    if (!_controller.value.isInitialized) {
      throw const CameraAccessException('not_ready', '相机尚未就绪');
    }
    try {
      final file = await _controller.takePicture();
      return await file.readAsBytes();
    } on CameraException catch (error) {
      throw _mapCameraError(error);
    }
  }

  @override
  Future<void> dispose() => _controller.dispose();
}

CameraAccessException _mapCameraError(CameraException error) {
  final denied = error.code.toLowerCase().contains('denied');
  final permanent = error.code.toLowerCase().contains('withoutprompt');
  return CameraAccessException(
    permanent
        ? 'permanently_denied'
        : denied
        ? 'denied'
        : 'unavailable',
    denied ? '相机权限未授予' : '相机不可用、被占用或已被系统中断',
  );
}
