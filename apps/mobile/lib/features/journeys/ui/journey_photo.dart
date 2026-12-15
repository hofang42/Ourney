import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../data/media_store.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../l10n/generated/journeys_localizations.dart';

/// Photo of a check-in: thumbnail in grid cells, full photo in the viewer.
/// Shows [fallback] while loading or when the file cannot be read.
class JourneyPhoto extends ConsumerWidget {
  const JourneyPhoto({
    required this.checkIn,
    this.thumbnail = true,
    this.attachment = false,
    this.cover = false,
    this.dayOriginal = false,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.fallback,
    super.key,
  });

  final CheckIn checkIn;
  final bool thumbnail;
  final bool cover;
  final bool dayOriginal;

  /// Shows the historical attachment submitted by this check-in's author.
  final bool attachment;
  final BoxFit fit;
  final Alignment alignment;
  final int? cacheWidth;
  final Widget? fallback;

  /// Resolve the same provider used by this widget for thumbnail precaching.
  static ImageProvider? watchThumbnail(
    CheckIn checkIn,
    WidgetRef ref, {
    int? cacheWidth,
  }) {
    final path = _watchPath(checkIn, ref, thumbnail: true, attachment: false);
    return path == null
        ? null
        : ResizeImage.resizeIfNeeded(cacheWidth, null, FileImage(File(path)));
  }

  static ImageProvider? watchOriginal(CheckIn photo, WidgetRef ref) {
    final path = _watchPath(photo, ref, thumbnail: false, attachment: false);
    return path == null ? null : FileImage(File(path));
  }

  static DayPhotoSource daySource(CheckIn photo, {int? cacheWidth}) => (
    local: photo.localPhotoFile,
    path: photo.photoPath,
    uploaded: photo.uploaded,
    cacheWidth: cacheWidth,
  );

  Widget _buildDayOriginal(BuildContext context, WidgetRef ref) {
    final source = daySource(checkIn, cacheWidth: cacheWidth);
    final state = ref.watch(dayOriginalProvider(source));
    final art = state.asData?.value;
    if (art != null && !state.isLoading) {
      return Image(image: art.image, fit: fit, excludeFromSemantics: true);
    }
    final app = AppLocalizations.of(context);
    if (state.isLoading) {
      final loading = Center(
        child: UiSpinner(semanticsLabel: app.common_loading),
      );
      if (source.local != null) return loading;
      final preview = watchThumbnail(checkIn, ref, cacheWidth: cacheWidth);
      if (preview == null) return loading;
      return Image(
        image: preview,
        fit: fit,
        excludeFromSemantics: true,
        frameBuilder: (_, child, frame, _) => frame == null ? loading : child,
        errorBuilder: (_, _, _) => loading,
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            JourneysL10n.of(context).journeys_photoUnavailable,
            textAlign: TextAlign.center,
          ),
          UiTextAction(
            label: app.common_retry,
            onPressed: () {
              ref.invalidate(mediaFileProvider(checkIn.photoPath));
              ref.invalidate(dayOriginalProvider(source));
            },
          ),
        ],
      ),
    );
  }

  /// Use the original only after the thumbnail fails to load or decode.
  /// The shelf and framing controls must agree on the image being saved.
  static ({ImageProvider? image, AsyncValue<Size?> size}) watchCover(
    CheckIn photo,
    WidgetRef ref, {
    required int cacheWidth,
  }) {
    final thumb = watchThumbnail(photo, ref, cacheWidth: cacheWidth);
    if (thumb != null) {
      final size = ref.watch(journeyImageSizeProvider(thumb));
      if (size.isLoading || size.value != null) {
        return (image: thumb, size: size);
      }
    } else if (ref.watch(mediaFileProvider(photo.thumbPath)).isLoading) {
      return (image: null, size: const AsyncLoading<Size?>());
    }
    final full = watchOriginal(photo, ref);
    if (full == null) {
      final pending = ref.watch(mediaFileProvider(photo.photoPath)).isLoading;
      return (
        image: null,
        size: pending
            ? const AsyncLoading<Size?>()
            : const AsyncData<Size?>(null),
      );
    }
    final image = ResizeImage.resizeIfNeeded(cacheWidth, null, full);
    return (image: image, size: ref.watch(journeyImageSizeProvider(image)));
  }

  static String? _watchPath(
    CheckIn checkIn,
    WidgetRef ref, {
    required bool thumbnail,
    required bool attachment,
  }) {
    final attachmentPath = checkIn.partnerPhotoPath;
    if (attachment && attachmentPath == null) return null;
    final local = attachment
        ? checkIn.localPartnerPhotoFile
        : checkIn.localPhotoFile;
    final String? path;
    if (local != null && (attachment || !thumbnail || !checkIn.uploaded)) {
      path = local;
    } else {
      // Historical attachments only have a full-size image.
      final storagePath = attachment
          ? attachmentPath!
          : thumbnail
          ? checkIn.thumbPath
          : checkIn.photoPath;
      final resolved = ref.watch(mediaFileProvider(storagePath));
      path = resolved.value ?? (resolved.hasError ? local : null);
    }
    return path;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (dayOriginal) return _buildDayOriginal(context, ref);
    final placeholder = fallback ?? const _PhotoFallback();
    if (cover) {
      final art = watchCover(checkIn, ref, cacheWidth: cacheWidth ?? 400);
      if (art.image == null || art.size.value == null) return placeholder;
      return Image(
        image: art.image!,
        fit: fit,
        alignment: alignment,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => placeholder,
      );
    }
    final path = _watchPath(
      checkIn,
      ref,
      thumbnail: thumbnail,
      attachment: attachment,
    );
    if (path == null) return placeholder;
    return Image.file(
      File(path),
      key: ValueKey(path),
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => placeholder,
    );
  }
}

