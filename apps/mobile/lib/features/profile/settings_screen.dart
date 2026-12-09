import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart' show UpdateUrgency;

import '../../app/app_routes.dart';
import '../../app/locale_override.dart';
import '../../app/providers.dart';
import '../../app/theme/motion.dart';
import '../../ui/ui.dart';
import '../auth/phone_format.dart';
import '../safety/safety_paths.dart';
import '../update/data/update_providers.dart';
import '../update/ui/soft_update_sheet.dart';
import 'l10n/generated/profile_localizations.dart';
import 'profile_screen.dart' show profileEditPath;
import 'settings_providers.dart';
import 'share_privacy_sync.dart';
import 'widgets/delete_account_dialog.dart';
import 'widgets/password_sheet.dart';
import 'widgets/sign_out_flow.dart';

/// Route of the settings screen (sub-path of `/profile`).
const String profileSettingsPath = '${AppRoutes.profile}/settings';

/// Figma `SettingsScreen` (`/settings`), reached by the gear on Profile.
/// Named groups, each one flat card: account, reminders, appearance and
/// language, privacy and safety, about. Sign out and delete account sit alone
/// at the bottom (delete is a quiet danger action).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ProfileL10n.of(context);
    final localOnly = ref.watch(appConfigProvider).localOnly;
    final signedIn = !localOnly && ref.watch(currentUserIdProvider) != null;
    return UiScaffold(
      key: const ValueKey('settings-screen'),
      padTop: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiBackHeader(
            onBack: () => context.canPop()
                ? context.pop()
                : context.go(AppRoutes.profile),
            backLabel: l10n.profile_settings_back,
            title: l10n.profile_settings_title,
          ),
          if (signedIn) ...[
            UiListHeading(title: l10n.profile_settings_secAccount),
            _Card(
              child: Column(
                children: [
                  const _SignedInRow(),
                  UiRow(
                    key: const ValueKey('settings-edit-profile'),
                    leading: const OurneyIcon(name: 'profile', flat: true),
                    title: l10n.profile_settings_editProfile,
                    divider: false,
                    onPressed: () => context.push(profileEditPath),
                  ),
                ],
              ),
            ),
            const SizedBox(height: UiSpace.lg),
            UiListHeading(title: l10n.profile_settings_secSecurity),
            const _Card(child: _PasswordRow()),
            const SizedBox(height: UiSpace.lg),
          ],
          UiListHeading(title: l10n.profile_settings_secReminders),
          _Card(
            child: Column(
              children: [
                UiRow(
                  key: const ValueKey('settings-reminders'),
                  leading: const OurneyIcon(name: 'bell', flat: true),
                  title: l10n.profile_settings_remindersRow,
                  subtitle: _sub(context, l10n.profile_settings_remindersSub),
                  onPressed: () => context.push(AppRoutes.reminders),
                ),
                UiRow(
                  key: const ValueKey('settings-widgets'),
                  leading: const OurneyIcon(name: 'grid', flat: true),
                  title: l10n.profile_settings_widgetsRow,
                  subtitle: _sub(context, l10n.profile_settings_widgetsSub),
                  divider: false,
                  onPressed: () => context.push(AppRoutes.widgets),
                ),
              ],
            ),
          ),
          const SizedBox(height: UiSpace.lg),
          UiListHeading(title: l10n.profile_settings_secAppearance),
          _Card(
            child: Column(
              children: [
                _PickerRow(
                  eyebrow: l10n.profile_settings_themeEyebrow,
                  child: const _ThemePicker(),
                ),
                _PickerRow(
                  eyebrow: l10n.profile_settings_languageEyebrow,
                  child: const _LanguagePicker(),
                ),
                UiSwitchRow(
                  key: const ValueKey('settings-haptics'),
                  label: l10n.profile_settings_haptics,
                  value: ref.watch(hapticsEnabledProvider),
                  divider: false,
                  onChanged: (v) {
                    unawaited(
                      ref.read(hapticsEnabledProvider.notifier).set(enabled: v),
                    );
                    if (v) OurneyHaptics.selection();
                  },
                ),
              ],
            ),
          ),
          const _AppIconPicker(),
          const SizedBox(height: UiSpace.lg),
          UiListHeading(title: l10n.profile_settings_secPrivacy),
          _Card(
            child: Column(
              children: [
                UiSwitchRow(
                  key: const ValueKey('settings-hide-kg'),
                  label: l10n.profile_settings_hideKg,
                  subtitle: l10n.profile_settings_shareNote,
                  value: ref.watch(hideWeightOnShareProvider),
                  onChanged: (v) {
                    final container = ProviderScope.containerOf(context);
                    unawaited(() async {
                      await container
                          .read(hideWeightOnShareProvider.notifier)
                          .set(v);
                      await pushSharePrivacyToMemberships(
                        container,
                        hideWeight: v,
                      );
                    }());
                  },
                ),
                UiSwitchRow(
                  key: const ValueKey('settings-blur-photos'),
                  label: l10n.profile_settings_blurPhotos,
                  subtitle: l10n.profile_settings_shareNote,
                  value: ref.watch(blurPhotosOnShareProvider),
                  divider: signedIn,
                  onChanged: (v) {
                    final container = ProviderScope.containerOf(context);
                    unawaited(() async {
                      await container
                          .read(blurPhotosOnShareProvider.notifier)
                          .set(v);
                      await pushSharePrivacyToMemberships(
                        container,
                        blur: v,
                      );
                    }());
                  },
                ),
                if (signedIn)
                  UiRow(
                    key: const ValueKey('settings-blocked'),
                    leading: const OurneyIcon(name: 'user-minus', flat: true),
                    title: l10n.profile_settings_blocked,
                    subtitle: _sub(context, l10n.profile_settings_blockedSub),
                    divider: false,
                    onPressed: () => context.push(SafetyPaths.blocked),
                  ),
              ],
            ),
          ),
          const SizedBox(height: UiSpace.lg),
          UiListHeading(title: l10n.profile_settings_secInfo),
          _Card(
            child: Column(
              children: [
                if (signedIn)
                  UiRow(
                    key: const ValueKey('settings-feature-requests'),
                    leading: const OurneyIcon(name: 'sparkle', flat: true),
                    title: l10n.profile_settings_featureRequests,
                    subtitle: _sub(
                      context,
                      l10n.profile_settings_featureRequestsSub,
                    ),
                    onPressed: () => context.push(AppRoutes.feedback),
                  ),
                UiRow(
                  key: const ValueKey('settings-eula'),
                  leading: const OurneyIcon(name: 'gavel', flat: true),
                  title: l10n.profile_settings_eula,
                  onPressed: () => context.push(SafetyPaths.eula),
                ),
                UiRow(
                  key: const ValueKey('settings-privacy-policy'),
                  leading: const OurneyIcon(name: 'lock', flat: true),
                  title: l10n.profile_settings_privacyPolicy,
                  onPressed: () => context.push(SafetyPaths.privacy),
                ),
                UiRow(
                  key: const ValueKey('settings-contact'),
                  leading: const OurneyIcon(name: 'mail', flat: true),
                  title: l10n.profile_settings_contact,
                  onPressed: () => context.push(SafetyPaths.contact),
                ),
                const _VersionRow(),
              ],
            ),
          ),
          if (signedIn) ...[
            const SizedBox(height: UiSpace.xl),
            UiButton.secondary(
              key: const ValueKey('settings-signout'),
              label: l10n.profile_settings_signOut,
              glyph: const OurneyIcon(name: 'logout', flat: true),
              onPressed: () => confirmSignOut(context, ref),
            ),
            const SizedBox(height: UiSpace.md),
            UiTextAction(
              key: const ValueKey('settings-delete'),
              label: l10n.profile_settings_delete,
              color: context.ui.danger,
              onPressed: () {
                OurneyHaptics.warning();
                unawaited(DeleteAccountDialog.show(context));
              },
            ),
          ],
          const SizedBox(height: UiSpace.xl),
        ],
      ),
    );
  }

  static Widget _sub(BuildContext context, String text) => Text(
    text,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: UiText.body(size: 12, height: 1.4, color: context.ui.inkMuted),
  );
}

