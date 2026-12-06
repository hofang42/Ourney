import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../../data/data_providers.dart';
import '../../../data/dead_uploads.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../domain/journey_time.dart';
import '../l10n/generated/journeys_localizations.dart';

class DeadUploadsBanner extends ConsumerWidget {
  const DeadUploadsBanner({required this.journeyId, super.key});

  final String journeyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref
        .watch(deadJourneyUploadsProvider(journeyId))
        .asData
        ?.value;
    if (items == null || items.isEmpty) return const SizedBox.shrink();
    final l10n = JourneysL10n.of(context);
    return Padding(
      key: const ValueKey('dead-uploads-banner'),
      padding: const EdgeInsets.only(bottom: UiSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiBanner(
            message: l10n.journeys_deadUploads(items.length),
            kind: UiBannerKind.readOnly,
          ),
          const SizedBox(height: UiSpace.sm),
          UiButton.secondary(
            key: const ValueKey('dead-uploads-review'),
            label: l10n.journeys_deadReview,
            onPressed: () => showUiSheet<void>(
              context: context,
              builder: (_) =>
                  _Review(journeyId: journeyId, userId: items.first.userId),
            ),
          ),
        ],
      ),
    );
  }
}

class _Review extends ConsumerStatefulWidget {
  const _Review({required this.journeyId, required this.userId});

  final String journeyId;
  final String userId;

  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  final _selected = <(int, String, String)>{};
  bool _confirming = false;
  bool _busy = false;
  bool _failed = false;

  Future<void> _apply(DeadUploadAction action, List<DeadUpload> items) async {
    if (_busy) return;
    final selection = items
        .where((i) => _selected.contains(i.identity))
        .toList();
    if (selection.isEmpty) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await ref
          .read(deadUploadsProvider)!
          .apply(action, widget.journeyId, selection);
      if (!mounted) return;
      _selected.removeAll(selection.map((i) => i.identity));
      _confirming = false;
    } on Object {
      if (mounted) _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = deadJourneyUploadsProvider(widget.journeyId);
    final state = ref.watch(provider);
    final items = (state.asData?.value ?? const <DeadUpload>[])
        .where(
          (i) => i.userId == widget.userId && i.journeyId == widget.journeyId,
        )
        .toList();
    // Once a retry or sync removes a row, it must be selected afresh even
    // if the same upload fails again while the review is still open.
    ref.listen(provider, (_, next) {
      _selected.retainAll(
        (next.asData?.value ?? const <DeadUpload>[]).map((i) => i.identity),
      );
    });
    final selected = items
        .where((i) => _selected.contains(i.identity))
        .toList();
    final retry = selected
        .where((i) => i.allows(DeadUploadAction.retry))
        .toList();
    final keep = selected
        .where((i) => i.allows(DeadUploadAction.keepPhotoOnly))
        .toList();
    final l10n = JourneysL10n.of(context);
    final app = AppLocalizations.of(context);
    final ui = context.ui;
    return Column(
      key: ValueKey(
        _confirming
            ? 'dead-uploads-confirm-sheet'
            : 'dead-uploads-review-sheet',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            _confirming
                ? l10n.journeys_deadDiscardTitle
                : l10n.journeys_deadReview,
            style: UiText.h2(color: ui.ink),
          ),
        ),
        const SizedBox(height: UiSpace.md),
        if (_failed || state.hasError)
          UiInlineError(message: app.common_errorGeneric),
        if (_confirming) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              selected.isEmpty
                  ? l10n.journeys_deadNoneSelected
                  : l10n.journeys_deadDiscardBody(selected.length),
              style: UiText.body(color: ui.ink),
            ),
          ),
          const SizedBox(height: UiSpace.lg),
          UiButton(
            key: const ValueKey('dead-uploads-confirm'),
            label: l10n.journeys_deadDiscard,
            accent: ui.danger,
            onAccent: ui.onDanger,
            onPressed: _busy || selected.isEmpty
                ? null
                : () => _apply(DeadUploadAction.discard, selected),
          ),
          const SizedBox(height: UiSpace.sm),
          UiButton.secondary(
            label: app.common_cancel,
            onPressed: _busy ? null : () => setState(() => _confirming = false),
          ),
        ] else ...[
          for (final (index, item) in items.indexed)
            _PhotoRow(
              key: ValueKey('dead-upload-${item.checkInId}'),
              number: index + 1,
              item: item,
              selected: _selected.contains(item.identity),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      if (!_selected.remove(item.identity)) {
                        _selected.add(item.identity);
                      }
                    }),
            ),
          if (items.isEmpty && !state.hasError)
            Text(
              l10n.journeys_deadReviewEmpty,
              style: UiText.body(color: ui.ink),
            ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: UiSpace.md),
            if (items.any((i) => i.allows(DeadUploadAction.retry)))
              UiButton(
                key: const ValueKey('dead-uploads-retry'),
                label: l10n.journeys_deadRetrySelected(retry.length),
                onPressed: _busy || retry.isEmpty
                    ? null
                    : () => _apply(DeadUploadAction.retry, retry),
              ),
            if (items.any((i) => i.allows(DeadUploadAction.keepPhotoOnly))) ...[
              const SizedBox(height: UiSpace.sm),
              UiButton.secondary(
                key: const ValueKey('dead-uploads-keep'),
                label: l10n.journeys_deadKeepSelected(keep.length),
                onPressed: _busy || keep.isEmpty
                    ? null
                    : () => _apply(DeadUploadAction.keepPhotoOnly, keep),
              ),
            ],
            UiButton.ghost(
              key: const ValueKey('dead-uploads-discard'),
              label: l10n.journeys_deadDiscardSelected(selected.length),
              onPressed: _busy || selected.isEmpty
                  ? null
                  : () => setState(() => _confirming = true),
            ),
          ],
          UiButton.secondary(
            label: app.common_close,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ],
    );
  }
}

