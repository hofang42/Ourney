import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../../app/app_routes.dart';
import '../../../../../ui/ui.dart';
import '../../../l10n/generated/journeys_localizations.dart';
import '../create_type_grid.dart';
import '../create_type_option.dart';
import 'step_parts.dart';

/// Step 1 of the create flow: journey type grid and import-by-link action.
class CreateTypeStep extends StatelessWidget {
  const CreateTypeStep({
    required this.options,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final List<CreateTypeOption> options;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = JourneysL10n.of(context);
    return KeyedSubtree(
      key: const ValueKey('journeys-template-picker'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepHeading(
            l10n.journeys_pickTemplateTitle,
            subtitle: l10n.journeys_createPickSubtitle,
          ),
          CreateTypeGrid(
            items: options,
            selected: selected,
            onSelect: onSelect,
          ),
          const SizedBox(height: 12),
          UiButton.ghost(
            key: const ValueKey('create-import-link'),
            label: l10n.journeys_dna_import_link,
            onPressed: () => context.push(AppRoutes.importJourney),
          ),
        ],
      ),
    );
  }
}