/// One flat group card: no hard shadow, hairline dividers between rows.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => UiCard(
    radius: UiRadius.card,
    shadowOffset: 0,
    padding: const EdgeInsets.symmetric(horizontal: UiSpace.md),
    child: child,
  );
}

/// A segmented control inside a card, under a small eyebrow label.
class _PickerRow extends StatelessWidget {
  const _PickerRow({required this.eyebrow, required this.child});

  final String eyebrow;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: BoxDecoration(
      border: Border(
        bottom: BorderSide(color: context.ui.ink.withValues(alpha: 0.12)),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiEyebrow(eyebrow),
        const SizedBox(height: UiSpace.sm),
        child,
      ],
    ),
  );
}

/// Read-only "Signed in with" row: the account's email or phone number.
class _SignedInRow extends ConsumerWidget {
  const _SignedInRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ProfileL10n.of(context);
    // Rebuild when the account changes.
    ref.watch(currentUserIdProvider);
    final String? id;
    try {
      id = ref.watch(authRepositoryProvider).signInIdentifier;
    } on Object {
      return const SizedBox.shrink();
    }
    if (id == null) return const SizedBox.shrink();
    final isEmail = id.contains('@');
    final displayId = isEmail
        ? id
        : formatPhoneForDisplay(toE164Vietnam(id) ?? id);
    return MergeSemantics(
      child: UiRow(
        key: const ValueKey('settings-account-id'),
        leading: OurneyIcon(
          name: isEmail ? 'mail' : 'phone',
          flat: true,
        ),
        title: l10n.profile_settings_signedInWith,
        subtitle: Text(
          displayId,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: UiText.body(
            size: 13,
            height: 1.4,
            color: context.ui.inkMuted,
          ),
        ),
      ),
    );
  }
}

