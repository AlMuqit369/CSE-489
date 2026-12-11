import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../models/product.dart';

/// Why a photo could not be used; the message is shown to the user.
class PhotoException implements Exception {
  const PhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Picks a product photo. Tests swap in a fake.
abstract class PhotoPicker {
  /// Whether [pick] can use the camera (not on the web).
  bool get hasCamera;

  /// The photo, or null when the user cancelled. Throws [PhotoException].
  Future<PickedPhoto?> pick({bool camera = false});
}

/// Uses the phone's gallery or camera. Photos are shrunk to at most 1600 px
/// so uploads stay well under the API's 5 MB limit.
class DevicePhotoPicker implements PhotoPicker {
  DevicePhotoPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  bool get hasCamera => !kIsWeb;

  @override
  Future<PickedPhoto?> pick({bool camera = false}) async {
    final XFile? file;
    try {
      file = await _picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
    } catch (_) {
      throw PhotoException(camera
          ? 'Could not open the camera. Check the camera permission, or choose from the gallery.'
          : 'Could not open your photos. Check the photo permission.');
    }
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final type = PickedPhoto.typeOf(bytes);
    if (type == null) throw const PhotoException('Pick a JPEG, PNG or WebP photo.');
    if (bytes.length > 5 * 1024 * 1024) throw const PhotoException('That photo is too large. Pick one under 5 MB.');
    return PickedPhoto(bytes, type);
  }
}
