import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/features/camera/camera_adapter.dart';
import 'package:geocheck/features/camera/camera_page.dart';
import 'package:material_ui/material_ui.dart';

final class _DeniedAdapter implements CameraAdapter {
  int opens = 0;

  @override
  Future<List<CameraDevice>> devices() async {
    opens++;
    throw const CameraAccessException('permanently_denied', '相机权限已永久拒绝');
  }

  @override
  Future<CameraSession> open(CameraDevice device) => throw UnimplementedError();
}

void main() {
  testWidgets('camera explains denied permission and offers recovery', (
    tester,
  ) async {
    final adapter = _DeniedAdapter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cameraAdapterProvider.overrideWithValue(adapter)],
        child: const MaterialApp(
          home: CameraPage(enableLifecycleBinding: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('相机权限'), findsOneWidget);
    expect(find.text('重新尝试'), findsOneWidget);
    expect(find.text('打开系统设置'), findsOneWidget);
    expect(find.text('拍摄'), findsNothing);

    await tester.tap(find.text('重新尝试'));
    await tester.pumpAndSettle();
    expect(adapter.opens, 2);
  });
}