/// Security row (`Settings -> Bảo mật`): shows "Đặt mật khẩu" vs "Đổi mật khẩu"
/// for email accounts (backed by `hasPasswordProvider`), or a read-only SMS
/// explanation row for phone-only accounts.
class _PasswordRow extends ConsumerWidget {
  const _PasswordRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ProfileL10n.of(context);
    ref.watch(currentUserIdProvider);
    final String? id;
    try {
      id = ref.watch(authRepositoryProvider).signInIdentifier;
    } on Object {
      return const SizedBox.shrink();
    }
    if (id == null) return const SizedBox.shrink();
    final email = id;
    final isEmail = email.contains('@');
    if (!isEmail) {
      return MergeSemantics(
        child: UiRow(
          key: const ValueKey('settings-password'),
          leading: const OurneyIcon(name: 'lock', flat: true),
          title: l10n.profile_settings_passwordPhoneOnly,
          subtitle: SettingsScreen._sub(
            context,
            l10n.profile_settings_passwordPhoneOnlySub,
          ),
          divider: false,
        ),
      );
    }
    final hasPassword = ref.watch(hasPasswordProvider);
    return UiRow(
      key: const ValueKey('settings-password'),
      leading: const OurneyIcon(name: 'lock', flat: true),
      title: hasPassword
          ? l10n.profile_settings_changePassword
          : l10n.profile_settings_setPassword,
      subtitle: SettingsScreen._sub(
        context,
        hasPassword
            ? l10n.profile_settings_changePasswordSub
            : l10n.profile_settings_setPasswordSub,
      ),
      divider: false,
      onPressed: () => unawaited(
        PasswordSheet.show(
          context,
          email: email,
          mode: hasPassword
              ? PasswordSheetMode.change
              : PasswordSheetMode.set,
        ),
      ),
    );
  }
}

/// App version and build, read once from the platform (empty when the
/// platform channel is not available, e.g. in tests).
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = ref.watch(packageInfoProvider) ?? await readUpdatePackageInfo();
  if (info == null) return '';
  return info.buildNumber.isEmpty
      ? info.version
      : '${info.version} (${info.buildNumber})';
});

class _VersionRow extends ConsumerWidget {
  const _VersionRow();

