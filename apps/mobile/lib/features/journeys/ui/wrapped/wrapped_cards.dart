import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../../ui/ui.dart';
import '../../../share_card/domain/share_card_content.dart';
import '../../../share_card/ui/share_card.dart';
import '../../domain/journey_title.dart';
import '../../domain/wrapped_story.dart';
import '../../l10n/generated/journeys_localizations.dart';
import '../journey_photo.dart';
import '../widgets/ticket_paper.dart';
import 'wrapped_visuals.dart';

enum WrappedCardLayout { photo, ticket }

/// Both layouts consume the same caller-only, privacy-filtered photo list.
/// The widget is the actual export surface, not a separate preview mock.
class WrappedExportCard extends ConsumerWidget {
  const WrappedExportCard({
    required this.journey,
    required this.skin,
    required this.stats,
    required this.layout,
    required this.format,
    required this.blur,
    required this.hiddenPhotoIds,
    required this.hideKg,
    required this.hideBrand,
    required this.membership,
    this.weights,
    this.hideTitle = false,
    super.key,
  });

  final Journey journey;
  final PersonaSkinId skin;
  final WrappedStats stats;
  final WrappedCardLayout layout;
  final ShareCardFormat format;
  final bool blur;
  final Set<String> hiddenPhotoIds;
  final bool hideKg;
  final bool hideBrand;
  final bool hideTitle;
  final Membership? membership;
  final String? weights;

