import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:exif/exif.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'photo_dates.dart';

/// A photo picked from the library for a retold journey.
class ImportPhoto {
  const ImportPhoto({
    required this.path,
    required this.modified,
    this.exif,
    this.size,
    this.fingerprint,
    this.name,
    this.likelyScreenshot = false,
  });

  /// The picker's copy of the original file (never a compressed one).
  final String path;

  /// The file name supplied by the system picker, when available.
  final String? name;

  /// The file looks like a screenshot and carries no camera EXIF.
  final bool likelyScreenshot;

  /// The file's modified time: the picker's copy time on most devices, so it
  /// is only a fallback ([resolvePhotoMoment] checks it is plausible).
  final DateTime modified;

  /// The camera's capture time (`DateTimeOriginal` + `OffsetTimeOriginal`).
  final ExifMoment? exif;

  /// Size in bytes (with the capture time it recognises a photo picked twice).
  final int? size;

  /// Hash of the file's content, when computed.
  final String? fingerprint;

  /// Two picks of the same photo share this key: the content hash when there
  /// is one, else capture time + size, else the path.
  String get dedupeKey {
    final f = fingerprint;
    if (f != null) return 'h:$f';
    final e = exif;
    if (e != null && size != null) {
      return 'e:${e.date}:${e.secondsOfDay}:$size';
    }
    return 'p:$path';
  }
}

/// Multi-select library picker. Injectable so widget tests need no plugin.
abstract interface class ImportPhotoPicker {
  /// Opens the system picker; empty when the user cancels. [limit] caps how
  /// many photos one pick may return. For a nonempty selection, [onProgress]
  /// reports when reading starts and after each file attempted.
  Future<List<ImportPhoto>> pickPhotos({
    int limit = importMaxPhotos,
    void Function(int done, int total)? onProgress,
  });

  /// Photos picked before Android killed the app (`retrieveLostData`); empty
  /// when there are none or on other platforms.
  Future<List<ImportPhoto>> recoverLost();
}

/// Fast metadata probe and fingerprint window. EXIF values may live beyond
/// this window (for example, a HEIC item's data or a TIFF string offset).
const int _headBytes = 1024 * 1024;

/// The capture time of an image's bytes, or null (no EXIF, unreadable).
Future<ExifMoment?> readExifMoment(Uint8List head) async =>
    (await _readPhotoExif(head)).moment;

Future<({ExifMoment? moment, bool hasCameraExif})> _readPhotoExif(
  Uint8List head,
) async {
  try {
    final tags = await readExifFromBytes(head);
    String? tag(String key) => tags[key]?.printable;
    final original = tag('EXIF DateTimeOriginal');
    final moment = parseExifDateTime(
      original ?? tag('EXIF DateTimeDigitized'),
      offset: original != null
          ? tag('EXIF OffsetTimeOriginal')
          : tag('EXIF OffsetTimeDigitized'),
    );
    return (
      moment: moment,
      hasCameraExif:
          original != null ||
          tags.containsKey('Image Make') ||
          tags.containsKey('Image Model'),
    );
  } on Object catch (e) {
    debugPrint('import: EXIF read failed: $e');
    return (moment: null, hasCameraExif: false);
  }
}

final _screenshotName = RegExp(
  r'screenshot|screen_shot|ảnh chụp màn hình',
  caseSensitive: false,
);

bool _isPng(Uint8List head) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (head.length < signature.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (head[i] != signature[i]) return false;
  }
  return true;
}

class ImagePickerImportPicker implements ImportPhotoPicker {
  ImagePickerImportPicker([ImagePicker? picker])
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<List<ImportPhoto>> pickPhotos({
    int limit = importMaxPhotos,
    void Function(int done, int total)? onProgress,
  }) async {
    // Ask for metadata explicitly, without resizing or reducing quality.
    // iOS may still export/re-encode a library asset; this does not guarantee
    // EXIF or expose PHAsset.creationDate. Read before our own compression,
    // and leave fresh cache timestamps undated when metadata is missing.
    final files = await _picker.pickMultiImage(
      limit: limit < 2 ? 2 : limit,
      requestFullMetadata: true,
    );
    return _describe(files, onProgress: onProgress);
  }

  @override
  Future<List<ImportPhoto>> recoverLost() async {
    if (!Platform.isAndroid) return const [];
    try {
      final lost = await _picker.retrieveLostData();
      if (lost.isEmpty || lost.type == RetrieveType.video) return const [];
      return await _describe(lost.files ?? const []);
    } on Object catch (e) {
      debugPrint('import: retrieveLostData failed: $e');
      return const [];
    }
  }

  Future<List<ImportPhoto>> _describe(
    List<XFile> files, {
    void Function(int done, int total)? onProgress,
  }) async {
    final out = <ImportPhoto>[];
    if (files.isNotEmpty) onProgress?.call(0, files.length);
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      try {
        out.add(await _describeOne(f));
      } on Object catch (e) {
        // One unreadable file must not drop the others.
        debugPrint('import: cannot read ${f.name}: $e');
      }
      onProgress?.call(i + 1, files.length);
    }
    return out;
  }

  Future<ImportPhoto> _describeOne(XFile f) async {
    final file = File(f.path);
    final size = await file.length();
    final modified = await f.lastModified();
    final raf = await file.open();
    Uint8List head;
    Uint8List tail = Uint8List(0);
    try {
      head = await raf.read(size < _headBytes ? size : _headBytes);
      if (size > _headBytes) {
        await raf.setPosition(size - 64 * 1024);
        tail = await raf.read(64 * 1024);
      }
    } finally {
      await raf.close();
    }
    final hash = sha1.convert([
      ...head.take(64 * 1024),
      ...tail,
      ...'$size'.codeUnits,
    ]).toString();
    var exif = await _readPhotoExif(head);
    if (exif.moment == null && size > head.length) {
      // A prefix is not the complete metadata container. Read one original
      // at a time only when needed; never infer capture time from compression.
      exif = await _readPhotoExif(await file.readAsBytes());
    }
    final name = f.name;
    return ImportPhoto(
      path: f.path,
      modified: modified,
      exif: exif.moment,
      size: size,
      fingerprint: hash,
      name: name,
      likelyScreenshot:
          !exif.hasCameraExif &&
          (_screenshotName.hasMatch(name) || _isPng(head)),
    );
  }
}

final importPhotoPickerProvider = Provider<ImportPhotoPicker>(
  (ref) => ImagePickerImportPicker(),
);
