import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/features/camera/camera_adapter.dart';
import 'package:geocheck/features/camera/camera_session_controller.dart';
import 'package:material_ui/material_ui.dart';

final class _Session implements CameraSession {
  bool initialized = false;
  bool disposed = false;

  @override
  double get aspectRatio => 9 / 16;

  @override
  Widget buildPreview() => const SizedBox();

  @override
  Future<void> initialize() async => initialized = true;

  @override
  Future<void> dispose() async => disposed = true;

  @override
  Future<Uint8List> captureJpeg() async => Uint8List.fromList([1, 2, 3]);
}

final class _Adapter implements CameraAdapter {
  final sessions = <_Session>[];

  @override
  Future<List<CameraDevice>> devices() async => const [
    CameraDevice(id: 'back', label: '后置相机', isFront: false),
  ];

  @override
  Future<CameraSession> open(CameraDevice device) async {
    final session = _Session();
    sessions.add(session);
    return session;
  }
}

void main() {
  test('camera is released on background and rebuilt on resume', () async {
    final adapter = _Adapter();
    final container = ProviderContainer(
      overrides: [cameraAdapterProvider.overrideWithValue(adapter)],
    );
    addTearDown(container.dispose);
    final controller = container.read(cameraSessionControllerProvider.notifier);

    await controller.setActive(true);
    expect(
      container.read(cameraSessionControllerProvider).phase,
      CameraPhase.ready,
    );
    expect(adapter.sessions.single.initialized, isTrue);

    await controller.handleAppLifecycle(AppLifecycleState.paused);
    expect(adapter.sessions.single.disposed, isTrue);
    expect(
      container.read(cameraSessionControllerProvider).phase,
      CameraPhase.inactive,
    );

    await controller.handleAppLifecycle(AppLifecycleState.resumed);
    expect(adapter.sessions, hasLength(2));
    expect(adapter.sessions.last.initialized, isTrue);

    await controller.setActive(false);
    expect(adapter.sessions.last.disposed, isTrue);
  });
}
