import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/app_routes.dart';
import '../../../app/providers.dart';
import '../../../shared/journey_style_name.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_progress.dart';
import '../domain/journey_strip.dart';
import '../domain/journey_time.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_actions.dart';
import 'journey_photo.dart';
import 'journey_style.dart';

/// Privacy glyph + word of a journey (V1.0 `Privacy`).
class JourneyPrivacy extends StatelessWidget {
  const JourneyPrivacy({required this.journey, this.color, super.key});

  final Journey journey;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    final (type, label) = switch (journey.visibility) {
      JourneyVisibility.private => (
        UiPrivacy.private,
        l10n.journeys_privacyPrivate,
      ),
      JourneyVisibility.link => (UiPrivacy.link, l10n.journeys_privacyLink),
      JourneyVisibility.group => (
        skinOfJourney(journey) == PersonaSkinId.coupleRituals
            ? UiPrivacy.couple
            : UiPrivacy.squad,
        l10n.journeys_privacyGroup,
      ),
    };
    return UiPrivacyTag(type: type, label: label, color: color);
  }

  /// The privacy word, for a parent's spoken label.
  String label(JourneysL10n l10n) => switch (journey.visibility) {
    JourneyVisibility.private => l10n.journeys_privacyPrivate,
    JourneyVisibility.link => l10n.journeys_privacyLink,
    JourneyVisibility.group => l10n.journeys_privacyGroup,
  };
}

/// V2 type id (`UiTypeBadge`) of a journey.
String journeyTypeId(Journey journey) {
  if (skinOfJourney(journey) == PersonaSkinId.coupleRituals) return 'couple';
  return switch (journey.templateId) {
    TemplateId.weightLoss => 'weight',
    TemplateId.englishDaily => 'study',
    TemplateId.travel => 'trip',
    TemplateId.workout30 => 'workout',
    _ => 'custom',
  };
}

/// Localized name of a V2 type id (see [journeyTypeId]).
String journeyTypeLabel(JourneysL10n l10n, String typeId) => switch (typeId) {
  'weight' => l10n.journeys_type_weight,
  'study' => l10n.journeys_type_study,
  'trip' => l10n.journeys_type_trip,
  'couple' => l10n.journeys_type_couple,
  'workout' => l10n.journeys_type_workout,
  _ => l10n.journeys_type_custom,
};

/// One journey row on the hub. Running journeys show recent daily photos
/// in [UiJourneyStripRow], with a separate camera cell for today.
/// Ended and archived ones keep the V1.0 `.journey-row`: 66dp thumbnail,
/// title, style dot + name, then today status and visibility.
class JourneyRow extends ConsumerWidget {
  const JourneyRow({
    required this.journey,
    this.showStartDate = false,
    super.key,
  });

  final Journey journey;

  /// Adds the localized start date so two journeys with one title can be told apart.
  final bool showStartDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = JourneysL10n.of(context);
    final ui = context.ui;
    final membership = ref.watch(myMembershipProvider(journey.id));
    final checkIns = ref.watch(myCheckInsProvider(journey.id));
    final progress = checkIns.hasValue
        ? JourneyProgress.compute(
            journey: journey,
            membership: membership.value,
            checkIns: checkIns.value!,
            now: ref.watch(journeysNowProvider),
          )
        : null;
    final active = journey.status == JourneyStatus.active;
    final style = styleOfJourney(journey);
    final pal = JourneyPalette.of(context, style);
    final latest = progress == null ? null : latestCheckIn(progress);

    final dayText = progress == null ? null : journeyDayOf(l10n, progress);
    final done = active && (progress?.checkedInToday ?? false);
    final statusText = switch (journey.status) {
      JourneyStatus.active =>
        progress == null
            ? null
            : (done ? l10n.journeys_rowDone : l10n.journeys_rowNotYet),
      JourneyStatus.ended => l10n.journeys_statusEnded,
      JourneyStatus.archived => l10n.journeys_statusArchived,
    };

