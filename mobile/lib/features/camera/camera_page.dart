import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/camera/camera_adapter.dart';
import 'package:geocheck/features/camera/camera_session_controller.dart';
import 'package:geocheck/features/camera/photo_draft_controller.dart';
import 'package:geocheck/features/camera/watermark.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

final class CameraPage extends ConsumerStatefulWidget {
  const CameraPage({super.key, this.enableLifecycleBinding = true});

  /// Disabled in widget tests, where no platform lifecycle is delivered.
  final bool enableLifecycleBinding;

  @override
  ConsumerState<CameraPage> createState() => _CameraPageState();
}

final class _CameraPageState extends ConsumerState<CameraPage>
    with WidgetsBindingObserver {
  bool _capturing = false;
  String? _captureError;
  late final CameraSessionController _camera;

  @override
  void initState() {
    super.initState();
    _camera = ref.read(cameraSessionControllerProvider.notifier);
    if (widget.enableLifecycleBinding) {
      WidgetsBinding.instance.addObserver(this);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_camera.setActive(true));
    });
  }

  @override
  void dispose() {
    if (widget.enableLifecycleBinding) {
      WidgetsBinding.instance.removeObserver(this);
    }
    // Releasing the platform camera must not go through `ref` here: the
    // ConsumerState element is already deactivated.
    unawaited(_camera.setActive(false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    unawaited(
      ref
          .read(cameraSessionControllerProvider.notifier)
          .handleAppLifecycle(state),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(cameraSessionControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('相机'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: AppSpacing.lg),
            child: Center(child: Text('实验相机')),
          ),
        ],
      ),
      body: switch (session.phase) {
        CameraPhase.loading || CameraPhase.idle => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: AppSpacing.md),
              Text('正在初始化相机'),
            ],
          ),
        ),
        CameraPhase.permissionDenied => _PermissionState(
          error: session.error,
          onRetry: () => unawaited(
            ref.read(cameraSessionControllerProvider.notifier).setActive(true),
          ),
        ),
        CameraPhase.error => Center(
          child: ErrorState(
            _cameraMessage(session.error),
            onRetry: () => unawaited(
              ref
                  .read(cameraSessionControllerProvider.notifier)
                  .setActive(true),
            ),
          ),
        ),
        CameraPhase.inactive => Center(
          child: OutlinedButton(
            onPressed: () => unawaited(
              ref
                  .read(cameraSessionControllerProvider.notifier)
                  .setActive(true),
            ),
            child: const Text('重新启用相机'),
          ),
        ),
        CameraPhase.ready => _Viewfinder(
          session: session,
          capturing: _capturing,
          error: _captureError,
          onCapture: () => unawaited(_capture()),
          onSwitch: session.canSwitch
              ? () => unawaited(
                  ref
                      .read(cameraSessionControllerProvider.notifier)
                      .switchCamera(),
                )
              : null,
        ),
      },
    );
  }

  Future<void> _capture() async {
    if (_capturing) return;
    setState(() {
      _capturing = true;
      _captureError = null;
    });
    try {
      final bytes = await ref
          .read(cameraSessionControllerProvider.notifier)
          .capture();
      await ref.read(photoDraftControllerProvider.notifier).createDraft(bytes);
      if (!mounted) return;
      await context.push('/camera/preview');
    } on CameraAccessException catch (error) {
      if (mounted) setState(() => _captureError = error.message);
    } on Object {
      if (mounted) setState(() => _captureError = '拍摄失败，请重试');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }
}

final class _PermissionState extends StatelessWidget {
  const _PermissionState({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final permanent =
        error is CameraAccessException &&
        (error! as CameraAccessException).code == 'permanently_denied';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.no_photography_outlined, color: context.palette.warning),
            const SizedBox(height: AppSpacing.md),
            Text(
              permanent
                  ? '相机权限已永久拒绝。请在系统设置中允许 GeoCheck 使用相机。'
                  : '相机权限未授予。GeoCheck 只在你拍照时使用相机，不会后台采集。',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(onPressed: onRetry, child: const Text('重新尝试')),
            if (permanent) ...[
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton(
                onPressed: () => unawaited(openAppSettings()),
                child: const Text('打开系统设置'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

final class _Viewfinder extends ConsumerWidget {
  const _Viewfinder({
    required this.session,
    required this.capturing,
    required this.error,
    required this.onCapture,
    required this.onSwitch,
  });

  final CameraSessionState session;
  final bool capturing;
  final String? error;
  final VoidCallback onCapture;
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(photoDraftControllerProvider);
    final spec =
        draft?.spec ?? WatermarkSpec.unassociated(DateTime.now().toUtc());
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    session.session?.buildPreview() ?? const SizedBox(),
                    IgnorePointer(
                      child: CustomPaint(painter: WatermarkPainter(spec)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(
              error!,
              style: TextStyle(color: context.palette.error),
              textAlign: TextAlign.center,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.md,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: '切换相机',
                onPressed: onSwitch,
                icon: const Icon(Icons.cameraswitch_outlined),
              ),
              Semantics(
                button: true,
                label: '拍摄实验照片',
                child: SizedBox.square(
                  dimension: 72,
                  child: FilledButton(
                    key: const Key('shutterButton'),
                    onPressed: capturing ? null : onCapture,
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: EdgeInsets.zero,
                    ),
                    child: capturing
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('拍摄'),
                  ),
                ),
              ),
              IconButton(
                tooltip: '拍摄说明',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => const AlertDialog(
                    title: Text('关于这张照片'),
                    content: Text(
                      '照片会带上实验标识与非出勤证明水印。拍摄后可选择保存到本地，'
                      '或关联一个已评估的实验后上传。GeoCheck 不会自动上传。',
                    ),
                  ),
                ),
                icon: const Icon(Icons.info_outline),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _cameraMessage(Object? error) {
  if (error is CameraAccessException) return error.message;
  return '相机不可用、被占用或已被系统中断';
}
