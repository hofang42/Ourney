import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../app/providers.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../data/journeys_providers.dart';
import '../l10n/generated/journeys_localizations.dart';
import 'journey_photo.dart';

class AlbumCoverAction extends ConsumerWidget {
  const AlbumCoverAction({required this.photo, super.key});
  final CheckIn photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = JourneysL10n.of(context);
    return UiIconButton(
      key: const ValueKey('album-cover-open'),
      glyph: const OurneyIcon(name: 'gallery', size: 21),
      label: l10n.journeys_albumSetCover,
      onPressed: () => showUiSheet<void>(
        context: context,
        builder: (_) => _CoverPreview(photo: photo),
      ),
    );
  }
}

class _CoverPreview extends ConsumerStatefulWidget {
  const _CoverPreview({required this.photo});
  final CheckIn photo;

  @override
  ConsumerState<_CoverPreview> createState() => _CoverPreviewState();
}

class _CoverPreviewState extends ConsumerState<_CoverPreview> {
  bool _saving = false;

  Future<void> _save(ShelfCoverKey key, String? id) async {
    if (_saving) return;
    setState(() => _saving = true);
    final prefs = ref.read(sharedPreferencesProvider);
    final app = AppLocalizations.of(context);
    try {
      final name = shelfCoverPrefKey(key);
      if (id == null) {
        await prefs.remove(name);
      } else {
        await prefs.setString(name, id);
      }
      if (!mounted) return;
      ref.invalidate(shelfCoverIdProvider(key));
      Navigator.of(context).pop();
    } on Object {
      if (mounted) showUiToast(context, app.common_errorGeneric);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = widget.photo;
    final app = AppLocalizations.of(context);
    final l = JourneysL10n.of(context);
    final member = ref
        .watch(myMembershipProvider(source.journeyId))
        .asData
        ?.value;
    final viewer =
        ref.watch(currentUserIdProvider) ??
        (ref.watch(appConfigProvider).localOnly ? member?.userId : null);
    final photos = ref
        .watch(myCheckInsProvider(source.journeyId))
        .asData
        ?.value;
    final photo = photos
        ?.where(
          (c) =>
              c.id == source.id &&
              c.userId == viewer &&
              c.journeyId == source.journeyId &&
              !c.moderated,
        )
        .firstOrNull;
    final key = (memberId: source.userId, journeyId: source.journeyId);
    final allowed =
        viewer == source.userId &&
        member?.userId == viewer &&
        member?.isActive == true &&
        member?.role == MemberRole.owner;
    final current = allowed ? ref.watch(shelfCoverIdProvider(key)) : null;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.journeys_albumCoverPreview,
              style: UiText.h2(size: 22, color: context.ui.ink),
            ),
          ),
          const SizedBox(height: UiSpace.md),
          if (allowed && photo != null) ...[
            Center(
              child: SizedBox(
                width: 144,
                child: AspectRatio(
                  aspectRatio: 3 / 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(UiRadius.card),
                    child: JourneyPhoto(checkIn: photo, cacheWidth: 420),
                  ),
                ),
              ),
            ),
            const SizedBox(height: UiSpace.md),
            UiButton(
              key: const ValueKey('album-cover-save'),
              label: current == photo.id
                  ? l.journeys_albumCoverSelected
                  : app.common_save,
              onPressed: _saving ? null : () => _save(key, photo.id),
            ),
          ] else
            Text(l.journeys_photoUnavailable),
          if (current != null)
            UiButton.secondary(
              key: const ValueKey('album-cover-auto'),
              label: l.journeys_albumCoverAuto,
              onPressed: _saving ? null : () => _save(key, null),
            ),
          UiTextAction(
            label: app.common_cancel,
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
