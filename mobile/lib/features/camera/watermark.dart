import 'package:geocheck/core/utils/date_format.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:material_ui/material_ui.dart';

final class WatermarkSpec {
  const WatermarkSpec._({
    required this.experimentId,
    required this.sourceLine,
    required this.experimentLine,
    required this.timeLine,
    required this.coordinateLine,
    required this.ipLine,
  });

  final String? experimentId;
  final String sourceLine;
  final String experimentLine;
  final String timeLine;
  final String coordinateLine;
  final String ipLine;

  static const title = '实验数据 · 非出勤证明';
  static const captureOrigin = '图像：本机拍摄 · 仅用于实验';

  factory WatermarkSpec.unassociated(DateTime capturedAt) {
    return WatermarkSpec._(
      experimentId: null,
      sourceLine: '实验来源：未关联',
      experimentLine: '未关联实验 · 仅用于实验',
      timeLine: '拍摄时间：${formatDateTime(capturedAt)}',
      coordinateLine: '实验坐标：已隐藏',
      ipLine: 'IP：未关联',
    );
  }

  factory WatermarkSpec.forExperiment(
    ExperimentDetail detail, {
    required DateTime capturedAt,
    required bool showSensitiveCoordinates,
  }) {
    final location = detail.location;
    final synthetic = detail.mode == ExperimentMode.synthetic;
    return WatermarkSpec._(
      experimentId: detail.id,
      sourceLine: synthetic ? '实验位置：模拟样本' : '实验位置：设备观测',
      experimentLine: '实验：${detail.id}',
      timeLine: '拍摄时间：${formatDateTime(capturedAt)}',
      coordinateLine: location == null
          ? '实验坐标：未知'
          : showSensitiveCoordinates
          ? '实验坐标：${location.latitude.toStringAsFixed(6)}, '
                '${location.longitude.toStringAsFixed(6)}'
          : '实验坐标：已隐藏',
      ipLine: '脱敏 IP：${detail.network?.maskedIp ?? '未知'}',
    );
  }

  List<String> get visibleLines => [
    title,
    captureOrigin,
    sourceLine,
    experimentLine,
    timeLine,
    coordinateLine,
    ipLine,
  ];
}

final class WatermarkPainter extends CustomPainter {
  const WatermarkPainter(this.spec);

  final WatermarkSpec spec;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = (size.width / 390).clamp(0.72, 2.5);
    final margin = 12.0 * scale;
    final bodySize = 11.0 * scale;
    final lineHeight = bodySize * 1.5;
    final bodyLines = spec.visibleLines.skip(1).toList();
    final panelHeight = bodyLines.length * lineHeight + 24 * scale;
    final panelRect = Rect.fromLTWH(
      margin,
      size.height - panelHeight - margin,
      size.width - margin * 2,
      panelHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(panelRect, Radius.circular(8 * scale)),
      Paint()..color = const Color(0xD9000000),
    );
    var y = panelRect.top + 12 * scale;
    for (final line in bodyLines) {
      _paintText(
        canvas,
        line,
        Offset(panelRect.left + 12 * scale, y),
        panelRect.width - 24 * scale,
        bodySize,
      );
      y += lineHeight;
    }

    final titleWidth = size.width - margin * 2;
    final titlePainter = _textPainter(
      spec.visibleLines.first,
      titleWidth,
      14 * scale,
      bold: true,
    );
    final titleRect = Rect.fromLTWH(
      margin,
      margin,
      titlePainter.width + 20 * scale,
      titlePainter.height + 12 * scale,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(titleRect, Radius.circular(6 * scale)),
      Paint()..color = const Color(0xE6000000),
    );
    titlePainter.paint(
      canvas,
      Offset(titleRect.left + 10 * scale, titleRect.top + 6 * scale),
    );
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset offset,
    double width,
    double fontSize,
  ) {
    final painter = _textPainter(text, width, fontSize);
    painter.paint(canvas, offset);
  }

  TextPainter _textPainter(
    String text,
    double width,
    double fontSize, {
    bool bold = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          height: 1.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    );
    painter.layout(maxWidth: width);
    return painter;
  }

  @override
  bool shouldRepaint(WatermarkPainter oldDelegate) => oldDelegate.spec != spec;
}