    void open() {
      if (active) {
        unawaited(
          ref.read(activeJourneyIdProvider.notifier).select(journey.id),
        );
      }
      context.push(AppRoutes.journey(journey.id));
    }

    if (active) {
      final typeId = journeyTypeId(journey);
      if (journeyLocalDate(
        journey.timezone,
        ref.watch(journeysNowProvider),
      ).isBefore(journey.startDate)) {
        final start = MaterialLocalizations.of(context)
            .formatShortDate(displayDate(journey.startDate));
        return UiRow(
          key: ValueKey('journey-card-${journey.id}'),
          title: journey.title,
          leading: UiTypeBadge(type: typeId, size: 38),
          subtitle: Text(l10n.journeys_scheduledFor(start)),
          onPressed: open,
        );
      }
      final cover = ref.watch(
        journeyCoverPhotoProvider((journeyId: journey.id, useLatest: false)),
      );
      final typeLabel = journeyTypeLabel(l10n, typeId);
      final since = showStartDate
          ? l10n.journeys_listSince(
              DateFormat.yMd(Localizations.localeOf(context).toLanguageTag())
                  .format(displayDate(journey.startDate)),
            )
          : null;
      final privacy = JourneyPrivacy(journey: journey);
      // No flame at 0: the streak shows what is kept, never what was lost.
      final streak =
          progress != null &&
              progress.showStreak &&
              progress.summary.current > 0
          ? progress.summary.current
          : null;
      final subtitle = [
        typeLabel,
        ?dayText,
        if (journey.origin == JourneyOrigin.imported) l10n.journeys_imported,
      ].join(' · ');
      final locale = Localizations.localeOf(context).languageCode;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      Widget photo(CheckIn checkIn, double size) => JourneyPhoto(
        checkIn: checkIn,
        cacheWidth: (size * dpr).ceil(),
        fallback: ColoredBox(
          color: UiTypeBadge.pastelFor(typeId),
          child: Center(child: OurneyIcon(name: 'type-$typeId', size: 24)),
        ),
      );
      void snap() {
        unawaited(
          ref.read(activeJourneyIdProvider.notifier).select(journey.id),
        );
        unawaited(checkInNow(context, ref, journey.id));
      }

      final leading = cover == null
          ? null
          : SizedBox(
              width: 38,
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(UiRadius.thumb),
                  child: JourneyPhoto(
                    key: ValueKey('active-cover-${journey.id}'),
                    checkIn: cover.photo,
                    cover: true,
                    alignment: cover.alignment,
                    cacheWidth: (38 * dpr).ceil(),
                    fallback: Center(
                      child: UiTypeBadge(type: typeId, size: 38),
                    ),
                  ),
                ),
              ),
            );
      if (journey.whenProgress) {
        final lastDate = latest == null
            ? null
            : MaterialLocalizations.of(context)
                  .formatShortDate(displayDate(latest.localDate));
        return Padding(
          padding: const EdgeInsets.only(bottom: UiSpace.md),
          child: UiRow(
            key: ValueKey('journey-card-${journey.id}'),
            sticker: true,
            title: journey.title,
            leading: leading ?? UiTypeBadge(type: typeId, size: 38),
            subtitle: Text(
              [
                l10n.journeys_whenProgress,
                ?since,
                if (progress != null)
                  l10n.journeys_timelinePhotoCount(progress.allCheckIns.length),
                if (lastDate != null) l10n.journeys_lastCaptureDate(lastDate),
              ].join(' · '),
            ),
            meta: Text(privacy.label(l10n)),
            trailing: UiIconButton(
              key: ValueKey('add-progress-photo-${journey.id}'),
              glyph: const OurneyIcon(name: 'camera', size: 24),
              label: [
                l10n.journeys_progressAddPhoto(journey.title),
                ?since,
              ].join(', '),
              onPressed: snap,
            ),
            showChevron: false,
            onPressed: open,
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: UiSpace.md),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slots = UiJourneyStripRow.pastCapacityForWidth(
              constraints.maxWidth,
            );
            final days = progress == null
                ? const <StripDay>[]
                : recentStripDays(
                    start: progress.memberStart,
                    checkInsByDate: progress.checkInsByDate,
                    today: progress.today,
                    pastDays: slots,
                  );
            final todayPhoto = progress?.checkInsByDate[progress.today];
            return UiJourneyStripRow(
              key: ValueKey('journey-card-${journey.id}'),
              badge: typeId,
              leading: leading,
              title: journey.title,
              startDateLabel: since,
              meta: [subtitle, privacy.label(l10n)].join(' · '),
              streak: streak,
              loading: progress == null,
              emptyHint: progress != null && days.isEmpty && !done
                  ? l10n.journeys_stripFirstDay
                  : null,
              past: [
                for (final day in days)
                  UiStripCell(
                    weekday: stripWeekday(day.date, locale),
                    image: day.checkIn == null ? null : photo(day.checkIn!, 38),
                  ),
              ],
              todayLabel: l10n.journeys_stripToday,
              today: done && todayPhoto != null
                  ? UiStripToday.done(image: photo(todayPhoto, 52))
                  : UiStripToday.pending(
                      onSnap: snap,
                      label: [
                        l10n.journeys_snapTodayFor(journey.title),
                        ?since,
                      ].join(', '),
                    ),
              semanticLabel: [
                journey.title,
                ?since,
                subtitle,
                if (streak != null) l10n.journeys_cardStreak(streak),
                privacy.label(l10n),
                ?statusText,
                if (progress != null && days.isNotEmpty)
                  l10n.journeys_stripSummary(
                    days.where((d) => d.state == StripDayState.photo).length,
                    days.length,
                  ),
              ].join(', '),
              onTap: open,
            );
          },
        ),
      );
    }

    final meta = UiText.body(
      size: 11,
      weight: FontWeight.w500,
      height: 1.35,
      color: ui.inkMuted,
    );

    return UiRow(
      key: ValueKey('journey-card-${journey.id}'),
      title: journey.title,
      minHeight: 94,
      leading: ClipRRect(
        key: ValueKey('journey-badge-${journey.id}'),
        borderRadius: BorderRadius.circular(UiRadius.thumb),
        child: SizedBox.square(
          dimension: 66,
          child: latest != null
              ? JourneyPhoto(checkIn: latest, cacheWidth: 200)
              : ColoredBox(
                  color: pal.paper,
                  child: Center(
                    child: UiTypeBadge(type: journeyTypeId(journey), size: 44),
                  ),
                ),
        ),
      ),
      subtitle: UiStyleLabel(
        dot: style.accent,
        label: [
          journeyStyleName(context, style),
          ?dayText,
          if (journey.origin == JourneyOrigin.imported) l10n.journeys_imported,
        ].join(' · '),
      ),
      meta: Wrap(
        spacing: 10,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (progress != null && active && progress.showStreak)
            _Meta(
              icon: 'flame',
              text: '${progress.summary.current}',
              style: meta,
            ),
          if (statusText != null)
            _Meta(
              key: ValueKey('journey-status-${journey.id}'),
              icon: !active
                  ? 'trophy'
                  : done
                  ? 'check'
                  : 'clock',
              text: statusText,
              style: done ? meta.copyWith(color: ui.success) : meta,
            ),
          JourneyPrivacy(journey: journey),
        ],
      ),
      onPressed: open,
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({
    required this.icon,
    required this.text,
    required this.style,
    super.key,
  });

  final String icon;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OurneyIcon(name: icon, size: 14),
        const SizedBox(width: 3),
        Text(text, style: style),
      ],
    );
  }
}

/// Compact weekday labels for the photo strip, in the current app language.
String stripWeekday(LocalDate date, String languageCode) {
  final display = displayDate(date);
  if (languageCode == 'vi') {
    return display.weekday == DateTime.sunday
        ? 'CN'
        : 'T${display.weekday + 1}';
  }
  return DateFormat.E('en').format(display);
}
