import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../ui/ui.dart';
import 'l10n/generated/profile_localizations.dart';
import 'profile_providers.dart';
import 'widgets/profile_form.dart';

/// `/profile/edit`: change username, display name and avatar.
class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  final _status = ValueNotifier<ProfileFormStatus>((
    discard: ProfileDiscard.none,
    saving: false,
  ));
  bool _allowClose = false;
  bool _confirming = false;

  @override
  void dispose() {
    _status.dispose();
    super.dispose();
  }

  Future<void> _back() async {
    if (_status.value.saving || _confirming) return;
    final pending = _status.value.discard;
    if (pending != ProfileDiscard.none) {
      _confirming = true;
      final l10n = ProfileL10n.of(context);
      final discard = await showUiConfirmSheet(
        context: context,
        title: l10n.profile_discardTitle,
        message: switch (pending) {
          ProfileDiscard.photoAfterSave => l10n.profile_discardPhotoAfterSave,
          ProfileDiscard.editsAfterSave => l10n.profile_discardEditsAfterSave,
          _ => l10n.profile_discardBody,
        },
        confirmLabel: l10n.profile_discardConfirm,
        cancelLabel: l10n.profile_discardKeep,
        destructive: true,
        sheetKey: const ValueKey('profile-discard-sheet'),
        confirmKey: const ValueKey('profile-discard-confirm'),
      );
      _confirming = false;
      if (!discard || !mounted || _status.value.saving) return;
    }
    _close();
  }

  void _close() {
    // Publish canPop before the intentional pop (save/discard).
    setState(() => _allowClose = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _leave();
    });
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ProfileL10n.of(context);
    final profile = ref.watch(myProfileProvider);
    return ValueListenableBuilder<ProfileFormStatus>(
      valueListenable: _status,
      builder: (context, status, child) => PopScope(
        canPop:
            _allowClose ||
            (status.discard == ProfileDiscard.none && !status.saving),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: child!,
      ),
      child: UiScaffold(
        key: const ValueKey('profile-edit-screen'),
        padTop: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiBackHeader(
              onBack: _back,
              backLabel: MaterialLocalizations.of(context).backButtonTooltip,
              title: l10n.profile_editScreenTitle,
            ),
            const SizedBox(height: UiSpace.lg),
            switch (profile) {
              AsyncData(:final value) => ProfileForm(
                initial: value,
                status: _status,
                submitLabel: l10n.profile_save,
                onSaved: _close,
              ),
              AsyncError() => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  UiInlineError(message: l10n.profile_loadError),
                  const SizedBox(height: UiSpace.md),
                  UiButton.secondary(
                    label: AppLocalizations.of(context).common_retry,
                    onPressed: () => ref.invalidate(myProfileProvider),
                  ),
                ],
              ),
              _ => Padding(
                padding: const EdgeInsets.all(UiSpace.xxl),
                child: Center(
                  child: UiSpinner(
                    semanticsLabel: AppLocalizations.of(context).common_loading,
                  ),
                ),
              ),
            },
          ],
        ),
      ),
    );
  }
}