class _PhotoRow extends StatelessWidget {
  const _PhotoRow({
    required this.number,
    required this.item,
    required this.selected,
    required this.onPressed,
    super.key,
  });
  final int number;
  final DeadUpload item;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l10n = JourneysL10n.of(context);
    final date = MaterialLocalizations.of(context)
        .formatShortDate(displayDate(item.localDate));
    final title = l10n.journeys_deadPhoto(number, date);
    final caption = item.caption?.trim();
    final reason = switch (item.reason) {
      OurneyErrorCode.contentPolicy when item.captionPolicy =>
        l10n.journeys_deadCaptionReason,
      OurneyErrorCode.contentPolicy => l10n.journeys_deadContentReason,
      OurneyErrorCode.forbidden ||
      OurneyErrorCode.blocked => l10n.journeys_deadPermissionReason,
      OurneyErrorCode.ended => l10n.journeys_errorEnded,
      OurneyErrorCode.notFound => l10n.journeys_errorNotFound,
      OurneyErrorCode.invalid => l10n.journeys_errorInvalid,
      OurneyErrorCode.invalidCapturedAt => l10n.journeys_deadDateReason,
      OurneyErrorCode.linksNotAllowed => l10n.journeys_deadLinkReason,
      _ => l10n.journeys_deadUploadFailed,
    };
    final placeholder = ColoredBox(
      color: ui.fill,
      child: Center(
        child: OurneyIcon(name: 'image', color: ui.inkMuted),
      ),
    );
    return UiPressable(
      selected: selected,
      onPressed: onPressed,
      semanticLabel: [
        title,
        reason,
        if (caption != null && caption.isNotEmpty) caption,
      ].join('. '),
      excludeChildSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: UiSpace.sm),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(UiRadius.input),
              child: SizedBox.square(
                dimension: 52,
                child: item.thumbnailFile == null
                    ? placeholder
                    : Image.file(
                        File(item.thumbnailFile!),
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              ),
            ),
            const SizedBox(width: UiSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.body(weight: FontWeight.w700, color: ui.ink),
                  ),
                  if (caption != null && caption.isNotEmpty)
                    Text(
                      caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.body(color: ui.ink),
                    ),
                  Text(
                    reason,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.body(size: 13, color: ui.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: UiSpace.sm),
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? ui.ink : ui.surface,
                border: Border.all(color: ui.inkMuted),
              ),
              child: selected
                  ? OurneyIcon(
                      name: 'check',
                      size: 16,
                      color: ui.surface,
                      flat: true,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
