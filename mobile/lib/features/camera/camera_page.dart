import 'package:material_ui/material_ui.dart';

final class CameraPage extends StatelessWidget {
  const CameraPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('实验相机')),
      body: const Center(child: Text('按需启用相机')),
    );
  }
}
