import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/features/camera/camera_adapter.dart';
import 'package:material_ui/material_ui.dart';

enum CameraPhase { idle, loading, ready, permissionDenied, error, inactive }

final class CameraSessionState {
  const CameraSessionState({
    this.phase = CameraPhase.idle,
    this.session,
    this.devices = const [],
    this.deviceId,
    this.error,
  });

  final CameraPhase phase;
  final CameraSession? session;
  final List<CameraDevice> devices;
  final String? deviceId;
  final Object? error;

  bool get canSwitch => phase == CameraPhase.ready && devices.length > 1;
}

final cameraSessionControllerProvider =
    NotifierProvider<CameraSessionController, CameraSessionState>(
      CameraSessionController.new,
    );

final class CameraSessionController extends Notifier<CameraSessionState> {
  bool _active = false;
  int _generation = 0;
  CameraSession? _session;
  String? _deviceId;

  @override
  CameraSessionState build() {
    ref.onDispose(() => unawaited(_disposeSession()));
    return const CameraSessionState();
  }

  Future<void> setActive(bool value) async {
    _active = value;
    if (!value) {
      await _release();
    } else if (state.phase != CameraPhase.ready &&
        state.phase != CameraPhase.loading) {
      await _initialize();
    }
  }

  Future<void> handleAppLifecycle(AppLifecycleState lifecycle) async {
    if (lifecycle == AppLifecycleState.resumed) {
      if (_active && state.phase != CameraPhase.ready) await _initialize();
      return;
    }
    if (_active && state.phase != CameraPhase.inactive) await _release();
  }

  Future<Uint8List> capture() async {
    final session = _session;
    if (!_active || state.phase != CameraPhase.ready || session == null) {
      throw const CameraAccessException('not_ready', '相机尚未就绪');
    }
    return session.captureJpeg();
  }

  Future<void> switchCamera() async {
    if (!state.canSwitch) return;
    final currentIndex = state.devices.indexWhere(
      (item) => item.id == _deviceId,
    );
    final next = state.devices[(currentIndex + 1) % state.devices.length];
    _deviceId = next.id;
    await _initialize();
  }

  Future<void> _initialize() async {
    if (!_active) return;
    final generation = ++_generation;
    await _disposeSession();
    if (!ref.mounted) return;
    state = CameraSessionState(phase: CameraPhase.loading, deviceId: _deviceId);
    CameraSession? opening;
    try {
      final devices = await ref.read(cameraAdapterProvider).devices();
      if (devices.isEmpty) {
        throw const CameraAccessException('unavailable', '没有可用相机');
      }
      final selected =
          devices.where((item) => item.id == _deviceId).firstOrNull ??
          devices.firstWhere(
            (item) => !item.isFront,
            orElse: () => devices.first,
          );
      _deviceId = selected.id;
      opening = await ref.read(cameraAdapterProvider).open(selected);
      await opening.initialize();
      if (generation != _generation || !_active) {
        await opening.dispose();
        return;
      }
      _session = opening;
      if (!ref.mounted) {
        _session = null;
        await opening.dispose();
        return;
      }
      state = CameraSessionState(
        phase: CameraPhase.ready,
        session: opening,
        devices: devices,
        deviceId: selected.id,
      );
    } on Object catch (error) {
      if (opening != null) await opening.dispose();
      if (generation != _generation || !_active || !ref.mounted) return;
      state = CameraSessionState(
        phase: error is CameraAccessException && error.code == 'denied'
            ? CameraPhase.permissionDenied
            : error is CameraAccessException &&
                  error.code == 'permanently_denied'
            ? CameraPhase.permissionDenied
            : CameraPhase.error,
        devices: state.devices,
        deviceId: _deviceId,
        error: error,
      );
    }
  }

  Future<void> _release() async {
    ++_generation;
    await _disposeSession();
    if (ref.mounted) {
      state = const CameraSessionState(phase: CameraPhase.inactive);
    }
  }

  Future<void> _disposeSession() async {
    final session = _session;
    _session = null;
    if (session != null) await session.dispose();
  }
}
