import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// Picks one photo from the library (FR-C3). Returns the file path, or null
/// when the user cancels.
abstract interface class GalleryPicker {
  Future<String?> pickPhoto();
}

class ImagePickerGallery implements GalleryPicker {
  ImagePickerGallery([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> pickPhoto() async {
    // Compression to 1080px/q70 happens later in /checkin (FR-C5); the
    // picker only bounds very large originals.
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 4096,
      maxHeight: 4096,
      requestFullMetadata: false,
    );
    return file?.path;
  }
}

final galleryPickerProvider = Provider<GalleryPicker>(
  (ref) => ImagePickerGallery(),
);

enum CameraAccess { granted, denied, restricted, notDetermined }

/// Opens this app's page in the system Settings so the user can grant the
/// camera permission after denying it.
abstract interface class AppSettingsOpener {
  /// Whether [open] can work on this platform.
  bool get supported;

  /// Returns false when the page could not be opened.
  Future<bool> open();

  /// Reads access without prompting. Null preserves the last known state
  /// when the platform cannot distinguish the reason access is unavailable.
  Future<CameraAccess?> cameraAccess();
}

/// iOS: `UIApplication.openSettingsURLString` is the `app-settings:` URL,
/// opened through url_launcher. Android has no URL for the app details page
/// (it needs `ACTION_APPLICATION_DETAILS_SETTINGS`), so it goes through the
/// [channel] handled in `MainActivity.kt` (U7: a permanently denied camera
/// can only be granted again from there).
class PlatformSettingsOpener implements AppSettingsOpener {
  const PlatformSettingsOpener();

  static final Uri settingsUri = Uri.parse('app-settings:');

  static const MethodChannel channel = MethodChannel('ourney/app_settings');

  @override
  bool get supported =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<CameraAccess?> cameraAccess() async {
    if (!supported) return null;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final status = await channel.invokeMethod<String>(
          'cameraPermissionStatus',
        );
        return switch (status) {
          'granted' => CameraAccess.granted,
          'denied' => CameraAccess.denied,
          'restricted' => CameraAccess.restricted,
          'notDetermined' => CameraAccess.notDetermined,
          _ => null,
        };
      } on MissingPluginException {
        // Older iOS hosts only report whether access has been granted.
      } on PlatformException {
        return null;
      }
    }
    try {
      final granted = await channel.invokeMethod<bool>('cameraGranted');
      return granted == true ? CameraAccess.granted : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<bool> open() async {
    try {
      return switch (defaultTargetPlatform) {
        TargetPlatform.iOS => await launchUrl(settingsUri),
        TargetPlatform.android =>
          await channel.invokeMethod<bool>('openAppDetails') ?? false,
        _ => false,
      };
    } on Object {
      return false;
    }
  }
}

final appSettingsOpenerProvider = Provider<AppSettingsOpener>(
  (ref) => const PlatformSettingsOpener(),
);
