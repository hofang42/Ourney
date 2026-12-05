import 'dart:async';
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../shared/journey_style_name.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../domain/journey_progress.dart';
import '../domain/journey_time.dart';
import '../journeys_paths.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_actions.dart';
import 'journey_photo.dart';
import 'journey_row.dart' show journeyTypeId;
import 'journey_style.dart';

/// The hub's hero (V1.0 `.hub-today-card`): the next journey still waiting
/// for today's photo, drawn in its own style. Square, outlined, editorial.
class TodayCard extends ConsumerWidget {
  const TodayCard({required this.progress, super.key});

  final JourneyProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = JourneysL10n.of(context);
    final journey = progress.journey;
    final style = styleOfJourney(journey);
    final pal = JourneyPalette.of(context, style);
    final latest = latestCheckIn(progress);
    final status = journeyDeadlineText(
      l10n,
      progress,
      ref.watch(journeysNowProvider),
    );

    TextStyle label(double size, {double opacity = 1}) => UiText.body(
      size: size,
      weight: FontWeight.w700,
      height: 1.3,
      tracking: 0.08,
      color: pal.inkAt(opacity),
    );

    return AnimatedContainer(
      key: ValueKey('journeys-today-${journey.id}'),
      duration: UiMotion.of(context, UiMotion.theme),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.paper,
        border: Border.all(color: pal.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(l10n.journeys_todayLabel.toUpperCase(), style: label(10)),
              const Spacer(),
              Flexible(
                child: Text(
                  journeyStyleName(context, style).toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: label(10, opacity: 0.72),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Container(
            height: 148,
            decoration: BoxDecoration(
              color: UiCamera.bg,
              border: Border.all(color: pal.outline),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (latest != null)
                  JourneyPhoto(checkIn: latest, thumbnail: false)
                else
                  ColoredBox(
                    color: pal.accent.withValues(alpha: 0.32),
                    child: Center(
                      child: UiTypeBadge(
                        type: journeyTypeId(journey),
                        size: 56,
                      ),
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.45, 1],
                      colors: [
                        Colors.transparent,
                        UiCamera.bg.withValues(alpha: 0.8),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          journey.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.display(
                            size: 20,
                            height: 1.25,
                            color: UiCamera.onPhoto,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        journeyDayShort(l10n, progress),
                        style: UiText.body(
                          size: 12,
                          weight: FontWeight.w700,
                          height: 1.3,
                          color: UiCamera.onPhoto,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            constraints: const BoxConstraints(minHeight: 42),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: pal.inkAt(0.28))),
            ),
            child: Row(
              children: [
                if (progress.showStreak)
                  const OurneyIcon(name: 'flame', size: 17),
                const SizedBox(width: 5),
                Text(
                  progress.showStreak
                      ? '${progress.summary.current}'
                      : '${progress.checkInsByDate.length}',
                  style: UiText.body(
                    size: 12,
                    weight: FontWeight.w700,
                    height: 1.3,
                    color: pal.ink,
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    progress.showStreak
                        ? l10n.journeys_streakWord
                        : l10n.journeys_daysUnit,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.body(
                      size: 10,
                      weight: FontWeight.w600,
                      height: 1.3,
                      color: pal.inkAt(0.72),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const OurneyIcon(name: 'clock', size: 16),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.body(
                            size: 12,
                            weight: FontWeight.w600,
                            height: 1.3,
                            color: pal.inkAt(0.78),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          WeekStrip(progress: progress, pal: pal),
          UiButton(
            key: const ValueKey('journeys-snap-today'),
            label: l10n.journeys_snapToday,
            glyph: OurneyIcon(
              name: 'camera',
              size: 22,
              color: pal.onAccent,
              inkColor: pal.onAccent,
            ),
            accent: pal.accent,
            onAccent: pal.onAccent,
            onPressed: () {
              unawaited(
                ref.read(activeJourneyIdProvider.notifier).select(journey.id),
              );
              unawaited(checkInNow(context, ref, journey.id));
            },
          ),
        ],
      ),
    );
  }
}

/// The last seven days of a journey, oldest first, today last (V1.0
/// `.hero-week`): photo cells with a check badge, a dashed camera cell for
/// today, hairline cells for missed days and nothing before the start.
class WeekStrip extends StatelessWidget {
  const WeekStrip({required this.progress, required this.pal, super.key});

  final JourneyProgress progress;
  final JourneyPalette pal;

  String _status(JourneysL10n l10n, LocalDate date) {
    if (progress.checkInsByDate.containsKey(date)) {
      return l10n.journeys_weekViewPhoto;
    }
    if (date.isBefore(progress.memberStart)) {
      return l10n.journeys_weekBeforeJoin;
    }
    return date == progress.today
        ? l10n.journeys_notCheckedToday
        : l10n.journeys_noCheckIn;
  }

  void _openDay(BuildContext context, LocalDate date) {
    unawaited(context.push<void>(JourneysPaths.day(progress.journey.id, date)));
  }

  Future<void> _chooseDay(BuildContext context, List<LocalDate> dates) async {
    final date = await showUiSheet<LocalDate>(
      context: context,
      builder: (sheet) {
        final l10n = JourneysL10n.of(sheet);
        return Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.journeys_lastSevenDays,
                  style: Theme.of(sheet).textTheme.titleLarge,
                ),
              ),
              for (final date in dates)
                ListTile(
                  title: Text(
                    MaterialLocalizations.of(sheet)
                        .formatFullDate(displayDate(date)),
                  ),
                  subtitle: Text(_status(l10n, date)),
                  trailing: progress.checkInsByDate.containsKey(date)
                      ? const OurneyIcon(name: 'chevron-right', size: 20)
                      : null,
                  onTap: progress.checkInsByDate.containsKey(date)
                      ? () => Navigator.of(sheet).pop(date)
                      : null,
                ),
            ],
          ),
        );
      },
    );
    if (date != null && context.mounted) _openDay(context, date);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    final weekday = DateFormat.E(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final dates = [for (var i = 6; i >= 0; i--) progress.today.addDays(-i)];
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 11, 0, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 4.0;
          final compact =
              constraints.maxWidth <
              dates.length * UiSize.tap + (dates.length - 1) * gap;
          Widget day(LocalDate date) {
            final isToday = date == progress.today;
            final photo = progress.checkInsByDate[date];
            final cell = _DayCell(
              date: date,
              isToday: isToday,
              label: isToday
                  ? l10n.journeys_todayLabel
                  : weekday.format(displayDate(date)),
              checkIn: photo,
              beforeStart: date.isBefore(progress.memberStart),
              pal: pal,
            );
            if (compact) return cell;
            final label =
                '${MaterialLocalizations.of(context).formatFullDate(displayDate(date))}, ${_status(l10n, date)}';
            return photo == null
                ? Semantics(label: label, child: cell)
                : UiPressable(
                    semanticLabel: label,
                    excludeChildSemantics: true,
                    onPressed: () => _openDay(context, date),
                    child: cell,
                  );
          }

          final strip = Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final date in dates) ...[
                if (date != dates.first) const SizedBox(width: gap),
                Expanded(child: day(date)),
              ],
            ],
          );
          if (!compact) {
            return Semantics(
              label: l10n.journeys_lastSevenDays,
              container: true,
              explicitChildNodes: true,
              child: strip,
            );
          }
          return Tooltip(
            message: l10n.journeys_weekBrowse,
            excludeFromSemantics: true,
            child: UiPressable(
              key: const ValueKey('journeys-week-list'),
              semanticLabel: l10n.journeys_weekBrowse,
              excludeChildSemantics: true,
              onPressed: () => _chooseDay(context, dates),
              child: Row(
                children: [
                  Expanded(child: strip),
                  const SizedBox(width: UiSpace.xs),
                  OurneyIcon(name: 'chevron-right', size: 16, color: pal.ink),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.isToday,
    required this.label,
    required this.checkIn,
    required this.beforeStart,
    required this.pal,
  });

  final LocalDate date;
  final bool isToday;
  final String label;
  final CheckIn? checkIn;
  final bool beforeStart;
  final JourneyPalette pal;

  @override
  Widget build(BuildContext context) {
    final ink = pal.ink;
    final Widget cell;
    if (checkIn != null) {
      cell = Container(
        decoration: BoxDecoration(border: Border.all(color: pal.outline)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            JourneyPhoto(checkIn: checkIn!, cacheWidth: 120),
            Positioned(
              right: 1,
              bottom: 1,
              child: Container(
                width: 12,
                height: 12,
                color: ink,
                child: OurneyIcon(
                  name: 'check',
                  size: 10,
                  color: pal.paper,
                  inkColor: pal.paper,
                ),
              ),
            ),
          ],
        ),
      );
    } else if (isToday) {
      cell = CustomPaint(
        painter: _DashedBorderPainter(color: pal.outline),
        child: Center(
          child: OurneyIcon(name: 'camera', size: 16, inkColor: ink),
        ),
      );
    } else if (beforeStart) {
      cell = const SizedBox.shrink();
    } else {
      cell = DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: pal.inkAt(0.35))),
      );
    }
    return ExcludeSemantics(
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 20),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.35),
                  style: UiText.body(
                    size: 10,
                    weight: FontWeight.w700,
                    height: 1.3,
                    color: isToday ? ink : pal.inkAt(0.72),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          AspectRatio(aspectRatio: 1, child: cell),
          const SizedBox(height: 4),
          Text(
            '${date.day}',
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.35),
            style: UiText.body(
              size: 10,
              weight: FontWeight.w700,
              height: 1.3,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()..addRect(Offset.zero & size);
    for (final PathMetric m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 3), paint);
        d += 5;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}
