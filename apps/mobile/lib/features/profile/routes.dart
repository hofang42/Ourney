import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../app/navigator_keys.dart';
import '../../app/providers.dart';
import '../../app/redirect.dart' show safeFrom;
import '../../ui/motion.dart' show uiPage;
import 'profile_edit_screen.dart';
import 'profile_screen.dart';
import 'profile_setup_screen.dart';
import 'settings_screen.dart';

export 'profile_screen.dart' show profileEditPath, profileSetupPath;

/// Profile (FR-A2, FR-A4, FR-A5).
///
/// * `/profile` — view, settings links, sign out, delete account.
/// * `/profile/edit` — edit username / display name / avatar.
/// * `/profile/setup?from=<path>` — first-sign-in setup, opened by the auth
///   flow; continues to `from` (or `/capture`) when saved.
///
/// Contract (lib/features/README.md): keep exporting
/// `List<RouteBase> profileRoutes`. The root `/profile` is the Profile tab of the bottom-bar shell; `edit` and
/// `setup` cover it full-screen.
final List<RouteBase> profileRoutes = [
  GoRoute(
    path: AppRoutes.profile,
    builder: (context, state) => const ProfileScreen(),
    routes: [
      GoRoute(
        path: 'edit',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: uiPage(
          (context, state) => const _BackendOnly(ProfileEditScreen()),
        ),
      ),
      GoRoute(
        path: 'settings',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: uiPage((context, state) => const SettingsScreen()),
      ),
      GoRoute(
        path: 'setup',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: uiPage(
          (context, state) =>
              _BackendOnly(ProfileSetupScreen(from: safeFrom(state.uri))),
        ),
      ),
    ],
  ),
];

/// Local-only mode has no account: show the guest profile instead.
class _BackendOnly extends ConsumerWidget {
  const _BackendOnly(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(appConfigProvider).localOnly
      ? const ProfileScreen(showBackButton: true)
      : child;
}