  Future<void> _handleManualCheck(BuildContext context, WidgetRef ref) async {
    if (ref.read(appUpdateControllerProvider).isChecking) return;
    OurneyHaptics.selection();
    final l10n = ProfileL10n.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (ref.read(playDistributionProvider)) {
      final opened = await ref
          .read(appUpdateControllerProvider.notifier)
          .launchUpdate();
      if (!opened && context.mounted) {
        showUiToast(
          context,
          l10n.profile_settings_versionCheckFailed,
          messenger: messenger,
        );
      }
      return;
    }
    await ref
        .read(appUpdateControllerProvider.notifier)
        .refresh(manual: true);
    if (!context.mounted) return;
    final next = ref.read(appUpdateControllerProvider);
    if (next.urgency == UpdateUrgency.forced) return;
    final nextManifest = next.manifest;
    if (next.showSettingsBadge && nextManifest != null) {
      unawaited(
        showSoftUpdateSheet(
          context,
          fromSettings: true,
          version: nextManifest.latest,
        ),
      );
      return;
    }
    if (next.checkFailed) {
      showUiToast(
        context,
        l10n.profile_settings_versionCheckFailed,
        messenger: messenger,
      );
      return;
    }
    showUiToast(
      context,
      l10n.profile_settings_versionUpToDate,
      messenger: messenger,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ProfileL10n.of(context);
    final ui = context.ui;
    final version = ref.watch(appVersionProvider).asData?.value ?? '';
    final updateState = ref.watch(appUpdateControllerProvider);
    final manifest = updateState.manifest;

    if (updateState.showSettingsBadge && manifest != null) {
      final installedLabel =
          updateState.installedVersion?.precedence ?? version;
      final latestLabel = manifest.latest.precedence;
      return MergeSemantics(
        child: UiRow(
          key: const ValueKey('settings-version'),
          leading: const OurneyIcon(name: 'sparkle', size: 22),
          title: installedLabel.isEmpty
              ? l10n.profile_settings_version
              : l10n.profile_settings_versionValue(installedLabel),
          subtitle: Text(
            l10n.profile_settings_versionUpdateBadge(latestLabel),
            key: const ValueKey('settings-version-badge'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: UiText.body(
              size: 12,
              weight: FontWeight.w700,
              height: 1.4,
              color: ui.timeCue,
            ),
          ),
          divider: false,
          onPressed: () => unawaited(
            showSoftUpdateSheet(
              context,
              fromSettings: true,
              version: manifest.latest,
            ),
          ),
        ),
      );
    }

    return MergeSemantics(
      child: UiRow(
        key: const ValueKey('settings-version'),
        leading: const OurneyIcon(name: 'info', flat: true),
        title: l10n.profile_settings_version,
        divider: false,
        showChevron: false,
        onPressed: () => unawaited(_handleManualCheck(context, ref)),
        trailing: version.isEmpty
            ? null
            : Text(
                version,
                style: UiText.body(
                  size: 14,
                  height: 1.4,
                  color: ui.inkMuted,
                ),
              ),
      ),
    );
  }
}

/// `.theme-segmented`: Sáng / Tối / Theo máy.
class _ThemePicker extends ConsumerWidget {
  const _ThemePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ProfileL10n.of(context);
    return Semantics(
      container: true,
      label: l10n.profile_settings_themeLabel,
      child: UiSegmented<ThemeMode>(
        value: ref.watch(themeModeProvider),
        onChanged: (m) =>
            unawaited(ref.read(themeModeProvider.notifier).set(m)),
        segments: [
          UiSegment(
            key: const ValueKey('settings-theme-light'),
            value: ThemeMode.light,
            label: l10n.profile_settings_themeLight,
          ),
          UiSegment(
            key: const ValueKey('settings-theme-dark'),
            value: ThemeMode.dark,
            label: l10n.profile_settings_themeDark,
          ),
          UiSegment(
            key: const ValueKey('settings-theme-system'),
            value: ThemeMode.system,
            label: l10n.profile_settings_themeSystem,
          ),
        ],
      ),
    );
  }
}

/// Việt / English; writes [localeOverrideProvider].
class _LanguagePicker extends ConsumerWidget {
  const _LanguagePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ProfileL10n.of(context);
    final override = ref.watch(localeOverrideProvider);
    final code =
        override?.languageCode ?? Localizations.localeOf(context).languageCode;
    return Semantics(
      container: true,
      label: l10n.profile_settings_languageEyebrow,
      child: UiSegmented<String>(
        value: code == 'en' ? 'en' : 'vi',
        onChanged: (c) =>
            unawaited(ref.read(localeOverrideProvider.notifier).set(Locale(c))),
        segments: [
          UiSegment(
            key: const ValueKey('settings-lang-vi'),
            value: 'vi',
            label: l10n.profile_settings_langVi,
          ),
          UiSegment(
            key: const ValueKey('settings-lang-en'),
            value: 'en',
            label: l10n.profile_settings_langEn,
          ),
        ],
      ),
    );
  }
}

/// `.app-icon-picker`: 8 Ourney V2 icon variants rendered inside a [UiCard]
/// grid with bundled `180x180` previews, localized names (vi/en), current
/// selection badge, 48dp touch targets, and platform channel switching.
/// Gracefully hidden on platforms without launcher icon support.
class _AppIconPicker extends ConsumerWidget {
  const _AppIconPicker();

