import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_progress.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'shelf_cover_artwork.dart';

class AlbumCoverAction extends ConsumerWidget {
  const AlbumCoverAction({required this.photo, super.key});
  final CheckIn photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = JourneysL10n.of(context);
    return UiIconButton(
      key: const ValueKey('album-cover-open'),
      glyph: const OurneyIcon(name: 'gallery', size: 21),
      label: l10n.journeys_albumSetCover,
      onPressed: () => showUiSheet<void>(
        context: context,
        builder: (_) => _CoverPreview(photo: photo),
      ),
    );
  }
}

class _CoverPreview extends ConsumerStatefulWidget {
  const _CoverPreview({required this.photo});
  final CheckIn photo;

  @override
  ConsumerState<_CoverPreview> createState() => _CoverPreviewState();
}

class _CoverPreviewState extends ConsumerState<_CoverPreview> {
  bool _saving = false;
  Alignment? _draft;

  Future<void> _save(
    ShelfCoverKey key,
    String? id, [
    Alignment alignment = Alignment.center,
  ]) async {
    if (_saving) return;
    setState(() => _saving = true);
    final prefs = ref.read(sharedPreferencesProvider);
    final app = AppLocalizations.of(context);
    try {
      final name = shelfCoverPrefKey(key);
      if (id == null) {
        await prefs.remove(name);
      } else if (alignment == Alignment.center) {
        await prefs.setString(name, id);
      } else {
        await prefs.setStringList(name, [
          id,
          alignment.x.toString(),
          alignment.y.toString(),
        ]);
      }
      if (!mounted) return;
      ref.invalidate(shelfCoverProvider(key));
      Navigator.of(context).pop();
    } on Object {
      if (mounted) showUiToast(context, app.common_errorGeneric);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.photo;
    final app = AppLocalizations.of(context);
    final l = JourneysL10n.of(context);
    final member = ref
        .watch(myMembershipProvider(source.journeyId))
        .asData
        ?.value;
    final localOnly = ref.watch(appConfigProvider).localOnly;
    final viewer =
        ref.watch(currentUserIdProvider) ?? (localOnly ? member?.userId : null);
    final photos = ref
        .watch(myCheckInsProvider(source.journeyId))
        .asData
        ?.value;
    final photo = photos
        ?.where(
          (c) =>
              c.id == source.id &&
              c.userId == viewer &&
              c.journeyId == source.journeyId &&
              !c.moderated,
        )
        .firstOrNull;
    final key = (memberId: source.userId, journeyId: source.journeyId);
    final allowed =
        viewer == source.userId &&
        member?.userId == viewer &&
        member?.isActive == true &&
        member?.role == MemberRole.owner;
    final current = allowed ? ref.watch(shelfCoverProvider(key)) : null;
    final journey = ref
        .watch(journeyByIdProvider(source.journeyId))
        .asData
        ?.value;
    final alignment =
        _draft ??
        (current?.photoId == photo?.id ? current?.alignment : null) ??
        Alignment.center;
    final progress = journey == null || photos == null
        ? null
        : JourneyProgress.compute(
            journey: journey,
            membership: member,
            checkIns: photos,
            now: ref.watch(journeysNowProvider),
          );
    final image = allowed && photo != null
        ? JourneyPhoto.watchCover(photo, ref, cacheWidth: 400)
        : null;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.journeys_albumCoverPreview,
              style: UiText.h2(size: 22, color: context.ui.ink),
            ),
          ),
          const SizedBox(height: UiSpace.md),
          if (allowed && photo != null && journey != null) ...[
            _CoverFraming(
              photo: photo,
              journey: journey,
              band: shelfCoverBand(l, journey, progress),
              source: image?.size.value,
              alignment: alignment,
              onChanged: _saving
                  ? null
                  : (dx, dy) => setState(() {
                      final previous = _draft ?? alignment;
                      _draft = Alignment(
                        (previous.x + dx).clamp(-1.0, 1.0),
                        (previous.y + dy).clamp(-1.0, 1.0),
                      );
                    }),
              onCenter: _saving
                  ? null
                  : () => setState(() => _draft = Alignment.center),
            ),
            const SizedBox(height: UiSpace.md),
            if (image != null &&
                !image.size.isLoading &&
                image.size.value == null)
              Text(l.journeys_photoUnavailable),
            if (!localOnly && image?.size.value != null) ...[
              Text(
                l.journeys_albumCoverAccountReset,
                style: UiText.body(size: 14, color: context.ui.ink),
              ),
              const SizedBox(height: UiSpace.sm),
            ],
            UiButton(
              key: const ValueKey('album-cover-save'),
              label:
                  current?.photoId == photo.id &&
                      current?.alignment == alignment
                  ? l.journeys_albumCoverSelected
                  : app.common_save,
              onPressed: _saving || image?.size.value == null
                  ? null
                  : () => _save(key, photo.id, alignment),
            ),
          ] else
            Text(l.journeys_photoUnavailable),
          if (current != null)
            UiButton.secondary(
              key: const ValueKey('album-cover-auto'),
              label: l.journeys_albumCoverAuto,
              onPressed: _saving ? null : () => _save(key, null),
            ),
          UiTextAction(
            label: app.common_cancel,
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

class _CoverFraming extends StatelessWidget {
  const _CoverFraming({
    required this.photo,
    required this.journey,
    required this.band,
    required this.alignment,
    required this.onChanged,
    required this.onCenter,
    required this.source,
  });
  final CheckIn photo;
  final Journey journey;
  final String? band;
  final Alignment alignment;
  final void Function(double dx, double dy)? onChanged;
  final VoidCallback? onCenter;
  final Size? source;

  String _positionLabel(JourneysL10n l, bool horizontal) {
    final offset = horizontal ? alignment.x : alignment.y;
    final percent = (offset.abs() * 100).round();
    if (percent == 0) return l.journeys_coverPositionCentered;
    if (horizontal) {
      return offset < 0
          ? l.journeys_coverPositionLeft(percent)
          : l.journeys_coverPositionRight(percent);
    }
    return offset < 0
        ? l.journeys_coverPositionUp(percent)
        : l.journeys_coverPositionDown(percent);
  }

  @override
  Widget build(BuildContext context) {
    final l = JourneysL10n.of(context);
    final source = this.source;
    final width = MediaQuery.sizeOf(context).width;
    final safeWidth = width - MediaQuery.viewPaddingOf(context).horizontal;
    final shelfWidth =
        safeWidth.clamp(0.0, UiSpace.maxContent(width)) -
        2 * UiSpace.gutter(width);
    return LayoutBuilder(
      builder: (context, constraints) {
        final frameWidth = ((shelfWidth - shelfAlbumGap) / 2).clamp(
          1.0,
          constraints.maxWidth,
        );
        final frame = Size(frameWidth, frameWidth * 4 / 3);
        // BoxFit.cover crops one axis. Express the hidden span in screen pixels
        // so the image moves the same distance as the user's finger.
        final visible = source == null
            ? frame
            : applyBoxFit(BoxFit.cover, source, frame).source;
        final overflow = source == null
            ? Offset.zero
            : Offset(
                (source.width - visible.width) * frame.width / visible.width,
                (source.height - visible.height) *
                    frame.height /
                    visible.height,
              );
        final horizontal = overflow.dx > 0.01;
        final vertical = overflow.dy > 0.01;
        return Column(
          children: [
            GestureDetector(
              key: const ValueKey('album-cover-frame'),
              excludeFromSemantics: true,
              onHorizontalDragUpdate: horizontal && onChanged != null
                  ? (d) => onChanged!(-2 * d.delta.dx / overflow.dx, 0)
                  : null,
              onVerticalDragUpdate: vertical && onChanged != null
                  ? (d) => onChanged!(0, -2 * d.delta.dy / overflow.dy)
                  : null,
              child: SizedBox(
                width: frame.width,
                child: ShelfCoverArtwork(
                  journey: journey,
                  cover: photo,
                  band: band,
                  alignment: alignment,
                ),
              ),
            ),
            if (horizontal || vertical) ...[
              const SizedBox(height: UiSpace.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _positionLabel(l, horizontal),
                  textAlign: TextAlign.center,
                  style: UiText.body(size: 14, color: context.ui.ink),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  _CropButton(
                    key: ValueKey(
                      horizontal ? 'album-cover-left' : 'album-cover-up',
                    ),
                    icon: horizontal ? Icons.arrow_back : Icons.arrow_upward,
                    label: horizontal
                        ? l.journeys_coverLeft
                        : l.journeys_coverUp,
                    onPressed:
                        onChanged == null ||
                            (horizontal ? alignment.x : alignment.y) <= -1
                        ? null
                        : () => onChanged!(
                            horizontal ? -0.25 : 0,
                            vertical ? -0.25 : 0,
                          ),
                  ),
                  _CropButton(
                    key: const ValueKey('album-cover-center'),
                    icon: Icons.center_focus_strong_outlined,
                    label: l.journeys_coverCenter,
                    onPressed:
                        onChanged == null || alignment == Alignment.center
                        ? null
                        : onCenter,
                  ),
                  _CropButton(
                    key: ValueKey(
                      horizontal ? 'album-cover-right' : 'album-cover-down',
                    ),
                    icon: horizontal
                        ? Icons.arrow_forward
                        : Icons.arrow_downward,
                    label: horizontal
                        ? l.journeys_coverRight
                        : l.journeys_coverDown,
                    onPressed:
                        onChanged == null ||
                            (horizontal ? alignment.x : alignment.y) >= 1
                        ? null
                        : () => onChanged!(
                            horizontal ? 0.25 : 0,
                            vertical ? 0.25 : 0,
                          ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CropButton extends StatelessWidget {
  const _CropButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return UiIconButton(
      glyph: Icon(
        icon,
        color: onPressed == null ? context.ui.inkMuted : context.ui.ink,
      ),
      label: label,
      onPressed: onPressed,
    );
  }
}
