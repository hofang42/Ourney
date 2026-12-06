import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../ui/ui.dart';

/// Photo of a check-in: thumbnail in grid cells, full photo in the viewer.
/// Shows [fallback] while loading or when the file cannot be read.
class JourneyPhoto extends ConsumerWidget {
  const JourneyPhoto({
    required this.checkIn,
    this.thumbnail = true,
    this.attachment = false,
    this.cover = false,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.fallback,
    super.key,
  });

  final CheckIn checkIn;
  final bool thumbnail;
  final bool cover;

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

final journeyImageSizeProvider = FutureProvider.autoDispose
    .family<Size?, ImageProvider>((ref, image) {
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
    });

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