  List<CheckIn> get exportPhotos => stats.photos
      .where(
        (c) =>
            !hiddenPhotoIds.contains(c.id) &&
            c.userId == (membership?.userId ?? journey.ownerId),
      )
      .toList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos = exportPhotos;
    final title = hideTitle && skin != PersonaSkinId.quietTransformer
        ? JourneysL10n.of(context).journeys_wrapped_sigMinimalDays(stats.days)
        : wrappedSummaryTitle(JourneysL10n.of(context), journey, skin, stats);
    if (layout == WrappedCardLayout.ticket) {
      return _TicketCard(
        journey: journey,
        skin: skin,
        stats: stats,
        format: format,
        photos: photos,
        blur: blur,
        hideBrand: hideBrand,
        hideTitle: hideTitle,
        weights: hideKg ? null : weights,
      );
    }
    // Newest first, and the oldest always stays in the last slot, so a card
    // that pairs Day 01 with Day N (quiet) gets the real first photo.
    final slots = photos.length > 20
        ? [...photos.reversed.take(19), photos.first]
        : photos.reversed.toList();
    final images = <ImageProvider>[
      for (final photo in slots)
        ?JourneyPhoto.watchThumbnail(photo, ref, cacheWidth: 480),
    ];
    final content = ShareCardContent.from(
      journey: journey,
      membership: membership,
      streak: StreakSummary(
        current: 0,
        best: stats.streak ?? 0,
        completed: stats.days,
        checkedInToday: false,
        atRisk: false,
        progress: stats.days / stats.total,
        dayIndex: stats.total,
      ),
      dayNumber:
          journey.startDate.daysUntil(stats.lastDay ?? journey.startDate) + 1,
      checkIns: photos,
      number: ShareCardNumber.day,
      forceHideMetric: hideKg,
      weightNumbersOptIn: !hideKg,
      blurPhotosOnShare: blur,
      photoCount: photos.length,
    );
    return SizedBox.fromSize(
      size: format.logicalSize,
      child: ColoredBox(
        color: context.ui.bg,
        child: Padding(
          padding: format.contentPadding,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ShareCard(
                key: const ValueKey('wrapped-photo-card'),
                content: content,
                format: ShareCardFormat.feed,
                blur: blur,
                skinId: uiSkinIdFor(skin),
                photo: images.firstOrNull,
                gallery: images.skip(1).toList(),
                hideBrand: hideBrand,
                wrappedTitle: title,
                wrappedWeights: hideKg ? null : weights,
                wrappedFirstDay: photos.isEmpty
                    ? null
                    : journey.startDate.daysUntil(photos.first.localDate) + 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({
    required this.journey,
    required this.skin,
    required this.stats,
    required this.format,
    required this.photos,
    required this.blur,
    required this.hideBrand,
    required this.hideTitle,
    this.weights,
  });
  final Journey journey;
  final PersonaSkinId skin;
  final WrappedStats stats;
  final ShareCardFormat format;
  final List<CheckIn> photos;
  final bool blur;
  final bool hideBrand;
  final bool hideTitle;
  final String? weights;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    final font =
        UiSkinScope.maybeOf(context)?.skin.headingFont ??
        uiSkinById(uiSkinIdFor(skin)).headingFont;
    final end = stats.lastDay ?? journey.endDate ?? journey.startDate;
    final trophy = journey.dna?['trophy'];
    final endpoints = photos.isEmpty
        ? <CheckIn>[]
        : [photos.first, if (photos.length > 1) photos.last];
    return SizedBox.fromSize(
      key: const ValueKey('wrapped-ticket-card'),
      size: format.logicalSize,
      child: ColoredBox(
        color: ui.bg,
        child: Padding(
          padding: format.contentPadding,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 300,
                child: TicketPaper(
                  radius: UiRadius.input,
                  seam: TicketSeam.bottom,
                  topBar: ui.accent,
                  grid: skin == PersonaSkinId.minimalistHabit,
                  shadow: skin == PersonaSkinId.quietTransformer ? 2 : 5,
                  top: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            OurneyIcon(
                              name: 'trophy',
                              size: 20,
                              color: ui.accent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.journeys_wrapped_eyebrowFinish,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.eyebrow(color: ui.ink),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (endpoints.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: uiJourneyGlyph(
                              journey.emoji,
                              journey.templateId,
                              size: 52,
                            ),
                          )
                        else
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var i = 0; i < endpoints.length; i++) ...[
                                if (i > 0) const SizedBox(width: 12),
                                Transform.rotate(
                                  angle: i == 0 ? -0.035 : 0.035,
                                  child: Container(
                                    width: 104,
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: ui.surface,
                                      border: Border.all(color: ui.outline),
                                    ),
                                    child: Column(
                                      children: [
                                        SizedBox(
                                          height: 114,
                                          width: 94,
                                          child: WrappedPhoto(
                                            checkIn: endpoints[i],
                                            blur: blur,
                                            thumbnail: false,
                                            cacheWidth: 900,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          l10n.journeys_wrapped_finishDay(
                                            (journey.startDate.daysUntil(
                                                      endpoints[i].localDate,
                                                    ) +
                                                    1)
                                                .toString()
                                                .padLeft(2, '0'),
                                          ),
                                          style: UiText.eyebrow(color: ui.ink),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        const SizedBox(height: 14),
                        // A hidden title must not repeat the eyebrow, so the
                        // count takes the heading slot instead.
                        if (!hideTitle || stats.days > 0)
                          Text(
                            hideTitle
                                ? keepNumberWithUnit(
                                    l10n.journeys_wrapped_finishCount(
                                      stats.days,
                                      stats.moments,
                                    ),
                                  )
                                : journey.title,
                            key: hideTitle
                                ? const ValueKey('wrapped-summary-title')
                                : null,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.heading(
                              font: font,
                              size: 24,
                              height: 1.35,
                              color: ui.ink,
                            ),
                          ),
                        const SizedBox(height: 6),
                        Text(
                          '${formatWrappedDate(journey.startDate, l10n.localeName)} · ${formatWrappedDate(end, l10n.localeName)}',
                          style: UiText.muted(
                            color: ui.inkMuted,
                            size: 12,
                          ).copyWith(height: 1.35),
                        ),
                        const SizedBox(height: 8),
                        if (!hideTitle && stats.days > 0)
                          Text(
                            keepNumberWithUnit(
                              l10n.journeys_wrapped_finishCount(
                                stats.days,
                                stats.moments,
                              ),
                            ),
                            key: const ValueKey('wrapped-summary-title'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: UiText.body(
                              size: 13,
                              height: 1.35,
                              color: ui.ink,
                            ),
                          ),
                        if (weights != null)
                          Text(
                            weights!,
                            key: const ValueKey('wrapped-weights'),
                            style: UiText.body(
                              size: 13,
                              height: 1.35,
                              color: ui.ink,
                            ),
                          ),
                      ],
                    ),
                  ),
                  stub: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!hideTitle &&
                          trophy is String &&
                          trophy.trim().isNotEmpty) ...[
                        Text(
                          l10n.journeys_wrapped_finishTrophy(trophy.trim()),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.body(
                            size: 13,
                            height: 1.35,
                            color: ui.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Transform.rotate(
                        angle: -0.055,
                        child: FittedBox(
                          child: UiStamp(
                            l10n.journeys_wrapped_finishStamp(
                              formatWrappedDate(end, l10n.localeName),
                            ),
                            key: const ValueKey('wrapped-ticket-seal'),
                            color: ui.accent,
                            skinId: uiSkinIdFor(skin),
                            animate: false,
                            haptics: false,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l10n.journeys_wrapped_finishSlogan,
                        textAlign: TextAlign.center,
                        style: UiText.body(
                          size: 12,
                          height: 1.4,
                          color: ui.inkMuted,
                        ),
                      ),
                      if (!hideBrand) ...[
                        const SizedBox(height: 12),
                        const UiCompactWordmark(
                          key: ValueKey('wrapped-brand'),
                          size: 68,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
