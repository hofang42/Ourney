import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/providers.dart';
import '../../data/data_providers.dart';
import '../../data/pending_group_uploads.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../ui/ui.dart';
import '../journeys/ui/journey_photo.dart';
import 'checkin_drafts.dart';
import 'l10n/generated/checkin_localizations.dart';

class PendingPhotoAction extends ConsumerWidget {
  const PendingPhotoAction({
    required this.photo,
    required this.journey,
    this.onWithdrawn,
    super.key,
  });
  final CheckIn photo;
  final Journey journey;
  final VoidCallback? onWithdrawn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(currentUserIdProvider) != photo.userId ||
        ref.watch(pendingGroupPhotoProvider(photo.id)).asData?.value != true) {
      return const SizedBox.shrink();
    }
    return UiButton.secondary(
      key: const ValueKey('pending-photo-cancel'),
      label: CheckinL10n.of(context).checkin_withdraw,
      onPressed: () async {
        var withdrawn = false;
        await showUiSheet<void>(
          context: context,
          builder: (_) => _WithdrawSheet(
            photo: photo,
            group: journey.title,
            onWithdrawn: () => withdrawn = true,
          ),
        );
        if (withdrawn && context.mounted) onWithdrawn?.call();
      },
    );
  }
}

class _WithdrawSheet extends ConsumerStatefulWidget {
  const _WithdrawSheet({
    required this.photo,
    required this.group,
    required this.onWithdrawn,
  });
  final CheckIn photo;
  final String group;
  final VoidCallback onWithdrawn;
  @override
  ConsumerState<_WithdrawSheet> createState() => _WithdrawSheetState();
}

class _WithdrawSheetState extends ConsumerState<_WithdrawSheet> {
  bool keep = false;
  bool busy = false;
  WithdrawResult? result;
  bool error = false;

  Future<void> _withdraw() async {
    if (busy) return;
    setState(() {
      busy = true;
      result = null;
      error = false;
    });
    try {
      final uploads = ref.read(pendingGroupUploadsProvider);
      final preserve = keep
          ? ref.read(checkinDraftsProvider).keepWithdrawnPhoto
          : null;
      final outcome = await uploads?.withdraw(widget.photo, keep: preserve);
      if (mounted) {
        if (outcome == WithdrawResult.withdrawn) widget.onWithdrawn();
        setState(() => result = outcome ?? WithdrawResult.unavailable);
      }
    } on Object {
      if (mounted) setState(() => error = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = CheckinL10n.of(context);
    final common = AppLocalizations.of(context);
    if (ref.watch(currentUserIdProvider) != widget.photo.userId) {
      return Text(common.common_errorGeneric);
    }
    final status = switch (result) {
      WithdrawResult.withdrawn =>
        keep ? l.checkin_withdrawKept : l.checkin_withdrawDone,
      WithdrawResult.sent => l.checkin_withdrawSent,
      WithdrawResult.failed => l.checkin_done_uploadFailed,
      WithdrawResult.unavailable => l.checkin_withdrawUnavailable,
      WithdrawResult.unconfirmed => l.checkin_withdrawUnconfirmed,
      null => error ? common.common_errorGeneric : null,
    };
    final finished = result != null && result != WithdrawResult.unconfirmed;
    return PopScope(
      canPop: !busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.checkin_withdraw,
              style: UiText.h2(color: context.ui.ink),
            ),
          ),
          Text(widget.group),
          const SizedBox(height: UiSpace.sm),
          Center(
            child: SizedBox.square(
              dimension: 96,
              child: JourneyPhoto(
                key: const ValueKey('pending-photo-preview'),
                checkIn: widget.photo,
              ),
            ),
          ),
          if (status != null) Semantics(liveRegion: true, child: Text(status)),
          if (!finished) ...[
            UiSwitchRow(
              label: l.checkin_withdrawPrivate,
              value: keep,
              onChanged: busy ? null : (v) => setState(() => keep = v),
            ),
            UiButton(
              key: const ValueKey('pending-photo-confirm'),
              label: l.checkin_withdraw,
              onPressed: busy ? null : _withdraw,
              loading: busy,
            ),
          ],
          UiButton.secondary(
            label: finished ? l.checkin_done : common.common_cancel,
            onPressed: busy ? null : () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
