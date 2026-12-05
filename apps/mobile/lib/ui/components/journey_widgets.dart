import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../skins.dart';
import '../tokens.dart';
import '../typography.dart';
import 'avatar.dart';
import 'buttons.dart';
import 'feedback.dart';
import 'ourney_icons.dart';
import 'pressable.dart';
import 'surfaces.dart';

/// Text color on a pastel sticker fill. Pastels are identical in light and
/// dark (V2 `typePastel`), so the label stays a fixed near-black.
const Color _onPastel = Color(0xFF1A1A1A);

class _TypeSpec {
  const _TypeSpec(this.icon, this.pastel);
  final String icon;
  final Color pastel;
}

const Map<String, _TypeSpec> _types = {
  'weight': _TypeSpec('type-weight', UiTypePastel.weightLoss),
  'study': _TypeSpec('type-study', UiTypePastel.english),
  'trip': _TypeSpec('type-trip', UiTypePastel.trip),
  'couple': _TypeSpec('type-couple', UiTypePastel.couple),
  'workout': _TypeSpec('type-workout', UiTypePastel.workout),
  'custom': _TypeSpec('type-custom', UiTypePastel.custom),
};

/// Rounded sticker with the journey type icon on its pastel (`TypeBadge`).
///
/// [type] is one of `weight`, `study`, `trip`, `couple`, `workout`, `custom`
/// (unknown ids fall back to `custom`); use [idFor] to map a V2 label.
/// Decorative: the owning row carries the semantics.
class UiTypeBadge extends StatelessWidget {
  const UiTypeBadge({required this.type, this.size = 40, super.key});

  final String type;
  final double size;

  /// The six type ids.
  static const List<String> ids = [
    'weight',
    'study',
    'trip',
    'couple',
    'workout',
    'custom',
  ];

  /// Maps a V2 journey type label (Giảm cân, Tiếng Anh, Chuyến đi, Cặp đôi,
  /// Tập luyện, Tự đặt) to its id; anything else maps to `custom`.
  static String idFor(String label) => switch (label.trim()) {
    'Giảm cân' => 'weight',
    'Tiếng Anh' => 'study',
    'Chuyến đi' => 'trip',
    'Cặp đôi' => 'couple',
    'Tập luyện' => 'workout',
    _ => 'custom',
  };

  /// Pastel fill of type [id].
  static Color pastelFor(String id) => (_types[id] ?? _types['custom']!).pastel;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final spec = _types[type] ?? _types['custom']!;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: spec.pastel,
          borderRadius: BorderRadius.circular(size * 0.3),
          border: ui.stickerBorder(),
        ),
        child: OurneyIcon(
          name: spec.icon,
          size: (size * 0.6).roundToDouble(),
          active: true,
          inkColor: _onPastel,
          dieCut: const Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}

/// State of a [UiStreakHero] (V2 `hero-default|done|milestone|group`).
enum UiStreakHeroState { normal, done, milestone, group }

/// V2 Hub hero: big streak number with the flame (trophy at a milestone) on a
/// pastel sticker card with a hard shadow. Tappable when [onTap] is set.
class UiStreakHero extends StatelessWidget {
  const UiStreakHero({
    required this.streak,
    required this.title,
    required this.semanticLabel,
    this.subtitle,
    this.onTap,
    this.state = UiStreakHeroState.normal,
    this.loading = false,
    super.key,
  });

  final int streak;
  final String title;

  /// Localized spoken label (streak and title).
  final String semanticLabel;
  final String? subtitle;
  final VoidCallback? onTap;
  final UiStreakHeroState state;
  final bool loading;

  Color get _fill => switch (state) {
    UiStreakHeroState.normal => UiTypePastel.english,
    UiStreakHeroState.done => UiTypePastel.workout,
    UiStreakHeroState.milestone => UiTypePastel.trip,
    UiStreakHeroState.group => UiTypePastel.weightLoss,
  };

  @override
  Widget build(BuildContext context) {
    // U15: at large text, or on a narrow card (320dp), the key message (how
    // many are left today) must not be cropped: stack the number above the
    // full title instead of squeezing it beside the number.
    final bigText = MediaQuery.textScalerOf(context).scale(10) > 13;
    return LayoutBuilder(
      builder: (context, box) =>
          _build(context, large: bigText || box.maxWidth < 300),
    );
  }

