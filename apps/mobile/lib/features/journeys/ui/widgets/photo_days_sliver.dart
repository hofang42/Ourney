import 'package:flutter/material.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../../ui/ui.dart';
import '../../domain/journey_time.dart';
import '../../domain/timeline_window.dart';
import '../../l10n/generated/journeys_localizations.dart';
import '../journey_photo.dart';
import 'timeline_common.dart';

/// A single tappable thumbnail per photo day, across the whole timeline.
class PhotoDaysSliver extends StatelessWidget {
  const PhotoDaysSliver({
    required this.days,
    required this.onTapDay,
    super.key,
  });

  final List<TimelinePhotoDay> days;
  final ValueChanged<LocalDate> onTapDay;

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    if (days.isEmpty) {
      return SliverToBoxAdapter(
        child: UiEmptyState(
          glyph: const OurneyIcon(name: 'gallery', size: 24),
          title: l10n.journeys_photoLogEmpty,
        ),
      );
    }
    final dates = MaterialLocalizations.of(context);
    const side = 72.0;
    final cacheWidth = (side * MediaQuery.devicePixelRatioOf(context)).ceil();
    return SliverList.builder(
      itemCount: days.length,
      itemBuilder: (context, i) {
        final day = days[i];
        final date = dates.formatFullDate(displayDate(day.date));
        final count = l10n.journeys_timelinePhotoCount(day.count);
        return UiPressable(
          key: ValueKey('photo-day-${day.date}'),
          semanticLabel: '$date, $count',
          excludeChildSemantics: true,
          onPressed: () => onTapDay(day.date),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: UiSpace.sm),
            child: Row(
              children: [
                UiHero(
                  tag: UiHeroTags.dayPhoto(day.cover.id),
                  borderRadiusBegin: BorderRadius.circular(UiRadius.otp),
                  borderRadiusEnd: BorderRadius.circular(UiRadius.card),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(UiRadius.otp),
                    child: SizedBox.square(
                      dimension: side,
                      child: JourneyPhoto(
                        checkIn: day.cover,
                        cacheWidth: cacheWidth,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: UiSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(date, style: timelineHeading(context)),
                      Text(
                        count,
                        style: UiText.muted(color: context.ui.inkMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: UiSpace.sm),
                OurneyIcon(
                  name: 'chevron-right',
                  size: 18,
                  flat: true,
                  color: context.ui.ink,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
