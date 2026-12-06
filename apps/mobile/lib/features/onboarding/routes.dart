import 'package:go_router/go_router.dart';

import '../../app/app_routes.dart';
import '../../app/redirect.dart';
import '../../ui/ui.dart';
import 'onboarding_screen.dart';

/// Onboarding (FR-A3): at most 3 pages, no permission prompts.
///
/// Contract (lib/features/README.md): keep exporting
/// `List<RouteBase> onboardingRoutes`; top-level paths must start with
/// `/onboarding`. Full-screen (outside the tab shell).
///
/// The router sends every location here until onboarding is complete.
/// The quiz records completion. Continuing a journey invitation defers it
/// for this session. In either case the router owns the next gate and target.
final List<RouteBase> onboardingRoutes = [
  GoRoute(
    path: AppRoutes.onboarding,
    pageBuilder: (context, state) => buildUiPage<void>(
      state: state,
      context: context,
      kind: UiPageTransition.fadeThrough,
      child: OnboardingScreen(invited: isJourneyInvite(safeFrom(state.uri))),
    ),
  ),
];