  static String _labelFor(ProfileL10n l10n, String id) => switch (id) {
    'default' => l10n.profile_settings_iconDefault,
    'yellow' => l10n.profile_settings_iconYellow,
    'green' => l10n.profile_settings_iconGreen,
    'coral' => l10n.profile_settings_iconCoral,
    'violet' => l10n.profile_settings_iconViolet,
    'sky' => l10n.profile_settings_iconSky,
    'dark' => l10n.profile_settings_iconDark,
    'minimal' => l10n.profile_settings_iconMinimal,
    _ => id,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref.watch(appIconSwitcherProvider).supported;
    if (!supported) return const SizedBox.shrink();

    final l10n = ProfileL10n.of(context);
    final ui = context.ui;
    final boldText = MediaQuery.boldTextOf(context);
    final selected = ref.watch(appIconProvider);

    return Padding(
      padding: const EdgeInsets.only(top: UiSpace.md),
      child: UiCard(
        key: const ValueKey('settings-app-icons'),
        radius: UiRadius.card,
        shadowOffset: UiShadow.small,
        padding: const EdgeInsets.all(UiSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.profile_settings_appIcon,
              style: UiText.body(
                size: 14,
                weight: FontWeight.w700,
                color: ui.ink,
              ),
            ),
            const SizedBox(height: UiSpace.xs),
            Text(
              l10n.profile_settings_appIconNote,
              key: const ValueKey('settings-app-icon-note'),
              style: UiText.body(size: 12, height: 1.4, color: ui.inkMuted),
            ),
            const SizedBox(height: UiSpace.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth < 230 ? 2 : 4;
                const spacing = UiSpace.sm;
                final rawWidth =
                    (constraints.maxWidth - spacing * (cols - 1)) / cols;
                final itemWidth = rawWidth < UiSize.tap ? UiSize.tap : rawWidth;
                return Wrap(
                  spacing: spacing,
                  runSpacing: UiSpace.md,
                  children: [
                    for (final (index, variant)
                        in AppIconController.variants.indexed)
                      Builder(
                        builder: (context) {
                          final id = variant.id;
                          final isSelected = id == selected;
                          final label = _labelFor(l10n, id);
                          return Semantics(
                            sortKey: OrdinalSortKey(index.toDouble()),
                            child: UiPressable(
                              key: ValueKey('settings-icon-$id'),
                              selected: isSelected,
                              semanticLabel: l10n.profile_settings_iconSemantic(
                                label,
                              ),
                              excludeChildSemantics: true,
                              minSize: const Size(UiSize.tap, UiSize.tap),
                              borderRadius: BorderRadius.circular(
                                UiRadius.menu,
                              ),
                              onPressed: () async {
                                OurneyHaptics.selection();
                                final applied = await ref
                                    .read(appIconProvider.notifier)
                                    .set(id);
                                if (!applied && context.mounted) {
                                  showUiToast(
                                    context,
                                    l10n.profile_settings_iconChangeError,
                                  );
                                }
                              },
                              child: SizedBox(
                                width: itemWidth,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: isSelected
                                                  ? ui.focus
                                                  : ui.outline,
                                              width: isSelected
                                                  ? 3
                                                  : UiBorder.standard,
                                            ),
                                            boxShadow: isSelected
                                                ? ui.hardShadow(2)
                                                : null,
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              11,
                                            ),
                                            child: Image.asset(
                                              variant.previewAsset,
                                              width: 52,
                                              height: 52,
                                              fit: BoxFit.cover,
                                              cacheWidth: 180,
                                              filterQuality:
                                                  FilterQuality.medium,
                                              excludeFromSemantics: true,
                                            ),
                                          ),
                                        ),
                                        if (isSelected)
                                          PositionedDirectional(
                                            top: -6,
                                            end: -6,
                                            child: Container(
                                              key: const ValueKey(
                                                'settings-icon-check',
                                              ),
                                              width: 22,
                                              height: 22,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: ui.ink,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: ui.surface,
                                                  width: UiBorder.thin,
                                                ),
                                              ),
                                              child: OurneyIcon(
                                                name: 'check',
                                                size: 12,
                                                flat: true,
                                                color: ui.surface,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      label,
                                      textAlign: TextAlign.center,
                                      style: UiText.body(
                                        size: 11,
                                        height: 1.3,
                                        weight: isSelected || boldText
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isSelected ? ui.ink : ui.inkSoft,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
