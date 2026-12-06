import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Returns `true` only on Android native where camera-only capture and SQLite drafts are supported.
bool get isAndroidReportingSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Abstraction for camera-only capture, persistent app-private storage, and lost-data recovery.
abstract class ReportMediaService {
  Future<String?> captureCameraPhoto(String idempotencyKey);
  Future<String?> recoverLostPhoto(String idempotencyKey);
  bool localImageExists(String path);
  Future<void> deleteLocalImage(String path);
}

/// Android implementation backed by `image_picker` (`ImageSource.camera` only) and `path_provider`.
class ImagePickerReportMediaService implements ReportMediaService {
  ImagePickerReportMediaService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> captureCameraPhoto(String idempotencyKey) async {
    if (!isAndroidReportingSupported) return null;

    final file = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 1920,
    );
    if (file == null) return null;

    return _copyToAppPrivateDrafts(file, idempotencyKey);
  }

  @override
  Future<String?> recoverLostPhoto(String idempotencyKey) async {
    if (!isAndroidReportingSupported) return null;

    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty || response.file == null) return null;
      return await _copyToAppPrivateDrafts(response.file!, idempotencyKey);
    } catch (_) {
      return null;
    }
  }

  Future<String> _copyToAppPrivateDrafts(
    XFile source,
    String idempotencyKey,
  ) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final draftsDir = Directory('${docsDir.path}/drafts');
    if (!draftsDir.existsSync()) {
      await draftsDir.create(recursive: true);
    }

    final ext = _safeExtension(source.path);
    final destination = File('${draftsDir.path}/$idempotencyKey.$ext');
    final bytes = await source.readAsBytes();
    await destination.writeAsBytes(bytes, flush: true);
    return destination.path;
  }

  String _safeExtension(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'png';
    if (lower.endsWith('.webp')) return 'webp';
    if (lower.endsWith('.jpeg')) return 'jpeg';
    return 'jpg';
  }

  @override
  bool localImageExists(String path) {
    if (kIsWeb || path.isEmpty) return false;
    return File(path).existsSync();
  }

  @override
  Future<void> deleteLocalImage(String path) async {
    if (kIsWeb || path.isEmpty) return;
    try {
      final file = File(path);
      if (file.existsSync()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup of local temporary draft image.
    }
  }
}
