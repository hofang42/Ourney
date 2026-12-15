import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/providers.dart' show appConfigProvider;
import '../../data/data_providers.dart'
    show deadJourneyUploadsProvider, pendingGroupPhotoProvider;
import '../../data/group_daily_checkins_provider.dart' show isCoupleGroup;
import '../../ui/ui.dart';
import 'checkin_audience.dart';
import 'checkin_controller.dart' show myCheckInsProvider;
import 'checkin_progress.dart';
import 'l10n/generated/checkin_localizations.dart';
import 'pending_photo_action.dart';

String checkinDeliveryMessage(
  WidgetRef ref,
  CheckinL10n l10n,
  Journey? journey,
  CheckIn saved,
) {
  final canSync = !ref.watch(appConfigProvider).localOnly;
  final group = journey?.kind == JourneyKind.group;
  final couple = journey != null && isCoupleGroup(journey);
  if (canSync && !saved.uploaded) {
    final uploaded = ref.watch(
      myCheckInsProvider(saved.journeyId).select(
        (result) => result.value?.any((c) => c.id == saved.id && c.uploaded),
      ),
    );
    if (uploaded != true) {
      final failed = ref.watch(
        deadJourneyUploadsProvider(saved.journeyId).select(
          (result) => result.value?.any((item) => item.checkInId == saved.id),
        ),
      );
      if (failed == true) return l10n.checkin_done_uploadFailed;
      if (couple) return l10n.checkin_done_pendingCouple;
      return group ? l10n.checkin_done_pendingGroup : l10n.checkin_done_pending;
    }
  }

  final audience = watchCheckinAudience(ref, journey);
  if (canSync && group) {
    if (couple) {
      return switch (audience) {
        CheckinAudience.futureMembers => l10n.checkin_done_coupleFutureMembers,
        _ => l10n.checkin_done_coupleSent,
      };
    }
    return switch (audience) {
      CheckinAudience.couple => l10n.checkin_done_coupleSent,
      CheckinAudience.futureMembers => l10n.checkin_done_futureMembers,
      _ => l10n.checkin_done_sharedSquad,
    };
  }
  return switch (audience) {
    CheckinAudience.private => l10n.checkin_done_savedPrivate,
    CheckinAudience.shared when canSync => l10n.checkin_done_sharedLink,
    _ => l10n.checkin_done_saved,
  };
}

/// A banner reserves its own layout space above the destination. Its controls
/// never cover the camera's gallery, shutter, or journey picker.
void showCheckinSaveReceipt(
  BuildContext context, {
  required Journey journey,
  required CheckInOutcome outcome,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.maybeOf(context);
  final closeLabel = MaterialLocalizations.of(context).closeButtonTooltip;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!messenger.mounted) return;
    messenger.removeCurrentMaterialBanner();
    var dismissed = false;
    void dismiss() {
      if (dismissed || !messenger.mounted) return;
      dismissed = true;
      messenger.hideCurrentMaterialBanner();
    }

    final destination = router?.routerDelegate.currentConfiguration.uri;
    final controller = messenger.showMaterialBanner(
      MaterialBanner(
        elevation: 0,
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 8),
        content: _SaveReceipt(
          journey: journey,
          outcome: outcome,
          onDismiss: dismiss,
        ),
        actions: [
          IconButton(
            tooltip: closeLabel,
            onPressed: dismiss,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
    void routeChanged() {
      if (router?.routerDelegate.currentConfiguration.uri != destination) {
        dismiss();
      }
    }

    router?.routerDelegate.addListener(routeChanged);
    unawaited(
      controller.closed.then((_) {
        dismissed = true;
        router?.routerDelegate.removeListener(routeChanged);
      }),
    );
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}

class _SaveReceipt extends ConsumerStatefulWidget {
  const _SaveReceipt({
    required this.journey,
    required this.outcome,
    required this.onDismiss,
  });

  final Journey journey;
  final CheckInOutcome outcome;
  final VoidCallback onDismiss;

  @override
  ConsumerState<_SaveReceipt> createState() => _SaveReceiptState();
}

class _SaveReceiptState extends ConsumerState<_SaveReceipt> {
  Timer? _expiry;

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final l = CheckinL10n.of(context);
    final outcome = widget.outcome;
    final saved = outcome.checkIn;
    final journey = widget.journey;
    final message = checkinDeliveryMessage(ref, l, journey, saved);
    final groupUpload =
        journey.kind == JourneyKind.group &&
        !saved.uploaded &&
        !ref.watch(appConfigProvider).localOnly;
    final queued = groupUpload
        ? ref.watch(pendingGroupPhotoProvider(saved.id))
        : null;
    final sent =
        groupUpload &&
        ref.watch(
          myCheckInsProvider(journey.id).select(
            (history) =>
                history.value?.any((c) => c.id == saved.id && c.uploaded) ==
                true,
          ),
        );
    // Keep a queued photo available to withdraw. Once the queue resolves,
    // let the final delivery message follow the usual receipt timeout.
    final hold =
        groupUpload &&
        !sent &&
        queued?.value != false &&
        queued?.hasError != true;
    if (hold) {
      _expiry?.cancel();
      _expiry = null;
    } else {
      _expiry ??= Timer(
        Duration(seconds: MediaQuery.accessibleNavigationOf(context) ? 30 : 5),
        widget.onDismiss,
      );
    }
    return TapRegion(
      onTapOutside: (_) {
        if (ModalRoute.of(context)?.isCurrent == true) widget.onDismiss();
      },
      child: Semantics(
        key: const ValueKey('checkin-save-receipt'),
        liveRegion: true,
        child: ConstrainedBox(
          // Keep the shutter and gallery in reach even with large system text
          // and a foreground reminder. Only the message scrolls, never Cancel.
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .36,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        outcome.extraPhoto
                            ? l.checkin_photoAdded(outcome.photoOfDay)
                            : l.checkin_receiptSaved,
                        style: UiText.body(
                          size: 16,
                          weight: FontWeight.w800,
                          color: ui.ink,
                        ),
                      ),
                      Text(
                        message,
                        style: UiText.body(size: 14, color: ui.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
              if (groupUpload && !sent)
                Semantics(
                  container: true,
                  child: PendingPhotoAction(
                    photo: saved,
                    journey: journey,
                    onWithdrawn: widget.onDismiss,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
