import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ourney_core/ourney_core.dart' show OnboardingQuiz;

import '../../app/app_routes.dart';
import '../../app/providers.dart';
import '../../app/redirect.dart' show AuthStatus, safeFrom;
import '../../ui/ui.dart';
import 'l10n/generated/onboarding_localizations.dart';
import 'onboarding_providers.dart';
import 'onboarding_quiz.dart';

/// First-run onboarding: a journey invitation or the usual three questions.
/// Every question has "Skip"; finishing or skipping the quiz calls
/// `onboardingCompleteProvider.notifier.complete()` and the router redirect
/// then moves on by itself.
///
/// No permission prompts here: camera and notification access are requested
/// in context by the camera and reminders features.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({this.invited = false, super.key});

  final bool invited;

  static const pageCount = OnboardingQuizStage.questionCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (invited) {
      final l10n = OnboardingL10n.of(context);
      return UiScaffold(
        key: const ValueKey('onboarding-invite'),
        child: Column(
          children: [
            UiEmptyState(
              glyph: const OurneyIcon(name: 'squad', size: 40),
              title: l10n.onboarding_inviteTitle,
              body: l10n.onboarding_inviteBody,
              actionLabel: l10n.onboarding_inviteContinue,
              actionKey: const ValueKey('onboarding-invite-continue'),
              primaryAction: true,
              onAction: ref.read(inviteQuizDeferralProvider.notifier).defer,
            ),
            UiTextAction(
              label: l10n.onboarding_leaveInvite,
              onPressed: () => context.go(AppRoutes.onboarding),
            ),
          ],
        ),
      );
    }
    final ui = context.ui;
    final width = MediaQuery.sizeOf(context).width;
    // V2 side padding is 24dp; compact phones keep the 16dp gutter.
    final gutter = width < 360 ? UiSpace.gutter(width) : 24.0;

    Future<void> finish(OnboardingQuiz? quiz) async {
      final router = GoRouter.of(context);
      final entry = router.state.uri;
      final pushed = router.canPop();
      unawaited(UiHaptics.success());
      if (quiz != null) {
        // Local save is immediate; the server copy is best effort.
        unawaited(ref.read(onboardingQuizProvider.notifier).save(quiz));
      }
      await ref.read(onboardingCompleteProvider.notifier).complete();
      // The journey hub pushes Create over its own route. A router refresh
      // rechecks the hub underneath, so also replace the pushed quiz page.
      if (pushed && context.mounted && router.state.uri == entry) {
        unawaited(router.pushReplacement(safeFrom(entry) ?? AppRoutes.capture));
      }
    }

    return Scaffold(
      key: const ValueKey('onboarding-screen'),
      backgroundColor: ui.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: UiSpace.maxContent(width)),
            child: OnboardingQuizStage(
              onDone: finish,
              gutter: gutter,
              showSignIn:
                  !ref.watch(appConfigProvider).localOnly &&
                  (!ref.watch(inviteQuizDeferralProvider) ||
                      ref.watch(authStatusProvider) == AuthStatus.signedOut),
            ),
          ),
        ),
      ),
    );
  }
}
