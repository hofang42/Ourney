import 'package:flutter/material.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../ui/ui.dart';
import '../domain/journey_progress.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

const shelfAlbumGap = 16.0;
const shelfAlbumRadius = BorderRadius.only(
  topLeft: Radius.circular(4),
  bottomLeft: Radius.circular(4),
  topRight: Radius.circular(14),
  bottomRight: Radius.circular(14),
);

String? shelfCoverBand(
  JourneysL10n l10n,
  Journey journey,
  JourneyProgress? progress,
) {
  final count = progress?.checkInsByDate.length;
  // Moments are photos (several a day), like the Wrapped totals.
  final photos = progress?.allCheckIns.length;
  return count == null
      ? null
      : (journey.durationDays == null
            ? l10n.journeys_albumMoments(photos!)
            : l10n.journeys_albumDays(count, journey.durationDays!));
}

class ShelfCoverArtwork extends StatelessWidget {
  const ShelfCoverArtwork({
    required this.journey,
    required this.cover,
    required this.band,
    this.alignment = Alignment.center,
    super.key,
  });
  final Journey journey;
  final CheckIn? cover;
  final String? band;
  final Alignment alignment;
  @override
  Widget build(BuildContext context) {
    final pal = JourneyPalette.of(context, styleOfJourney(journey));
    final l10n = JourneysL10n.of(context);
    final ui = context.ui;
    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: shelfAlbumRadius,
            child: cover != null
                ? JourneyPhoto(
                    checkIn: cover!,
                    cover: true,
                    cacheWidth: 400,
                    alignment: alignment,
                  )
                : ColoredBox(
                    color: pal.paper,
                    child: Center(
                      child: uiJourneyGlyph(
                        journey.emoji,
                        journey.templateId,
                        size: 40,
                        color: pal.ink,
                      ),
                    ),
                  ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: shelfAlbumRadius,
              border: Border.all(color: ui.border),
            ),
          ),
          if (band != null)
            Positioned(
              top: 12,
              left: -4,
              right: 12,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  color: UiCamera.bg,
                  child: Text(
                    band!.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.body(
                      size: 9,
                      weight: FontWeight.w700,
                      height: 1.3,
                      tracking: 0.08,
                      color: UiCamera.onPhoto,
                    ),
                  ),
                ),
              ),
            ),
          if (journey.origin == JourneyOrigin.imported)
            Positioned(
              left: 8,
              bottom: 8,
              child: UiTag(
                label: l10n.journeys_imported,
                background: UiCamera.bg,
                foreground: UiCamera.onPhoto,
                borderColor: UiCamera.outline,
              ),
            ),
        ],
      ),
    );
  }
}
