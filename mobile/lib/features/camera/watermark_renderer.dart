import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/features/camera/watermark.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final class PhotoRenderException implements Exception {
  const PhotoRenderException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'PhotoRenderException($code)';
}

abstract interface class WatermarkRenderer {
  Future<Uint8List> renderJpeg(Uint8List cameraJpeg, WatermarkSpec spec);
}

final watermarkRendererProvider = Provider<WatermarkRenderer>(
  (ref) => CanvasWatermarkRenderer(),
);

final class CanvasWatermarkRenderer implements WatermarkRenderer {
  static const _maxWidth = 1920;
  static const _maxBytes = 10 * 1024 * 1024;

  @override
  Future<Uint8List> renderJpeg(Uint8List cameraJpeg, WatermarkSpec spec) async {
    final metadata = img.decodeImage(cameraJpeg);
    if (metadata == null) {
      throw const PhotoRenderException('invalid_image', '无法解码拍摄图片');
    }
    final codec = await ui.instantiateImageCodec(
      cameraJpeg,
      targetWidth: metadata.width > _maxWidth ? _maxWidth : null,
    );
    final frame = await codec.getNextFrame();
    final source = frame.image;
    final width = source.width;
    final height = source.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImage(source, Offset.zero, Paint());
    WatermarkPainter(spec)
        .paint(canvas, Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(width, height);
    final png = await rendered.toByteData(format: ui.ImageByteFormat.png);
    source.dispose();
    rendered.dispose();
    codec.dispose();
    picture.dispose();
    if (png == null) {
      throw const PhotoRenderException('encoding_failed', '水印图片编码失败');
    }
    final decoded = img.decodePng(png.buffer.asUint8List());
    if (decoded == null) {
      throw const PhotoRenderException('encoding_failed', '水印图片解码失败');
    }
    for (final quality in [88, 80, 70, 60]) {
      final bytes = Uint8List.fromList(
        img.encodeJpg(decoded, quality: quality),
      );
      if (bytes.length <= _maxBytes) return bytes;
    }
    throw const PhotoRenderException('too_large', '水印图片超过 10 MB 上传限制');
  }
}