typedef DayPhotoSource = ({
  String? local,
  String path,
  bool uploaded,
  int? cacheWidth,
});
typedef DecodedDayPhoto = ({ImageProvider image, Size size});

/// Resolve just the authorized selection and keep its zoom and framing in sync.
final dayOriginalProvider = FutureProvider.autoDispose
    .family<DecodedDayPhoto?, DayPhotoSource>((ref, source) async {
      Future<DecodedDayPhoto?> decode(String path) async {
        final file = FileImage(File(path));
        final width = source.cacheWidth;
        final ImageProvider image = width == null
            ? file
            : ResizeImage(file, width: width, policy: ResizeImagePolicy.fit);
        final size = await _imageSize(ref, image);
        // Repairs keep the path. Do not retain a failed decode across Retry
        // or a fresh download that replaces the same disk entry.
        if (size == null) await image.evict();
        return size == null ? null : (image: image, size: size);
      }

      final local = source.local;
      if (local != null) {
        final art = await decode(local);
        if (art != null || !source.uploaded || !ref.mounted) return art;
      }
      final resolution = ref.watch(mediaFileProvider(source.path).future);
      // A disk miss is already downloading through the resolver. Only repair
      // an entry that existed before that asynchronous download completed.
      final store = ref.exists(mediaStoreProvider)
          ? ref.read(mediaStoreProvider)
          : null;
      final repairStore =
          store is CachedMediaStore &&
              store.remote != null &&
              !ref.read(appConfigProvider).localOnly &&
              store.files.fileFor(source.path).existsSync()
          ? store
          : null;
      final path = await resolution;
      if (!ref.mounted) return null;
      if (path != local) {
        final art = await decode(path);
        if (art != null || !ref.mounted) return art;
      }
      // Re-reading a corrupt disk cache entry would give Retry the same bytes.
      if (repairStore == null) return null;
      final fresh = await repairStore.reloadFromServer(source.path);
      return ref.mounted ? decode(fresh) : null;
    }, retry: (_, _) => null);

final journeyImageSizeProvider = FutureProvider.autoDispose
    .family<Size?, ImageProvider>(_imageSize);

Future<Size?> _imageSize(Ref ref, ImageProvider image) {
  final result = Completer<Size?>();
  final stream = image.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener(
    (info, _) {
      if (!result.isCompleted) {
        result.complete(
          Size(info.image.width.toDouble(), info.image.height.toDouble()),
        );
      }
      info.dispose();
    },
    onError: (Object _, StackTrace? _) {
      if (!result.isCompleted) result.complete(null);
    },
  );
  stream.addListener(listener);
  ref.onDispose(() => stream.removeListener(listener));
  return result.future;
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return ColoredBox(
      color: ui.success.withValues(alpha: 0.18),
      child: Center(
        child: OurneyIcon(name: 'check', color: ui.ink, size: 20, flat: true),
      ),
    );
  }
}
