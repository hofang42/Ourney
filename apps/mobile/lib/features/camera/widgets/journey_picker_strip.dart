import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../ui/ui.dart';
import '../../journeys/domain/journey_progress.dart';
import '../../journeys/ui/journey_row.dart' show journeyTypeId;
import '../l10n/generated/camera_localizations.dart';

/// Width of one journey slot in the strip (also its tap target).
const double kJourneyStripSlot = 64;

/// From this many journeys the strip ends with an "All" tile that opens the
/// searchable sheet; below it every journey is one swipe away.
const int kJourneyStripSearchFrom = 6;

const double _tile = 40;
const double _ring = 48;
const double _labelSize = 12;
const double _labelHeight = 1.3;

/// Strip order: pinned journeys first, then the rest, each group in its
/// list order. Order never depends on today's check-ins, so a tile does not
/// jump away after the user checks in.
List<Journey> journeyStripOrder(
  List<Journey> all, {
  Set<String> pinnedIds = const {},
}) => [
  for (final j in all)
    if (pinnedIds.contains(j.id)) j,
  for (final j in all)
    if (!pinnedIds.contains(j.id)) j,
];

/// Height of the strip (tile, gap, title and optional day line) at the current text scale;
/// the camera's controls row takes at least this much.
double journeyStripHeight(
  BuildContext context, {
  List<Journey> journeys = const [],
}) {
  final names = journeys.map((j) => _titlePrefix(j.title)).toList();
  final lines = names.toSet().length < names.length ? 2 : 1;
  final label =
      MediaQuery.textScalerOf(context).scale(_labelSize) * _labelHeight;
  return _ring + 2 + lines * label.ceilToDouble() + 2;
}

String _normalizedTitle(String title) =>
    title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

// Six normalized characters approximate the visible title in a 64dp slot.
// Use the same key for height and detail labels so neither can clip the other.
String _titlePrefix(String title) =>
    String.fromCharCodes(_normalizedTitle(title).runes.take(6));

/// The camera's journey picker (redesign 2026-11-29, replaces the image-only
/// disc strip): one rounded-square sticker per journey with a one-line name
/// under it, a ring in the journey accent on the selected one and a small
/// check when that journey is already checked in today. Journeys with
/// matching title prefixes also show their day ("Ngày 7"), so they can be told apart.
///
/// Every journey is in the strip; it scrolls sideways when they do not fit
/// and keeps the selected one in view. From [kJourneyStripSearchFrom]
/// journeys an "All" tile at the end opens the searchable sheet.
class JourneyPickerStrip extends StatefulWidget {
  const JourneyPickerStrip({
    required this.journeys,
    required this.selectedId,
    required this.onSelect,
    required this.onOpenAll,
    required this.now,
    this.accent,
    this.pinnedIds = const {},
    this.shotTodayIds = const {},
    super.key,
  });

  /// Journeys in strip order (see [journeyStripOrder]).
  final List<Journey> journeys;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onOpenAll;

  /// Instant used for each journey's "day N".
  final DateTime now;

  /// Ring colour of the selected tile (the selected journey's accent).
  final Color? accent;
  final Set<String> pinnedIds;

  /// Journeys already checked in today.
  final Set<String> shotTodayIds;

  @override
  State<JourneyPickerStrip> createState() => _JourneyPickerStripState();
}

