import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:ourney_core/ourney_core.dart' show LocalDate;

import '../../../../ui/ui.dart';
import '../../domain/journey_time.dart';
import '../../domain/timeline_window.dart';
import '../../l10n/generated/journeys_localizations.dart';
import '../journey_photo.dart';
import 'timeline_common.dart';

/// A single tappable thumbnail per photo day, across the whole timeline.
class PhotoDaysSliver extends StatefulWidget {
  const PhotoDaysSliver({
    required this.days,
    required this.onTapDay,
    super.key,
  });

  final List<TimelinePhotoDay> days;
  final Future<void> Function(TimelinePhotoDay) onTapDay;

  @override
  State<PhotoDaysSliver> createState() => _PhotoDaysSliverState();
}

class _PhotoDaysSliverState extends State<PhotoDaysSliver> {
  final _anchorKey = GlobalKey();
  LocalDate? _anchorDate;

  Future<void> _openDay(BuildContext rowContext, TimelinePhotoDay day) async {
    final position = Scrollable.of(rowContext).position;
    final row = rowContext.findRenderObject()!;
    final viewport = RenderAbstractViewport.of(row);
    final inset = viewport.getOffsetToReveal(row, 0).offset - position.pixels;
    final before = widget.days;
    await widget.onTapDay(day);
    if (!mounted || identical(before, widget.days)) return;
    if (!widget.days.any((d) => d.date == day.date)) return;
    setState(() => _anchorDate = day.date);
    _restoreRow(day.date, inset);
  }

  void _restoreRow(LocalDate date, double inset, {int attempts = 4}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _anchorKey.currentContext;
      if (context == null || _anchorDate != date) return;
      final row = context.findRenderObject()!;
      final position = Scrollable.of(context).position;
      final target =
          (RenderAbstractViewport.of(row).getOffsetToReveal(row, 0).offset -
                  inset)
              .clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((position.pixels - target).abs() < 0.5) return;
      position.jumpTo(target);
      if (attempts > 1) _restoreRow(date, inset, attempts: attempts - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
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
    Widget buildRow(int i) => Builder(
      builder: (rowContext) {
        final day = days[i];
        final date = dates.formatFullDate(displayDate(day.date));
        final count = l10n.journeys_timelinePhotoCount(day.count);
        return UiPressable(
          key: ValueKey('photo-day-${day.date}'),
          semanticLabel: '$date, $count',
          excludeChildSemantics: true,
          onPressed: () => _openDay(rowContext, day),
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
    final anchor = _anchorDate == null
        ? -1
        : days.indexWhere((day) => day.date == _anchorDate);
    if (anchor < 0) {
      return SliverList.builder(
        itemCount: days.length,
        itemBuilder: (_, i) => buildRow(i),
      );
    }
    // Keep the selected day measurable even when synced days move it outside
    // the cache. The surrounding days still build lazily.
    return SliverMainAxisGroup(
      slivers: [
        SliverList.builder(
          itemCount: anchor,
          itemBuilder: (_, i) => buildRow(i),
        ),
        SliverToBoxAdapter(
          child: IndexedSemantics(
            key: _anchorKey,
            index: anchor,
            child: buildRow(anchor),
          ),
        ),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (_, i) => buildRow(anchor + 1 + i),
            childCount: days.length - anchor - 1,
            semanticIndexOffset: anchor + 1,
          ),
        ),
      ],
    );
  }
}
