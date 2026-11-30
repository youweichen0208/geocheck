import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';

final class PhotoSaveException implements Exception {
  const PhotoSaveException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'PhotoSaveException($code)';
}

abstract interface class PhotoSaver {
  Future<void> saveJpeg(Uint8List bytes);
}

final photoSaverProvider = Provider<PhotoSaver>((ref) => GalPhotoSaver());

final class GalPhotoSaver implements PhotoSaver {
  @override
  Future<void> saveJpeg(Uint8List bytes) async {
    try {
      await Gal.putImageBytes(bytes, name: 'geocheck_experiment');
    } on GalException catch (error) {
      final denied = error.type == GalExceptionType.permissionDenied;
      throw PhotoSaveException(
        denied ? 'permission_denied' : 'save_failed',
        denied ? '未获得保存照片权限' : '保存到相册失败',
      );
    } on Object {
      throw const PhotoSaveException('save_failed', '保存到相册失败');
    }
  }
}
