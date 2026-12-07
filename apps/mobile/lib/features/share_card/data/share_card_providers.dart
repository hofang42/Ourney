import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:ourney_core/ourney_core.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/providers.dart';
import '../../../data/media_store.dart' show CachedMediaStore;
import 'share_card_exporter.dart';

/// Repository streams must not retry on their own (the repositories handle
/// offline/sync; retry timers would leak into widget tests).
Duration? _noRetry(int _, Object _) => null;

/// Wall clock for "today" (streak, day N). Override in tests.
final shareCardClockProvider = Provider<Clock>((ref) => const Clock());

final shareJourneyProvider = StreamProvider.autoDispose
    .family<Journey?, String>(
      (ref, id) => ref.watch(journeyRepositoryProvider).watch(id),
      retry: _noRetry,
    );

final shareMembershipProvider = StreamProvider.autoDispose
    .family<Membership?, String>(
      (ref, id) => ref.watch(journeyRepositoryProvider).watchMyMembership(id),
      retry: _noRetry,
    );

/// The caller's own check-ins (the card only ever shows the caller's
/// photos). Local-only mode has no user id: the membership's is used, or
/// every check-in (all of them are the caller's without a server).
final shareCheckInsProvider = StreamProvider.autoDispose
    .family<List<CheckIn>, String>((ref, id) {
      final userId =
          ref.watch(currentUserIdProvider) ??
          ref.watch(shareMembershipProvider(id)).value?.userId;
      return ref
          .watch(checkInRepositoryProvider)
          .watchForJourney(id, userId: userId);
    }, retry: _noRetry);

/// Local file of a check-in photo: the on-device file while it is not
/// uploaded, else [MediaStore.localFileFor] (disk cache keyed by path).
typedef ShareCardPhotoSource = ({String storagePath, String? localFile});

final shareCardPhotoFileProvider = FutureProvider.autoDispose
    .family<String, ShareCardPhotoSource>((ref, key) {
      final local = key.localFile;
      if (local != null && local.isNotEmpty) return local;
      return ref.watch(mediaStoreProvider).localFileFor(key.storagePath);
    }, retry: _noRetry);

/// Keep the actual first frame for the lifetime of the selection. The preview
/// and its export boundary paint this frame without a second file/cache read.
final shareCardOriginalProvider = FutureProvider.autoDispose
    .family<ui.Image, ShareCardPhotoSource>(_loadOriginal, retry: _noRetry);

/// Each visible recap tile is smaller than the width of the exported PNG.
final recapFrameProvider = FutureProvider.autoDispose
    .family<ui.Image, ShareCardPhotoSource>(
      (ref, source) => _loadOriginal(ref, source, shortEdge: 1080),
      retry: _noRetry,
    );

Future<ui.Image> _loadOriginal(
  Ref ref,
  ShareCardPhotoSource source, {
  int? shortEdge,
}) async {
  final path = await ref.watch(shareCardPhotoFileProvider(source).future);
  late final ui.Image image;
  try {
    image = await _decodeOriginal(path, shortEdge);
  } on Exception {
    if (!ref.mounted || source.localFile != null) rethrow;
    final store = ref.read(mediaStoreProvider);
    if (store is! CachedMediaStore || store.remote == null) rethrow;
    // A corrupted on-disk download otherwise survives every Retry.
    image = await _decodeOriginal(
      await store.reloadFromServer(source.storagePath),
      shortEdge,
    );
  }
  if (!ref.mounted) {
    image.dispose();
    throw StateError('Photo selection disposed');
  }
  ref.onDispose(image.dispose);
  return image;
}

Future<ui.Image> _decodeOriginal(String path, int? shortEdge) async {
  final buffer = await ui.ImmutableBuffer.fromFilePath(path);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (shortEdge == null || width <= shortEdge || height <= shortEdge) {
        return const ui.TargetImageSize();
      }
      return width <= height
          ? ui.TargetImageSize(width: shortEdge)
          : ui.TargetImageSize(height: shortEdge);
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Opens the system share sheet with a card image (FR-E2). Injectable so
/// tests can assert what is shared.
abstract interface class ShareCardSharer {
  Future<void> shareImage({
    required String path,
    required String mimeType,
    String? text,
    Rect? origin,
  });
}

/// share_plus 13: `SharePlus.instance.share(ShareParams(...))`.
class SharePlusShareCardSharer implements ShareCardSharer {
  const SharePlusShareCardSharer();

  @override
  Future<void> shareImage({
    required String path,
    required String mimeType,
    String? text,
    Rect? origin,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: mimeType)],
        text: text,
        // Required on iPad (popover anchor).
        sharePositionOrigin: origin,
      ),
    );
  }
}

final shareCardSharerProvider = Provider<ShareCardSharer>(
  (ref) => const SharePlusShareCardSharer(),
);

/// Error thrown when saving an exported share card to the device photo gallery
/// fails (e.g. `PERMISSION_DENIED`, `INVALID_FILE`, `SAVE_FAILED`).
class ShareCardSaveException implements Exception {
  const ShareCardSaveException({required this.code, this.message});

  final String code;
  final String? message;

  bool get isPermissionDenied => code == 'PERMISSION_DENIED';

  @override
  String toString() => 'ShareCardSaveException($code, $message)';
}

/// Saves an exported share-card image file to the device photo gallery so the
/// user can keep it locally. Injectable so tests can assert what is saved.
abstract interface class ShareCardSaver {
  Future<String> saveImage({required String path, required String mimeType});
}

class PlatformShareCardSaver implements ShareCardSaver {
  const PlatformShareCardSaver();

  static const channel = MethodChannel('ourney/media_saver');

  @override
  Future<String> saveImage({
    required String path,
    required String mimeType,
  }) async {
    final ext = mimeType == 'image/jpeg' ? 'jpg' : 'png';
    final fileName =
        'ourney-card-${DateTime.now().millisecondsSinceEpoch}.$ext';
    try {
      final saved = await channel.invokeMethod<String>('saveImage', {
        'path': path,
        'mimeType': mimeType,
        'fileName': fileName,
      });
      if (saved != null && saved.isNotEmpty) return saved;
      throw const ShareCardSaveException(
        code: 'SAVE_FAILED',
        message: 'Empty result from native media saver',
      );
    } on PlatformException catch (e) {
      throw ShareCardSaveException(code: e.code, message: e.message);
    } on MissingPluginException catch (e) {
      throw ShareCardSaveException(code: 'UNAVAILABLE', message: e.message);
    }
  }
}

final shareCardSaverProvider = Provider<ShareCardSaver>(
  (ref) => const PlatformShareCardSaver(),
);

final shareCardExporterProvider = Provider<ShareCardExporter>(
  (ref) => ShareCardExporter(),
);

/// Unwraps Riverpod's [ProviderException] (a dependency in error state).
Object shareRootError(Object error) {
  var e = error;
  while (e is ProviderException) {
    e = e.exception;
  }
  return e;
}

/// True while the data layer is not wired (placeholder repositories throw
/// [UnimplementedError] until B1 lands).
bool shareNotWired(Object error) => shareRootError(error) is UnimplementedError;
