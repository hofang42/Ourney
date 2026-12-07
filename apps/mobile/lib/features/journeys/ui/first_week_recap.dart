import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:uuid/uuid.dart';

import '../../../app/providers.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../../share_card/data/share_card_providers.dart';
import '../../share_card/domain/share_card_content.dart' show ShareCardFormat;
import '../../share_card/ui/share_card.dart' show shareCardBlurSigma;
import '../data/first_week_recap.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_time.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_style.dart';

Future<void> showFirstWeekRecap(
  BuildContext context,
  Journey journey,
  String memberId,
) => showUiSheet<void>(
  context: context,
  builder: (_) => UiSkinScope(
    skinId: uiSkinIdFor(skinOfJourney(journey)),
    variant: journey.color ?? 0,
    child: _Preview(journeyId: journey.id, memberId: memberId),
  ),
);

class FirstWeekInvitation extends ConsumerWidget {
  const FirstWeekInvitation({
    required this.journey,
    required this.memberId,
    super.key,
  });

  final Journey journey;
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pref = firstWeekSkipKey(memberId, journey.id);
    if (ref.watch(firstWeekSkippedProvider(pref))) {
      return const SizedBox.shrink();
    }
    final l = JourneysL10n.of(context);
    return Row(
      children: [
        Expanded(
          child: UiRow(
            key: const ValueKey('first-week-invitation'),
            title: l.journeys_firstWeek,
            leading: const OurneyIcon(name: 'lock', size: 20),
            subtitle: Text(
              l.journeys_firstWeekPreview,
              style: UiText.muted(color: context.ui.inkMuted),
            ),
            divider: false,
            showChevron: false,
            onPressed: () => showFirstWeekRecap(context, journey, memberId),
          ),
        ),
        UiTextAction(
          key: const ValueKey('first-week-skip'),
          label: l.journeys_firstWeekSkip,
          expand: false,
          onPressed: () async {
            try {
              await ref.read(sharedPreferencesProvider).setBool(pref, true);
              if (context.mounted) {
                ref.invalidate(firstWeekSkippedProvider(pref));
              }
            } on Object {
              if (context.mounted) {
                showUiToast(
                  context,
                  AppLocalizations.of(context).common_errorGeneric,
                );
              }
            }
          },
        ),
      ],
    );
  }
}

class _Preview extends ConsumerStatefulWidget {
  const _Preview({required this.journeyId, required this.memberId});
  final String journeyId;
  final String memberId;

  @override
  ConsumerState<_Preview> createState() => _PreviewState();
}

class _PreviewState extends ConsumerState<_Preview> {
  final _card = GlobalKey();
  bool _saving = false;
  String? _message;

