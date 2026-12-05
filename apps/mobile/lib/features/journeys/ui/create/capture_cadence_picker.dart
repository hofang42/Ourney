import 'package:flutter/material.dart';

import '../../../../ui/ui.dart';
import '../../l10n/generated/journeys_localizations.dart';

class CaptureCadencePicker extends StatelessWidget {
  const CaptureCadencePicker({
    required this.whenProgress,
    required this.onChanged,
    super.key,
  });

  final bool whenProgress;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    return Wrap(
      spacing: UiSpace.sm,
      runSpacing: UiSpace.sm,
      children: [
        for (final progress in [false, true])
          UiChip(
            key: ValueKey(progress ? 'cadence-progress' : 'cadence-daily'),
            label: progress
                ? l10n.journeys_whenProgress
                : l10n.journeys_dailyCadence,
            selected: whenProgress == progress,
            onPressed: onChanged == null ? null : () => onChanged!(progress),
          ),
      ],
    );
  }
}
