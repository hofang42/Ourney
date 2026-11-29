import 'package:flutter/material.dart';

import '../../../../ui/ui.dart';
import '../../l10n/generated/journeys_localizations.dart';
import '../journey_row.dart' show journeyTypeLabel;
import 'create_type_option.dart';
import 'type_previews.dart';

String createTypeGet(JourneysL10n l10n, String type) => switch (type) {
  'weight' => l10n.journeys_typeGet_weight,
  'study' => l10n.journeys_typeGet_study,
  'workout' => l10n.journeys_typeGet_workout,
  'trip' => l10n.journeys_typeGet_trip,
  'couple' => l10n.journeys_typeGet_couple,
  _ => l10n.journeys_typeGet_custom,
};

TextStyle _getStyle(OurneyUi ui) =>
    UiText.body(size: 12, height: 1.35, color: ui.inkMuted);

/// A non-scrolling overview of the six journey homes.
class CreateTypeGrid extends StatelessWidget {
  const CreateTypeGrid({
    required this.items,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<CreateTypeOption> items;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final l10n = JourneysL10n.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      final scale = scaler.scale(1);
      final column = (constraints.maxWidth - 12) / 2;
      // Tile padding 9 + selected border 3 on each side.
      final textWidth = column - 24;
      final style = DefaultTextStyle.of(context).style
          .merge(_getStyle(context.ui));
      bool fitsTwoLines(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 2,
          textDirection: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
          textScaler: scaler,
        )..layout(maxWidth: textWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        return fits;
      }

      final single =
          column < 150 ||
          scale > 1.3 ||
          !items.every((o) => fitsTwoLines(createTypeGet(l10n, o.badge)));
      final width = single ? constraints.maxWidth : column;
      return Wrap(
        key: const ValueKey('create-type-grid'),
        spacing: 12,
        runSpacing: 12,
        children: [
          for (var i = 0; i < items.length; i++)
            SizedBox(
              width: width,
              child: UiSkinScope(
                skinId: uiSkinIdFor(items[i].skinId),
                child: _TypeTile(
                  option: items[i],
                  selected: i == selected,
                  largeText: scale > 1.3,
                  onSelect: () => onSelect(i),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({
    required this.option,
    required this.selected,
    required this.largeText,
    required this.onSelect,
  });

  final CreateTypeOption option;
  final bool selected;
  final bool largeText;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    final name = journeyTypeLabel(l10n, option.badge);
    final get = createTypeGet(l10n, option.badge);
    return UiPressable(
      key: ValueKey('template-${option.keyName}'),
      onPressed: onSelect,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      semanticLabel: '$name. $get. ${l10n.journeys_typePreviewSample}.',
      excludeChildSemantics: true,
      borderRadius: BorderRadius.circular(18),
      shadowOffset: selected ? 4 : 0,
      pressOffset: 4,
      child: Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: ui.surface,
          borderRadius: BorderRadius.circular(18),
          // Ink, not outline, so the selection reads on dark where the hard
          // shadow is invisible.
          border: Border.all(
            color: selected ? ui.ink : ui.outline,
            width: selected ? 3 : 1.5,
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: Container(
                    height: 128,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: ui.bg,
                      border: Border.all(color: ui.outline, width: 1.5),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: CreateTypePreview(typeId: option.badge),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    UiTypeBadge(type: option.badge, size: 24),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: largeText ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.body(
                          size: 14,
                          height: 1.35,
                          weight: FontWeight.w700,
                          color: ui.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  get,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _getStyle(ui),
                ),
              ],
            ),
            if (selected)
              Positioned(
                top: -16,
                right: -16,
                child: Container(
                  key: const ValueKey('type-selected-check'),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: ui.brand,
                    shape: BoxShape.circle,
                    border: Border.all(color: ui.outline, width: 1.5),
                  ),
                  child: OurneyIcon(
                    name: 'check',
                    size: 16,
                    color: ui.ink,
                    flat: true,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