  Future<void> _save(FirstWeekRecap selection) async {
    bool current() =>
        mounted &&
        ModalRoute.of(context)?.isCurrent == true &&
        ref.read(firstWeekRecapProvider(widget.journeyId)) == selection;
    if (_saving || !current()) return;
    final boundary = _card.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return;
    final l = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    setState(() {
      _saving = true;
      _message = null;
    });
    File? temporary;
    try {
      final file = await ref
          .read(shareCardExporterProvider)
          .export(
            boundary,
            ShareCardFormat.feed,
            baseName: 'ourney-first-week-${const Uuid().v4()}',
          );
      temporary = File(file.path);
      if (!current()) return;
      await ref
          .read(shareCardSaverProvider)
          .saveImage(path: file.path, mimeType: file.mimeType);
      if (mounted) _message = l.journeys_wrapped_cardSaved;
    } on ShareCardSaveException catch (e) {
      _message = e.isPermissionDenied
          ? app.common_photoSavePermissionDenied
          : app.common_errorGeneric;
    } on Object {
      _message = app.common_errorGeneric;
    } finally {
      try {
        await temporary?.delete();
      } on FileSystemException {
        // The OS can also clear this app-private temporary file.
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final recap = ref.watch(firstWeekRecapProvider(widget.journeyId));
    final allowed = recap != null && recap.memberId == widget.memberId;
    final sources = [
      if (allowed)
        for (final photo in recap.photos)
          (storagePath: photo.photoPath, localFile: photo.localPhotoFile),
    ];
    final frames = [
      for (final source in sources) ref.watch(recapFrameProvider(source)),
    ];
    final ready =
        allowed &&
        frames.every(
          (frame) => !frame.isLoading && !frame.hasError && frame.hasValue,
        );
    return Column(
      key: const ValueKey('first-week-preview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.journeys_firstWeekPreview,
          style: UiText.h2(color: context.ui.ink),
        ),
        const SizedBox(height: UiSpace.md),
        if (allowed)
          FittedBox(
            child: RepaintBoundary(
              key: _card,
              child: _PhotoCard(
                photos: recap.photos,
                frames: frames,
                blur: recap.blur,
              ),
            ),
          )
        else
          Text(l.journeys_photoUnavailable),
        if (allowed &&
            frames.any((frame) => frame.hasError && !frame.isLoading))
          UiTextAction(
            label: app.common_retry,
            onPressed: () {
              for (var i = 0; i < frames.length; i++) {
                if (frames[i].hasError && !frames[i].isLoading) {
                  ref.invalidate(shareCardPhotoFileProvider(sources[i]));
                  ref.invalidate(recapFrameProvider(sources[i]));
                }
              }
            },
          ),
        if (ready) ...[
          const SizedBox(height: UiSpace.md),
          UiButton.secondary(
            key: const ValueKey('first-week-save'),
            label: l.journeys_firstWeekSave,
            onPressed: _saving ? null : () => _save(recap),
          ),
          if (_message != null)
            Semantics(liveRegion: true, child: Text(_message!)),
        ],
        UiTextAction(
          label: app.common_close,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.photos,
    required this.frames,
    required this.blur,
  });
  final List<CheckIn> photos;
  final List<AsyncValue<ui.Image>> frames;
  final bool blur;

  Widget _photo(CheckIn photo, ui.Image frame) {
    final image = RawImage(
      key: ValueKey('recap-photo-${photo.id}'),
      image: frame,
      fit: BoxFit.cover,
    );
    if (!blur) return image;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: shareCardBlurSigma,
        sigmaY: shareCardBlurSigma,
        tileMode: ui.TileMode.clamp,
      ),
      child: image,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.ui;
    final dates = MaterialLocalizations.of(context);
    Widget tile(int index) {
      final frame = frames[index];
      final image = frame.asData?.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRect(
              child: image == null || frame.isLoading
                  ? Center(
                      child: frame.hasError && !frame.isLoading
                          ? Text(
                              JourneysL10n.of(context)
                                  .journeys_photoUnavailable,
                              textAlign: TextAlign.center,
                            )
                          : UiSpinner(
                              semanticsLabel: AppLocalizations.of(context)
                                  .common_loading,
                            ),
                    )
                  : _photo(photos[index], image),
            ),
          ),
          Text(
            dates.formatShortDate(displayDate(photos[index].localDate)),
            style: UiText.body(color: colors.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );
    }

    return Container(
      width: ShareCardFormat.feed.logicalSize.width,
      height: ShareCardFormat.feed.logicalSize.height,
      padding: const EdgeInsets.all(UiSpace.lg),
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            JourneysL10n.of(context).journeys_firstWeek,
            style: UiText.h2(color: colors.ink),
          ),
          const SizedBox(height: UiSpace.sm),
          Expanded(flex: 3, child: tile(0)),
          const SizedBox(height: UiSpace.sm),
          Expanded(
            flex: 2,
            child: Row(
              children: [
                Expanded(child: tile(1)),
                const SizedBox(width: UiSpace.sm),
                Expanded(child: tile(2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
