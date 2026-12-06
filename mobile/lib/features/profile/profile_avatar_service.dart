import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// Selected avatar bytes + filename for square 1:1 preview before upload.
class PickedAvatar {
  const PickedAvatar({required this.bytes, required this.filename});

  final Uint8List bytes;
  final String filename;
}

/// Abstraction for profile avatar selection (separate from camera-only ReportMediaService).
abstract class ProfileAvatarService {
  Future<PickedAvatar?> pickFromGallery();
  Future<PickedAvatar?> pickFromCamera();
}

/// Profile-only image picker allowing gallery or camera for user avatars.
class ImagePickerProfileAvatarService implements ProfileAvatarService {
  ImagePickerProfileAvatarService({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedAvatar?> pickFromGallery() => _pick(ImageSource.gallery);

  @override
  Future<PickedAvatar?> pickFromCamera() => _pick(ImageSource.camera);

  Future<PickedAvatar?> _pick(ImageSource source) async {
    final file = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1024,
      maxHeight: 1024,
    );
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    final name = file.name.trim().isNotEmpty ? file.name.trim() : 'avatar.jpg';
    return PickedAvatar(bytes: bytes, filename: name);
  }
}