class _JourneyPickerStripState extends State<JourneyPickerStrip> {
  final _scroll = ScrollController();
  double? _viewportWidth;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(animate: false),
    );
  }

  @override
  void didUpdateWidget(covariant JourneyPickerStrip old) {
    super.didUpdateWidget(old);
    if (old.selectedId != widget.selectedId ||
        old.journeys.map((j) => j.id).join('|') !=
            widget.journeys.map((j) => j.id).join('|')) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Centres the selected tile when the strip scrolls. Only this strip's own
  /// controller moves: `Scrollable.ensureVisible` would also scroll a page
  /// view the camera sits in.
  void _reveal({bool animate = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final index = widget.journeys.indexWhere((j) => j.id == widget.selectedId);
    if (index < 0) return;
    final position = _scroll.position;
    final target =
        (index * kJourneyStripSlot +
                kJourneyStripSlot / 2 -
                position.viewportDimension / 2)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;
    final duration = animate
        ? UiMotion.of(context, UiMotion.normal)
        : Duration.zero;
    if (duration == Duration.zero) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: duration,
        curve: UiCurves.easeOutStrong,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = CameraL10n.of(context);
    final journeys = widget.journeys;
    final labels = _labels(l10n);
    final showAll = journeys.length >= kJourneyStripSearchFrom;
    final items = <Widget>[
      for (final j in journeys)
        _JourneyTile(
          key: ValueKey('journey-chip-${j.id}'),
          label: j.title.trim(),
          detail: labels[j.id],
          showDetail: labels.isNotEmpty,
          semanticLabel: [
            j.title,
            labels[j.id] ?? l10n.camera_pickerDay(_day(j)),
            if (widget.shotTodayIds.contains(j.id))
              l10n.camera_pickerShot
            else
              l10n.camera_pickerNotShot,
            if (widget.pinnedIds.contains(j.id)) l10n.camera_pickerPinned,
          ].join(', '),
          selected: j.id == widget.selectedId,
          done: widget.shotTodayIds.contains(j.id),
          pinned: widget.pinnedIds.contains(j.id),
          accent: widget.accent,
          onTap: () => widget.onSelect(j.id),
          tile: UiTypeBadge(type: journeyTypeId(j), size: _tile),
        ),
      if (showAll)
        _JourneyTile(
          key: const ValueKey('journey-picker-open'),
          label: l10n.camera_pickerAll,
          showDetail: labels.isNotEmpty,
          semanticLabel: l10n.camera_allJourneysCount(journeys.length),
          selected: false,
          done: false,
          onTap: widget.onOpenAll,
          tile: const _AllTile(),
        ),
    ];
    // Journey stickers sit on the always-dark camera: their outline is the
    // camera's cream sticker edge, not the app's grey dark-mode outline.
    final theme = Theme.of(context);
    final ui = context.ui;
    return Theme(
      data: theme.copyWith(
        extensions: [
          for (final e in theme.extensions.values)
            if (e is! OurneyUi) e,
          ui.copyWith(outline: UiCamera.outline),
        ],
      ),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: l10n.camera_journeyPicker,
        child: LayoutBuilder(
          builder: (context, box) {
            if (_viewportWidth != box.maxWidth) {
              _viewportWidth = box.maxWidth;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _reveal(animate: false),
              );
            }
            final width = items.length * kJourneyStripSlot;
            final row = Row(mainAxisSize: MainAxisSize.min, children: items);
            if (width <= box.maxWidth) return Center(child: row);
            return _EdgeFade(
              controller: _scroll,
              child: SingleChildScrollView(
                key: const ValueKey('journey-strip-scroll'),
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: row,
              ),
            );
          },
        ),
      ),
    );
  }

  int _day(Journey j) => JourneyProgress.compute(
    journey: j,
    membership: null,
    checkIns: const [],
    now: widget.now,
  ).dayNumber;

  /// Additional day labels for titles that look alike once truncated.
  Map<String, String?> _labels(CameraL10n l10n) {
    final labels = <String, String?>{};
    for (final j in widget.journeys) {
      final peers = widget.journeys.where(
        (other) => _titlePrefix(other.title) == _titlePrefix(j.title),
      );
      if (peers.length < 2) continue;
      final sameDay = peers.where((other) => _day(other) == _day(j));
      labels[j.id] = sameDay.length > 1
          ? l10n.camera_pickerStart(
              '${j.startDate.day.toString().padLeft(2, '0')}/${j.startDate.month}',
            )
          : l10n.camera_pickerDay(_day(j));
    }
    return labels;
  }
}

/// Fades the strip edge that has more tiles behind it, so a cut tile reads
/// as "scroll for more" and not as a clipping bug.
class _EdgeFade extends StatelessWidget {
  const _EdgeFade({required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  static const double _fade = 16;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        var start = false;
        var end = true;
        if (controller.hasClients && controller.position.hasContentDimensions) {
          final p = controller.position;
          start = p.pixels > p.minScrollExtent + 1;
          end = p.pixels < p.maxScrollExtent - 1;
        }
        return ShaderMask(
          key: const ValueKey('journey-strip-fade'),
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            final f = math.min(_fade / rect.width, 0.5);
            const opaque = Color(0xFF000000);
            const clear = Color(0x00000000);
            return LinearGradient(
              colors: [
                if (start) clear else opaque,
                opaque,
                opaque,
                if (end) clear else opaque,
              ],
              stops: [0, f, 1 - f, 1],
            ).createShader(rect);
          },
          child: child,
        );
      },
      child: child,
    );
  }
}

