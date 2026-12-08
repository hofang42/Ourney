import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../data/data_providers.dart' show deadUploadsProvider;
import '../../../l10n/generated/app_localizations.dart';
import '../../../ui/ui.dart';
import '../l10n/generated/profile_localizations.dart';

/// Shared sign-out flow for Profile and Settings (C-B6 / U6).
///
/// Signing out wipes local data, including check-ins that have not been
/// sent yet, so it always asks first and warns about that. Errors show a
/// toast instead of escaping as an unhandled async error. The router leaves
/// the signed-in area by itself once the user id becomes null.
Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final l10n = ProfileL10n.of(context);
  // Read before any await: the screen may be gone once the sheet closes.
  final auth = ref.read(authRepositoryProvider);
  var counts = _pendingUploads(ref);
  final errorText = AppLocalizations.of(context).common_errorGeneric;
  var busy = false;
  var failed = false;
  await showUiSheet<bool>(
    context: context,
    // Not dismissible by barrier or drag: the sheet owns the busy state while
    // the outbox flushes and the session ends. Cancel closes it.
    dismissible: false,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheet) => FutureBuilder(
        future: counts,
        builder: (context, snapshot) {
          final pending = snapshot.data;
          final checking = snapshot.connectionState != ConnectionState.done;
          final ui = context.ui;
          final warning = switch (pending) {
            null => AppLocalizations.of(context).common_loading,
            (complete: true, known: 0) => null,
            (complete: true, known: final n) => l10n.profile_signOutPending(n),
            (complete: false, known: 0) => l10n.profile_signOutPendingUnknown,
            (complete: false, known: final n) =>
              l10n.profile_signOutPendingAtLeast(n),
          };
          return Column(
            key: const ValueKey('profile-signout-dialog'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.profile_signOutTitle,
                  style: UiText.h2(color: ui.ink),
                ),
              ),
              const SizedBox(height: UiSpace.sm),
              Text(
                l10n.profile_signOutMessage,
                style: UiText.muted(color: ui.inkMuted, size: 14),
              ),
              if (warning != null) ...[
                const SizedBox(height: UiSpace.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    warning,
                    key: const ValueKey('profile-signout-pending'),
                    style: UiText.body(
                      size: 14,
                      weight: FontWeight.w700,
                      height: 1.4,
                      color: ui.danger,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: UiSpace.xl),
              UiButton(
                key: const ValueKey('profile-signout-confirm'),
                label: l10n.profile_signOut,
                loading: busy,
                onPressed: busy || pending == null
                    ? null
                    : () async {
                        // Busy while the outbox flushes and the session ends.
                        setSheet(() => busy = true);
                        try {
                          await auth.signOut();
                        } on Object {
                          failed = true;
                        }
                        if (context.mounted) Navigator.of(context).pop(!failed);
                      },
              ),
              const SizedBox(height: UiSpace.sm),
              UiButton.secondary(
                key: const ValueKey('profile-signout-cancel'),
                label: AppLocalizations.of(context).common_cancel,
                onPressed: busy ? null : () => Navigator.of(context).pop(false),
              ),
              if (pending != null && !pending.complete) ...[
                const SizedBox(height: UiSpace.sm),
                UiButton.secondary(
                  label: l10n.profile_signOutCheckAgain,
                  loading: checking,
                  onPressed: busy || checking
                      ? null
                      : () => setSheet(() {
                          counts = _pendingUploads(ref);
                        }),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
  if (failed && context.mounted) showUiToast(context, errorText);
}

Future<({int known, bool complete})> _pendingUploads(WidgetRef ref) async {
  final (live, dead) = await (
    _readCount(() => ref.read(checkInRepositoryProvider).watchPendingUploads()),
    _readCount(
      () => ref.read(deadUploadsProvider)?.watch().map((items) => items.length),
    ),
  ).wait;
  return (
    known: (live ?? 0) + (dead ?? 0),
    complete: live != null && dead != null,
  );
}

/// A missing, failed, or timed-out queue contributes an unknown count.
Future<int?> _readCount(Stream<int>? Function() watch) async {
  StreamIterator<int>? counts;
  try {
    final stream = watch();
    if (stream == null) return null;
    counts = StreamIterator(stream);
    final hasCount = await counts.moveNext().timeout(
      const Duration(seconds: 1),
    );
    return hasCount ? counts.current : null;
  } on Object {
    return null;
  } finally {
    // Release the watch even if no count arrived before the sheet's deadline.
    counts?.cancel().ignore();
  }
}
