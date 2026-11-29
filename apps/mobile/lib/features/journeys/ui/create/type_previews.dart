import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../ui/ui.dart';
import '../../l10n/generated/journeys_localizations.dart';

/// Miniature journey home. The enclosing type tile supplies its skin.
class CreateTypePreview extends StatelessWidget {
  const CreateTypePreview({required this.typeId, super.key});

  final String typeId;

  @override
  Widget build(BuildContext context) {
    final preview = switch (typeId) {
      'weight' => const _WeightPreview(),
      'study' => const _StudyPreview(),
      'workout' => const _WorkoutPreview(),
      'trip' => const _TripPreview(),
      'couple' => const _CouplePreview(),
      _ => const _CustomPreview(),
    };
    return ExcludeSemantics(
      key: ValueKey('type-preview-$typeId'),
      child: ColoredBox(
        color: context.ui.bg,
        child: SizedBox(
          height: 128,
          width: double.infinity,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 176),
              // The illustration's typography is part of its fixed-height
              // composition. The tile name and description scale separately.
              child: MediaQuery.withNoTextScaling(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: preview,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _number(BuildContext context, num value) =>
    NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
        .format(value);

class _PreviewText extends StatelessWidget {
  const _PreviewText(
    this.text, {
    this.size = 9,
    this.weight = FontWeight.w600,
    this.color,
  });

  final String text;
  final double size;
  final FontWeight weight;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: UiText.body(
      size: size,
      weight: weight,
      height: 1.3,
      color: color ?? context.ui.ink,
    ),
  );
}

class _SamplePhoto extends StatelessWidget {
  const _SamplePhoto(this.asset, {this.alignment = Alignment.center});

  final String asset;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/samples/$asset.webp',
    fit: BoxFit.cover,
    alignment: alignment,
    cacheWidth: 160,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => ColoredBox(
      color: Color.lerp(context.ui.surface, context.ui.accent, 0.32)!,
    ),
  );
}

class _WeightPreview extends StatelessWidget {
  const _WeightPreview();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _PreviewText(
                l10n.journeys_previewWeight(_number(context, 72.8)),
                size: 18,
                weight: FontWeight.w800,
              ),
            ),
            OurneyIcon(
              name: 'eye-off',
              size: 12,
              color: ui.inkMuted,
              flat: true,
            ),
          ],
        ),
        _PreviewText(
          l10n.journeys_previewWeightChange(_number(context, 1.2)),
          color: ui.inkMuted,
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 48,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: CustomPaint(
                  painter: _WeightCurvePainter(ui.accent, ui.inkMuted),
                ),
              ),
              const SizedBox(width: 6),
              for (final day in [1, 21]) ...[
                if (day == 21) const SizedBox(width: 4),
                SizedBox(
                  width: 32,
                  child: Column(
                    children: [
                      Expanded(
                        child: SizedBox(
                          width: double.infinity,
                          child: CustomPaint(painter: _SilhouettePainter(ui)),
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _PreviewText(
                          l10n.journeys_previewDay(_number(context, day)),
                          size: 7,
                          color: ui.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _WeightCurvePainter extends CustomPainter {
  const _WeightCurvePainter(this.accent, this.muted);

  final Color accent;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 4;
    final h = size.height;
    final path = Path()
      ..moveTo(2, h * 0.28)
      ..cubicTo(w * 0.37, h * 0.30, w * 0.64, h * 0.55, w + 2, h * 0.74);
    final points = [.32, .29, .39, .40, .52, .60, .56, .70, .67, .79];
    final dots = Paint()..color = muted.withValues(alpha: 0.62);
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(
        Offset(2 + w * i / (points.length - 1), h * points[i]),
        1.4,
        dots,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WeightCurvePainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.muted != muted;
}

class _SilhouettePainter extends CustomPainter {
  const _SilhouettePainter(this.ui);

  final OurneyUi ui;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.5),
      const Radius.circular(5),
    );
    canvas.drawRRect(frame, Paint()..color = ui.fill);
    final figure = Paint()..color = ui.inkMuted.withValues(alpha: 0.68);
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawCircle(Offset(size.width / 2, size.height * .4), 4, figure);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height * .97),
        width: size.width * .68,
        height: size.height * .62,
      ),
      figure,
    );
    canvas.restore();
    canvas.drawRRect(
      frame,
      Paint()
        ..color = ui.outline
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_SilhouettePainter oldDelegate) => oldDelegate.ui != ui;
}

class _StudyPreview extends StatelessWidget {
  const _StudyPreview();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final stones = [
          const Offset(10, 89),
          Offset(width * .28, 77),
          Offset(width * .17, 54),
          Offset(width * .40, 39),
          Offset(width * .65, 29),
          Offset(width - 18, 39),
        ];
        const completed = 4;
        final squad = [
          UiTypePastel.trip,
          UiTypePastel.custom,
          UiTypePastel.workout,
          UiTypePastel.weightLoss,
          ui.fill,
        ];
        return Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _StudyPathPainter(stones, ui.inkMuted)),
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: ui.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: ui.outline),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 47,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          for (var i = 0; i < squad.length; i++)
                            Positioned(
                              left: 9.0 * i,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: squad[i],
                                  shape: BoxShape.circle,
                                  border: Border.all(color: ui.outline),
                                ),
                                child: const SizedBox.square(dimension: 11),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    _PreviewText(
                      l10n.journeys_previewRatio(
                        _number(context, completed),
                        _number(context, squad.length),
                      ),
                      size: 10,
                      weight: FontWeight.w800,
                    ),
                  ],
                ),
              ),
            ),
            for (var i = 0; i < stones.length; i++)
              Positioned(
                left: stones[i].dx - (i == stones.length - 1 ? 11 : 9),
                top: stones[i].dy - (i == stones.length - 1 ? 11 : 9),
                child: Container(
                  width: i == stones.length - 1 ? 22 : 18,
                  height: i == stones.length - 1 ? 22 : 18,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i < completed ? ui.accent : ui.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: ui.outline),
                  ),
                  child: switch (i) {
                    < completed => OurneyIcon(
                      name: 'check',
                      size: 10,
                      color: ui.onAccent,
                      flat: true,
                    ),
                    5 => OurneyIcon(name: 'trophy', size: 14, color: ui.accent),
                    _ => null,
                  },
                ),
              ),
            Positioned(
              left: 0,
              bottom: 0,
              child: _PreviewText(
                l10n.journeys_previewDay(_number(context, 1)),
                size: 8,
                color: ui.inkMuted,
              ),
            ),
            Positioned(
              right: 0,
              top: 53,
              child: _PreviewText(
                l10n.journeys_previewDay(_number(context, 30)),
                size: 8,
                color: ui.inkMuted,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StudyPathPainter extends CustomPainter {
  const _StudyPathPainter(this.stones, this.color);

  final List<Offset> stones;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(stones.first.dx, stones.first.dy);
    for (var i = 1; i < stones.length; i++) {
      final from = stones[i - 1];
      final to = stones[i];
      final middleY = (from.dy + to.dy) / 2;
      path.cubicTo(from.dx, middleY, to.dx, middleY, to.dx, to.dy);
    }
    _drawDashes(canvas, path, color, dash: 2, gap: 4, stroke: 1.5);
  }

  @override
  bool shouldRepaint(_StudyPathPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.stones != stones;
}

void _drawDashes(
  Canvas canvas,
  Path path,
  Color color, {
  required double dash,
  required double gap,
  required double stroke,
}) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeCap = StrokeCap.round;
  for (final metric in path.computeMetrics()) {
    for (var start = 0.0; start < metric.length; start += dash + gap) {
      canvas.drawPath(
        metric.extractPath(start, math.min(start + dash, metric.length)),
        paint,
      );
    }
  }
}

class _WorkoutPreview extends StatelessWidget {
  const _WorkoutPreview();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              _PreviewText(
                l10n.journeys_previewWorkoutSessions(_number(context, 18)),
                size: 16,
                weight: FontWeight.w800,
              ),
              const SizedBox(width: 6),
              _PreviewText(
                l10n.journeys_hoursMinutes(
                  _number(context, 9),
                  _number(context, 40),
                ),
                size: 10,
                color: ui.inkMuted,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 27,
          child: CustomPaint(painter: _WorkoutBarsPainter(ui)),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 30,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _WorkoutPhoto(
                  const _SamplePhoto('workout_30/01'),
                  l10n.journeys_previewWorkoutDuration(_number(context, 45)),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _WorkoutPhoto(
                  // Crop to the shoes before fitting the photo to the tile.
                  const ClipRect(
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: 92,
                        height: 45,
                        child: _SamplePhoto(
                          'morning_run/01',
                          alignment: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                  l10n.journeys_previewWorkoutDuration(_number(context, 33)),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _WorkoutPhoto(
                  const _SamplePhoto(
                    'workout_30/01',
                    alignment: Alignment.bottomCenter,
                  ),
                  l10n.journeys_previewWorkoutDuration(_number(context, 52)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkoutPhoto extends StatelessWidget {
  const _WorkoutPhoto(this.photo, this.duration);

  final Widget photo;
  final String duration;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: ui.outline),
        borderRadius: BorderRadius.circular(5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          photo,
          Positioned(
            left: 1,
            right: 1,
            bottom: 1,
            child: Align(
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: ui.bg,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _PreviewText(
                      duration,
                      size: 7,
                      weight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkoutBarsPainter extends CustomPainter {
  const _WorkoutBarsPainter(this.ui);

  final OurneyUi ui;

  @override
  void paint(Canvas canvas, Size size) {
    const minutes = [20, 30, 24, 45, 0, 39, 60, 25, 32, 12, 54, 31, 40, 35];
    const weekGap = 8.0;
    final slot = (size.width - weekGap) / minutes.length;
    final width = math.min(slot - 2, 10.0);
    final fill = Paint()..color = ui.accent;
    final outline = Paint()
      ..color = ui.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    for (var i = 0; i < minutes.length; i++) {
      final left = i * slot + (i < 7 ? 0 : weekGap);
      final height = math.max(3.0, (size.height - 1) * minutes[i] / 60);
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(left + 0.5, size.height - height, width, height - 0.5),
        const Radius.circular(1.5),
      );
      fill.color = minutes[i] == 0 ? ui.fill : ui.accent;
      canvas.drawRRect(bar, fill);
      canvas.drawRRect(bar, outline);
    }
  }

  @override
  bool shouldRepaint(_WorkoutBarsPainter oldDelegate) => oldDelegate.ui != ui;
}

class _TripPreview extends StatelessWidget {
  const _TripPreview();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _TripThreadPainter(ui.accentText)),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: const Alignment(0, -.78),
                child: _Polaroid(
                  asset: 'travel_dalat/02',
                  caption: l10n.journeys_previewTripCaption(
                    _number(context, 1),
                    l10n.journeys_previewTripDalat,
                  ),
                  angle: -.07,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Align(
                alignment: const Alignment(0, .76),
                child: _Polaroid(
                  asset: 'couple_rituals/02',
                  caption: l10n.journeys_previewTripCaption(
                    _number(context, 2),
                    l10n.journeys_previewTripMarket,
                  ),
                  angle: .06,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _TripThreadPainter extends CustomPainter {
  const _TripThreadPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final path = Path()
      ..moveTo(x, 0)
      ..lineTo(x, size.height);
    _drawDashes(canvas, path, color, dash: 4, gap: 3, stroke: 1.5);
  }

  @override
  bool shouldRepaint(_TripThreadPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _Polaroid extends StatelessWidget {
  const _Polaroid({
    required this.asset,
    required this.caption,
    required this.angle,
  });

  final String asset;
  final String caption;
  final double angle;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Transform.rotate(
      angle: angle,
      child: SizedBox(
        width: double.infinity,
        height: 62,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Positioned.fill(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: ui.surface,
                  border: Border.all(color: ui.outline),
                  boxShadow: [
                    BoxShadow(
                      color: ui.hardShadowColor,
                      offset: const Offset(2, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _SamplePhoto(asset)),
                    const SizedBox(height: 1),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: _PreviewText(
                        caption,
                        size: 8,
                        weight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: -3,
              child: SizedBox(
                width: 28,
                height: 6,
                child: ColoredBox(color: ui.inkMuted.withValues(alpha: .55)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CouplePreview extends StatelessWidget {
  const _CouplePreview();

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _PreviewText(
              l10n.journeys_previewCoupleFirst,
              weight: FontWeight.w800,
            ),
            _PreviewText(
              l10n.journeys_previewCoupleSecond,
              weight: FontWeight.w800,
            ),
          ],
        ),
        const SizedBox(height: 3),
        Expanded(
          child: _CouplePair(
            first: 'couple_rituals/01',
            second: 'couple_rituals/02',
            day: l10n.journeys_previewDay(_number(context, 18)),
          ),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: _CouplePair(
            first: 'reading_10_pages/04',
            second: 'weight_loss/02',
            day: l10n.journeys_previewDay(_number(context, 17)),
          ),
        ),
      ],
    );
  }
}

class _CouplePair extends StatelessWidget {
  const _CouplePair({
    required this.first,
    required this.second,
    required this.day,
  });

  final String first;
  final String second;
  final String day;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    Widget frame(String asset) => Expanded(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: ui.outline),
        ),
        clipBehavior: Clip.antiAlias,
        child: _SamplePhoto(asset),
      ),
    );

    return Column(
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              frame(first),
              SizedBox(
                width: 24,
                child: Center(
                  child: OurneyIcon(name: 'heart', size: 12, color: ui.accent),
                ),
              ),
              frame(second),
            ],
          ),
        ),
        _PreviewText(day, size: 8, color: ui.inkMuted),
      ],
    );
  }
}

const _calendarDays = 30;
const _calendarGaps = {0, 5, 16};
const _calendarPhotos = {
  1: 'reading_10_pages/01',
  4: 'reading_10_pages/02',
  7: 'reading_10_pages/03',
  10: 'reading_10_pages/04',
  19: 'reading_10_pages/03',
};
const _calendarColumns = 7;
const _calendarGap = 3.0;

class _CustomPreview extends StatelessWidget {
  const _CustomPreview();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    final percent = NumberFormat.percentPattern(
      Localizations.localeOf(context).toString(),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _PreviewText(
                  l10n.journeys_previewCalendarDays(
                    _number(context, 24),
                    _number(context, _calendarDays),
                  ),
                  size: 16,
                  weight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 4),
            _PreviewText(percent.format(.96), color: ui.inkMuted),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final cell = math.min(
              13.5,
              (constraints.maxWidth - _calendarGap * (_calendarColumns - 1)) /
                  _calendarColumns,
            );
            final pitch = cell + _calendarGap;
            return SizedBox(
              height:
                  ((_calendarDays / _calendarColumns).ceil() * pitch) -
                  _calendarGap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(painter: _CalendarPainter(ui, cell)),
                  for (final photo in _calendarPhotos.entries)
                    Positioned(
                      left: (photo.key % _calendarColumns) * pitch + 1,
                      top: (photo.key ~/ _calendarColumns) * pitch + 1,
                      width: cell - 2,
                      height: cell - 2,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2.5),
                        child: _SamplePhoto(photo.value),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CalendarPainter extends CustomPainter {
  const _CalendarPainter(this.ui, this.cell);

  final OurneyUi ui;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = cell + _calendarGap;
    final fill = Paint()..color = ui.accent;
    final outline = Paint()..style = PaintingStyle.stroke;
    for (var day = 0; day < _calendarDays; day++) {
      final rect = Rect.fromLTWH(
        (day % _calendarColumns) * pitch + .5,
        (day ~/ _calendarColumns) * pitch + .5,
        cell - 1,
        cell - 1,
      );
      final tile = RRect.fromRectAndRadius(rect, const Radius.circular(3));
      if (_calendarGaps.contains(day)) {
        _drawDashes(
          canvas,
          Path()..addRRect(tile),
          ui.inkMuted,
          dash: 2,
          gap: 2.5,
          stroke: 0.8,
        );
        continue;
      }
      final future = day >= 27;
      if (!future) canvas.drawRRect(tile, fill);
      outline.color = future ? ui.divider : ui.outline;
      canvas.drawRRect(tile, outline);
    }
  }

  @override
  bool shouldRepaint(_CalendarPainter oldDelegate) =>
      oldDelegate.ui != ui || oldDelegate.cell != cell;
}