class _JourneyTile extends StatelessWidget {
  const _JourneyTile({
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.done,
    required this.onTap,
    required this.tile,
    this.accent,
    this.detail,
    this.showDetail = false,
    this.pinned = false,
    super.key,
  });

  final String label;
  final String? detail;
  final bool showDetail;
  final String semanticLabel;
  final bool selected;
  final bool done;
  final bool pinned;
  final VoidCallback onTap;
  final Widget tile;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final duration = UiMotion.of(context, UiMotion.fast);
    final ring = accent ?? UiCamera.outline;
    return UiPressable(
      onPressed: onTap,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      semanticLabel: semanticLabel,
      excludeChildSemantics: true,
      borderRadius: BorderRadius.circular(UiRadius.thumb),
      pressOffset: UiShadow.tiny,
      pressScale: 1.0,
      minSize: const Size(kJourneyStripSlot, UiSize.tap),
      child: SizedBox(
        width: kJourneyStripSlot,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: _ring,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  // Selection ring: same rounded square as the tile, one
                  // shape for the whole strip.
                  AnimatedOpacity(
                    key: const ValueKey('journey-tile-ring'),
                    opacity: selected ? 1 : 0,
                    duration: duration,
                    curve: UiCurves.easeOutStrong,
                    child: AnimatedScale(
                      scale: selected ? 1 : 0.86,
                      duration: duration,
                      curve: UiCurves.easeOutStrong,
                      child: Container(
                        width: _ring,
                        height: _ring,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            _tile * 0.3 + (_ring - _tile) / 2,
                          ),
                          border: Border.all(
                            color: ring,
                            width: UiBorder.standard,
                          ),
                        ),
                      ),
                    ),
                  ),
                  tile,
                  if (pinned)
                    const Positioned(
                      left: 0,
                      top: 0,
                      child: _PinDot(key: ValueKey('journey-tile-pin')),
                    ),
                  if (done)
                    const Positioned(
                      right: 0,
                      bottom: 0,
                      child: _DoneDot(key: ValueKey('journey-tile-done')),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: AnimatedDefaultTextStyle(
                duration: duration,
                curve: UiCurves.easeOutStrong,
                style: UiText.body(
                  size: _labelSize,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  height: _labelHeight,
                  color: selected ? UiCamera.ink : UiCamera.muted,
                ),
                child: Column(
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    if (showDetail)
                      Text(
                        detail ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Checked in today": a small cream dot with a check, cut out from the tile
/// by a camera-black edge. Journeys still to do carry no mark at all.
class _DoneDot extends StatelessWidget {
  const _DoneDot({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: UiCamera.ink,
        shape: BoxShape.circle,
        border: Border.all(color: UiCamera.bg, width: UiBorder.thin),
      ),
      child: const OurneyIcon(
        name: 'check',
        flat: true,
        size: 11,
        color: UiCamera.bg,
      ),
    );
  }
}

/// A pinned journey keeps its cue opposite the check-in mark.
class _PinDot extends StatelessWidget {
  const _PinDot({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 18,
    height: 18,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: UiCamera.ink,
      shape: BoxShape.circle,
      border: Border.all(color: UiCamera.bg, width: UiBorder.thin),
    ),
    child: const OurneyIcon(
      name: 'pin',
      flat: true,
      size: 12,
      color: UiCamera.bg,
    ),
  );
}

/// "All": the grid glyph on a dark tile with the same shape and edge as the
/// journey stickers.
class _AllTile extends StatelessWidget {
  const _AllTile();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _tile,
      height: _tile,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: UiCamera.dock,
        borderRadius: BorderRadius.circular(_tile * 0.3),
        border: Border.all(color: UiCamera.outline, width: UiBorder.standard),
      ),
      child: const OurneyIcon(
        name: 'grid',
        flat: true,
        size: 20,
        color: UiCamera.ink,
      ),
    );
  }
}
