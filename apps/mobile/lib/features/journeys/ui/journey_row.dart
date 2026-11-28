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

/// One journey row on the hub. Running journeys are a compact
/// [UiJourneyListRow] (hub list redesign 2026-11-29): latest photo or type
/// badge, title, type and day, streak, privacy and, when another journey
/// shares the title, the start date; a snap button until today is done.
/// Ended and archived ones keep the V1.0 `.journey-row`: 66dp thumbnail,
/// title, style dot + name, then today status and visibility.
class JourneyRow extends ConsumerWidget {
  const JourneyRow({
    required this.journey,
    this.showStartDate = false,
    super.key,
  });

  final Journey journey;

  /// Adds "Since 12/10" so two journeys with one title can be told apart.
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
      final meta = UiText.body(
        size: 12,
        weight: FontWeight.w600,
        height: 1.35,
        color: ui.inkMuted,
      );
      final typeId = journeyTypeId(journey);
      final typeLabel = journeyTypeLabel(l10n, typeId);
      final total = progress?.totalDays;
      final since = showStartDate
          ? l10n.journeys_listSince(
              DateFormat.Md(Localizations.localeOf(context).toLanguageTag())
                  .format(
                    DateTime(
                      journey.startDate.year,
                      journey.startDate.month,
                      journey.startDate.day,
                    ),
                  ),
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
      return Padding(
        padding: const EdgeInsets.only(bottom: UiSpace.md),
        child: UiJourneyListRow(
          key: ValueKey('journey-card-${journey.id}'),
          title: journey.title,
          type: typeId,
          subtitle: subtitle,
          semanticLabel: [
            journey.title,
            subtitle,
            if (streak != null) l10n.journeys_cardStreak(streak),
            privacy.label(l10n),
            ?since,
            ?statusText,
          ].join(', '),
          snapLabel: [
            l10n.journeys_snapTodayFor(journey.title),
            ?since,
          ].join(', '),
          photo: latest == null
              ? null
              : JourneyPhoto(
                  checkIn: latest,
                  cacheWidth: 200,
                  fallback: ColoredBox(
                    color: UiTypeBadge.pastelFor(typeId),
                    child: Center(
                      child: OurneyIcon(name: 'type-$typeId', size: 28),
                    ),
                  ),
                ),
          meta: [
            if (streak != null)
              _Meta(
                key: ValueKey('journey-streak-${journey.id}'),
                icon: 'flame',
                text: '$streak',
                style: meta.copyWith(color: ui.ink),
              ),
            privacy,
            if (since != null)
              _Meta(
                key: ValueKey('journey-since-${journey.id}'),
                icon: 'calendar',
                text: since,
                style: meta,
                flat: true,
              ),
          ],
          progress: progress == null || total == null
              ? null
              : progress.dayNumber / total,
          todayDone: done,
          onTap: open,
          onSnap: () {
            unawaited(
              ref.read(activeJourneyIdProvider.notifier).select(journey.id),
            );
            unawaited(checkInNow(context, ref, journey.id));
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
    this.flat = false,
    super.key,
  });

  final String icon;
  final String text;
  final TextStyle style;

  /// One-colour glyph in the text colour, for quiet details.
  final bool flat;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OurneyIcon(
          name: icon,
          size: 14,
          flat: flat,
          color: flat ? style.color : null,
        ),
        const SizedBox(width: 3),
        Text(text, style: style),
      ],
    );
  }
}