  Widget _build(BuildContext context, {required bool large}) {
    final label = semanticLabel;
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (subtitle != null) ...[
          Text(
            subtitle!,
            key: const ValueKey('streak-hero-subtitle'),
            maxLines: large ? null : 2,
            overflow: large ? TextOverflow.visible : TextOverflow.ellipsis,
            style: UiText.body(
              size: 14,
              weight: FontWeight.w600,
              height: 1.4,
              color: _onPastel,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          title,
          key: const ValueKey('streak-hero-title'),
          maxLines: large ? null : 3,
          overflow: large ? TextOverflow.visible : TextOverflow.ellipsis,
          style: UiText.heading(
            font: 'Space Grotesk',
            size: 20,
            weight: 700,
            height: 1.3,
            color: _onPastel,
          ),
        ),
      ],
    );
    final number = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: large ? Alignment.centerLeft : Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            OurneyIcon(
              name: state == UiStreakHeroState.milestone ? 'trophy' : 'flame',
              size: 44,
              active: true,
              inkColor: _onPastel,
            ),
            const SizedBox(width: 6),
            Text(
              loading ? '—' : '$streak',
              maxLines: 1,
              style: UiText.heading(
                font: 'Space Grotesk',
                size: 80,
                weight: 700,
                height: 1.1,
                tracking: -0.04,
                color: _onPastel,
              ),
            ),
          ],
        ),
      ),
    );
    final content = ExcludeSemantics(
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                texts,
                const SizedBox(height: UiSpace.sm),
                number,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: texts),
                const SizedBox(width: UiSpace.md),
                Flexible(child: number),
              ],
            ),
    );
    final card = UiCard(
      color: _fill,
      padding: const EdgeInsets.all(UiSpace.xl),
      onPressed: onTap,
      semanticLabel: label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 96),
        child: content,
      ),
    );
    if (onTap != null) return card;
    return Semantics(container: true, label: label, child: card);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, this.icon});

  final String label;
  final String? icon;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: ui.fill,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: ui.outline, width: UiBorder.thin),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            OurneyIcon(name: icon!, size: 16),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiText.body(
                size: 12,
                weight: FontWeight.w700,
                height: 1.35,
                color: ui.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.members});

  final List<String> members;

  static const double _size = 28;
  static const double _step = 20;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final shown = members.take(3).toList();
    final extra = members.length - shown.length;
    final count = shown.length + (extra > 0 ? 1 : 0);
    if (count == 0) return const SizedBox.shrink();
    return SizedBox(
      width: _size + (count - 1) * _step,
      height: _size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * _step,
              child: UiAvatar(
                name: shown[i],
                colorIndex: UiAvatar.indexFor(shown[i]),
                size: _size,
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * _step,
              child: Container(
                width: _size,
                height: _size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ui.fill,
                  shape: BoxShape.circle,
                  border: Border.all(color: ui.surface, width: 2),
                ),
                child: Text(
                  '+$extra',
                  maxLines: 1,
                  style: UiText.body(
                    size: 11,
                    weight: FontWeight.w700,
                    height: 1.2,
                    color: ui.ink,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// V2 journey card: type badge, title, `Ngày N/M` and streak chips, progress
/// bar, member avatars and a 48dp snap button until today is done.
///
/// The card is a sticker (2dp outline, 4dp hard shadow, sticker press); the
/// snap button is a sibling control so it keeps its own semantics.
class UiJourneyCard extends StatelessWidget {
  const UiJourneyCard({
    required this.title,
    required this.type,
    required this.day,
    required this.totalDays,
    required this.streak,
    this.todayDone = false,
    this.subtitle,
    this.members = const [],
    this.onTap,
    this.onSnap,
    required this.snapLabel,
    this.dayLabel,
    this.streakLabel,
    this.showStreak = true,
    super.key,
  });

  final String title;

  /// A type id (`weight`...`custom`), see [UiTypeBadge].
  final String type;
  final int day;
  final int totalDays;
  final int streak;
  final bool todayDone;
  final String? subtitle;

  /// Member display names. Three avatars show, then `+N`.
  final List<String> members;
  final VoidCallback? onTap;
  final VoidCallback? onSnap;

  /// Semantics label of the snap button.
  final String snapLabel;

  /// Localized `Day N/M` text and `N-day streak` spoken label.
  final String? dayLabel;
  final String? streakLabel;
  final bool showStreak;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final dayText = dayLabel ?? '$day/$totalDays';
    final progress = totalDays <= 0 ? 0.0 : (day / totalDays).clamp(0.0, 1.0);
    final label =
        '$title, $dayText${showStreak ? ', ${streakLabel ?? '$streak'}' : ''}'
        '${subtitle == null ? '' : ', $subtitle'}';
    final showSnap = !todayDone;
    final body = ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UiTypeBadge(type: type, size: 44),
              const SizedBox(width: UiSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.body(
                        size: 16,
                        weight: FontWeight.w700,
                        height: 1.35,
                        color: ui.ink,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.body(
                          size: 13,
                          height: 1.4,
                          color: ui.inkMuted,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Chip(label: dayText),
                        if (showStreak) _Chip(label: '$streak', icon: 'flame'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: UiSpace.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: UiProgressBar(
              value: progress,
              color: UiTypeBadge.pastelFor(type),
            ),
          ),
          if (members.isNotEmpty || showSnap || todayDone) ...[
            const SizedBox(height: UiSpace.md),
            Padding(
              padding: EdgeInsets.only(right: showSnap ? 56 : 0),
              child: SizedBox(
                height: 28,
                child: Row(
                  children: [
                    _AvatarStack(members: members),
                    const Spacer(),
                    if (todayDone)
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ui.successSoft,
                          shape: BoxShape.circle,
                          border: ui.stickerBorder(UiBorder.thin),
                        ),
                        child: const OurneyIcon(name: 'check', size: 16),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
    final card = UiCard(
      padding: const EdgeInsets.all(14),
      onPressed: onTap,
      semanticLabel: label,
      child: body,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        onTap != null
            ? card
            : Semantics(container: true, label: label, child: card),
        if (showSnap)
          Positioned(
            right: 8,
            bottom: 8,
            child: UiPressable(
              onPressed: onSnap,
              semanticLabel: snapLabel,
              excludeChildSemantics: true,
              centerChild: true,
              shadowOffset: UiShadow.tiny,
              child: Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ui.brand,
                  shape: BoxShape.circle,
                  border: ui.stickerBorder(),
                ),
                child: OurneyIcon(
                  name: 'camera',
                  size: 24,
                  color: ui.onBrand,
                  inkColor: ui.onBrand,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact hub row of a running journey (V2 hub list, 2026-11-29): a 56dp
/// thumbnail (latest photo with the type sticker on its corner, or the type
/// badge alone), title, one [subtitle] line (type and day), small [meta]
/// items (streak, privacy, start date) and an optional day progress bar.
///
/// Until today is done a 48dp snap button sits on the right as a sibling
/// control with its own semantics; once done a check sticker takes its place.
class UiJourneyListRow extends StatelessWidget {
  const UiJourneyListRow({
    required this.title,
    required this.type,
    required this.subtitle,
    required this.semanticLabel,
    required this.snapLabel,
    this.photo,
    this.meta = const [],
    this.progress,
    this.todayDone = false,
    this.onTap,
    this.onSnap,
    super.key,
  });

  final String title;

  /// A type id (`weight`...`custom`), see [UiTypeBadge].
  final String type;
  final String subtitle;

  /// Full spoken label of the row (title, subtitle, meta and today status).
  final String semanticLabel;

  /// Semantics label of the snap button.
  final String snapLabel;

  /// Latest photo, cropped to the square thumbnail. Null shows the badge.
  final Widget? photo;

  /// Small inline items under the subtitle; they wrap at large text sizes.
  final List<Widget> meta;

  /// Day progress `0..1`; null hides the bar (open-ended journeys).
  final double? progress;
  final bool todayDone;
  final VoidCallback? onTap;
  final VoidCallback? onSnap;

  static const double _thumb = 56;
  static const double _metaRunSpacing = 2;
  static const double _trailing = UiSize.tap;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final showSnap = !todayDone;
    final thumb = photo == null
        ? UiTypeBadge(type: type, size: _thumb)
        : SizedBox.square(
            dimension: _thumb,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Container(
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(UiRadius.thumb + 2),
                      border: ui.stickerBorder(UiBorder.thin),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(UiRadius.thumb + 2),
                      child: photo,
                    ),
                  ),
                ),
                Positioned(
                  right: -UiSpace.xs,
                  bottom: -UiSpace.xs,
                  child: UiTypeBadge(type: type, size: 24),
                ),
              ],
            ),
          );
    final body = ExcludeSemantics(
      child: Row(
        children: [
          thumb,
          const SizedBox(width: UiSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.body(
                    size: 16,
                    weight: FontWeight.w700,
                    height: 1.35,
                    color: ui.ink,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.body(
                    size: 13,
                    weight: FontWeight.w500,
                    height: 1.4,
                    color: ui.inkMuted,
                  ),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: UiSpace.xs),
                  Wrap(
                    spacing: UiSpace.sm,
                    runSpacing: _metaRunSpacing,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: meta,
                  ),
                ],
                if (progress case final p?) ...[
                  const SizedBox(height: UiSpace.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(UiRadius.capsule),
                    child: UiProgressBar(
                      value: p.clamp(0.0, 1.0),
                      color: UiTypeBadge.pastelFor(type),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: UiSpace.sm),
          SizedBox(
            width: _trailing,
            child: todayDone
                ? Center(
                    child: Container(
                      key: const ValueKey('journey-list-row-done'),
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ui.successSoft,
                        shape: BoxShape.circle,
                        border: ui.stickerBorder(UiBorder.thin),
                      ),
                      child: const OurneyIcon(name: 'check', size: 18),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
    final card = UiCard(
      padding: const EdgeInsets.all(UiSpace.md),
      onPressed: onTap,
      semanticLabel: semanticLabel,
      child: body,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        onTap != null
            ? card
            : Semantics(container: true, label: semanticLabel, child: card),
        if (showSnap)
          Positioned(
            right: UiSpace.md,
            top: 0,
            bottom: 0,
            child: Center(
              child: UiPressable(
                key: const ValueKey('journey-list-row-snap'),
                onPressed: onSnap,
                semanticLabel: snapLabel,
                excludeChildSemantics: true,
                centerChild: true,
                shadowOffset: UiShadow.tiny,
                child: Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ui.brand,
                    shape: BoxShape.circle,
                    border: ui.stickerBorder(),
                  ),
                  child: OurneyIcon(
                    name: 'camera',
                    size: 24,
                    color: ui.onBrand,
                    inkColor: ui.onBrand,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One past day in a [UiJourneyStripRow]. A null [image] shows a dashed cell.
class UiStripCell {
  const UiStripCell({required this.weekday, this.image});

  final String weekday;
  final Widget? image;
}

/// Today's photo or its snap action in a [UiJourneyStripRow].
class UiStripToday {
  const UiStripToday.pending({
    required VoidCallback this.onSnap,
    required String this.label,
  }) : image = null;

  const UiStripToday.done({required Widget this.image})
    : onSnap = null,
      label = null;

  final Widget? image;
  final VoidCallback? onSnap;
  final String? label;
}

/// Hub sticker row with recent photos and a separate snap button for today.
/// Past days arrive oldest first. Narrow rows show the most recent days.
class UiJourneyStripRow extends StatelessWidget {
  const UiJourneyStripRow({
    required this.badge,
    required this.title,
    required this.meta,
    required this.past,
    required this.today,
    required this.todayLabel,
    required this.semanticLabel,
    this.leading,
    this.startDateLabel,
    this.streak,
    this.emptyHint,
    this.loading = false,
    this.onTap,
    super.key,
  });

  /// A journey type id (see [UiTypeBadge]).
  final String badge;
  final Widget? leading;
  final String? startDateLabel;
  final String title;
  final String meta;
  final int? streak;
  final List<UiStripCell> past;
  final UiStripToday today;
  final String todayLabel;
  final String semanticLabel;
  final String? emptyHint;
  final bool loading;
  final VoidCallback? onTap;

  static const double _padding = 14;
  static const double _cardInset = _padding + UiBorder.standard;
  static const double _pastSize = 38;
  static const double _todaySize = UiSize.button;
  static const double _pastGap = 6;
  static const double _todayGap = 8;
  static const double _labelSize = 10.5;
  static const double _labelHeight = 1.2;
  static const double _labelGap = 2;
  static const _pastRadius = BorderRadius.all(Radius.circular(9));
  static const _todayRadius = BorderRadius.all(Radius.circular(12));

  /// Visible past-day slots for a row with the given outer [width].
  static int pastCapacityForWidth(double width) =>
      _pastCapacity(width - 2 * _cardInset);

  static int _pastCapacity(double innerWidth) =>
      ((innerWidth - _todaySize - _todayGap + _pastGap) ~/
              (_pastSize + _pastGap))
          .clamp(3, 6);

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final scaler = MediaQuery.textScalerOf(context);
    final textScale = scaler.scale(_labelSize) / _labelSize;
    final labelExtent = textScale <= 1.6
        ? (scaler.scale(_labelSize) * _labelHeight).ceilToDouble()
        : 0.0;
    final todayImage = today.image;
    final showStreak = (streak ?? 0) > 0;
    final card = UiCard(
      padding: const EdgeInsets.all(_padding),
      onPressed: onTap,
      semanticLabel: semanticLabel,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                leading ?? UiTypeBadge(type: badge, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.body(
                          size: 16,
                          weight: FontWeight.w700,
                          height: 1.35,
                          color: ui.ink,
                        ),
                      ),
                      if (startDateLabel != null)
                        Text(
                          startDateLabel!,
                          style: UiText.body(
                            size: 13,
                            weight: FontWeight.w600,
                            height: 1.35,
                            color: ui.ink,
                          ),
                        ),
                      Text(
                        meta,
                        maxLines: textScale >= 1.3 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.body(
                          size: 13,
                          weight: FontWeight.w500,
                          height: 1.35,
                          color: ui.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (showStreak) ...[
                  const SizedBox(width: UiSpace.sm),
                  const OurneyIcon(name: 'flame', size: 14),
                  const SizedBox(width: UiSpace.xs),
                  Text(
                    '$streak',
                    style: UiText.body(
                      size: 13,
                      weight: FontWeight.w700,
                      height: 1.35,
                      color: ui.ink,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final count = _pastCapacity(box.maxWidth);
                final visible = loading
                    ? List.filled(count, const UiStripCell(weekday: ''))
                    : past.skip(math.max(0, past.length - count)).toList();
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (visible.isEmpty && emptyHint != null)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            bottom: labelExtent > 0
                                ? labelExtent + _labelGap
                                : 0,
                          ),
                          child: SizedBox(
                            height: _todaySize,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                emptyHint!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.body(
                                  size: 12,
                                  height: 1.35,
                                  color: ui.inkMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    for (var i = 0; i < visible.length; i++) ...[
                      if (i != 0) const SizedBox(width: _pastGap),
                      _labeledCell(
                        width: _pastSize,
                        label: visible[i].weekday,
                        labelExtent: labelExtent,
                        labelColor: ui.inkMuted,
                        child: _pastCell(ui, visible[i].image),
                      ),
                    ],
                    const SizedBox(width: _todayGap),
                    _labeledCell(
                      width: _todaySize,
                      label: todayLabel,
                      labelExtent: labelExtent,
                      labelColor: ui.ink,
                      bold: true,
                      child: todayImage == null
                          ? const SizedBox.square(dimension: _todaySize)
                          : _doneCell(ui, todayImage),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );

    // The snap target overlays the reserved cell so it is a sibling of the
    // tappable card in the semantics tree and owns its pointer events.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        onTap == null
            ? Semantics(container: true, label: semanticLabel, child: card)
            : card,
        if (todayImage == null)
          Positioned(
            right: _cardInset,
            bottom:
                _cardInset + (labelExtent > 0 ? labelExtent + _labelGap : 0),
            child: UiPressable(
              key: const ValueKey('journey-strip-row-snap'),
              onPressed: today.onSnap,
              semanticLabel: today.label,
              excludeChildSemantics: true,
              minSize: const Size.square(_todaySize),
              borderRadius: _todayRadius,
              shadowOffset: UiShadow.small,
              pressOffset: UiShadow.large,
              child: Container(
                width: _todaySize,
                height: _todaySize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ui.brand,
                  borderRadius: _todayRadius,
                  border: ui.stickerBorder(),
                ),
                child: OurneyIcon(
                  name: 'camera',
                  size: 24,
                  color: ui.onBrand,
                  inkColor: ui.onBrand,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _labeledCell({
    required double width,
    required String label,
    required double labelExtent,
    required Color labelColor,
    required Widget child,
    bool bold = false,
  }) {
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          if (labelExtent > 0) ...[
            const SizedBox(height: _labelGap),
            SizedBox(
              height: labelExtent,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: UiText.body(
                    size: _labelSize,
                    weight: bold ? FontWeight.w700 : FontWeight.w500,
                    height: _labelHeight,
                    color: labelColor,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pastCell(OurneyUi ui, Widget? image) {
    return SizedBox.square(
      dimension: _pastSize,
      child: loading
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: ui.fill,
                borderRadius: _pastRadius,
              ),
            )
          : image == null
          ? CustomPaint(
              painter: _StripDash(ui.inkMuted.withValues(alpha: 0.55)),
            )
          : _photo(ui, image, _pastRadius, UiBorder.thin),
    );
  }

  Widget _doneCell(OurneyUi ui, Widget image) {
    return SizedBox.square(
      key: const ValueKey('journey-strip-row-done'),
      dimension: _todaySize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _photo(ui, image, _todayRadius, UiBorder.standard),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ui.successSoft,
                shape: BoxShape.circle,
                border: ui.stickerBorder(UiBorder.thin),
              ),
              child: const OurneyIcon(name: 'check', size: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photo(
    OurneyUi ui,
    Widget image,
    BorderRadius radius,
    double outline,
  ) {
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: ui.stickerBorder(outline),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: IgnorePointer(child: image),
      ),
    );
  }
}

class _StripDash extends CustomPainter {
  const _StripDash(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = UiBorder.thin;
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    final path = Path()..addRRect(UiJourneyStripRow._pastRadius.toRRect(rect));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    for (final line in path.computeMetrics()) {
      for (var start = 0.0; start < line.length; start += 7) {
        canvas.drawPath(
          line.extractPath(start, math.min(start + 4, line.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_StripDash oldDelegate) => oldDelegate.color != color;
}

/// Kind of a [UiStateCard].
enum UiStateCardKind { empty, offline, error, loading }

/// V2 Hub state card (`HubStateCard` / `HubSkeleton`): sticker icon, title,
/// optional body and action. [UiStateCardKind.loading] shows skeleton blocks
/// and uses [title] only as its semantics label.
class UiStateCard extends StatelessWidget {
  const UiStateCard({
    required this.kind,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final UiStateCardKind kind;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  String get _icon => switch (kind) {
    UiStateCardKind.empty => 'plus',
    UiStateCardKind.offline => 'cloud-off',
    UiStateCardKind.error => 'warning',
    UiStateCardKind.loading => 'clock',
  };

  Color get _pastel => switch (kind) {
    UiStateCardKind.empty => UiTypePastel.weightLoss,
    UiStateCardKind.offline => UiTypePastel.custom,
    UiStateCardKind.error => UiTypePastel.trip,
    UiStateCardKind.loading => UiTypePastel.english,
  };

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    if (kind == UiStateCardKind.loading) {
      return Semantics(
        container: true,
        label: title,
        child: const ExcludeSemantics(
          child: UiCard(
            padding: EdgeInsets.all(UiSpace.lg),
            child: Row(
              children: [
                UiSkeleton(width: 56, height: 56, radius: 16),
                SizedBox(width: UiSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      UiSkeleton(height: 16),
                      SizedBox(height: 8),
                      UiSkeleton(width: 120, height: 12),
                      SizedBox(height: 8),
                      UiSkeleton(width: 80, height: 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return UiCard(
      padding: const EdgeInsets.all(UiSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _pastel,
              borderRadius: BorderRadius.circular(UiRadius.menu),
              border: ui.stickerBorder(),
            ),
            child: OurneyIcon(name: _icon, size: 40, active: true),
          ),
          const SizedBox(height: UiSpace.lg),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: UiText.h2(size: 20, color: ui.ink),
            ),
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: UiText.muted(size: 14, color: ui.inkMuted),
            ),
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: UiSpace.lg),
            UiButton(label: actionLabel!, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}
