import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/features/groups/data/groups_providers.dart';
import 'package:ourney/features/onboarding/onboarding_providers.dart';

import '../features/groups/groups_fakes.dart' as groups;
import '../features/profile/fakes.dart';
import 'test_helpers.dart';

const _link = 'https://ourney.tech/j/abcd1234?source=pair';
const _destination = '/join/abcd1234?source=pair';
const _context =
    'Sign in to review your invitation and choose whether to join the journey.';
const _leave = 'Continue without the invitation';

void coldLaunch(WidgetTester tester, String route) {
  tester.platformDispatcher.defaultRouteNameTestValue = route;
  addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
}

Future<void> tap(WidgetTester tester, Finder control) async {
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> sendCode(WidgetTester tester) async {
  await tester.enterText(byKey('auth-email'), 'alice@example.com');
  await tap(tester, byKey('auth-send'));
  expect(byKey('auth-step-code'), findsOneWidget);
}

void main() {
  testWidgets('cold invite survives OTP and profile setup, requires Join, '
      'and offers the deferred quiz when creating a journey', (tester) async {
    coldLaunch(tester, _link);
    final auth = RecordingAuthRepository();
    final profiles = FakeProfileRepository();
    final invites = groups.FakeGroupInviteRepository(
      preview: groups.groupPreview(),
    );
    final memberships = groups.FakeGroupRepository();
    final c = await pumpOurneyApp(
      tester,
      config: testBackendConfig,
      auth: auth,
      onboarded: false,
      eulaAccepted: false,
      locale: const Locale('en'),
      overrides: [
        profileRepositoryProvider.overrideWithValue(profiles),
        groupInviteRepositoryProvider.overrideWithValue(invites),
        groupRepositoryProvider.overrideWithValue(memberships),
        journeyRepositoryProvider.overrideWithValue(
          groups.FakeJourneyRepository(journeys: [groups.groupJourney()]),
        ),
        checkInRepositoryProvider.overrideWithValue(
          groups.FakeCheckInRepository(),
        ),
      ],
    );
    final router = c.read(routerProvider);
    void expectGate(String path) {
      expect(router.state.uri.path, path);
      expect(router.state.uri.queryParameters['from'], _destination);
      expect(
        invites.calls.where((call) => call.startsWith('preview:')),
        isEmpty,
      );
      expect(memberships.calls, isEmpty);
      expect(find.text('Hoi IELTS'), findsNothing);
      expect(find.text('ABCD1234'), findsNothing);
    }

    expectGate(AppRoutes.onboarding);
    expect(find.text('You’re invited to a journey'), findsOneWidget);
    expect(byKey('onboarding-quiz-0'), findsNothing);
    await tap(tester, find.text('Continue to invitation'));
    expectGate(AppRoutes.auth);
    expect(find.text(_context), findsOneWidget);
    expect(auth.recordedTerms, isEmpty);
    await tap(tester, byKey('auth-terms'));
    expect(router.state.uri.path, '/safety/eula');
    router.pop();
    await tester.pumpAndSettle();
    expectGate(AppRoutes.auth);
    await sendCode(tester);
    expectGate(AppRoutes.auth);
    expect(find.text(_context), findsOneWidget);
    await tester.enterText(byKey('auth-code'), '654321');
    await tester.pumpAndSettle();
    expectGate('/profile/setup');
    await tester.enterText(byKey('profile-display-name'), 'Alice');
    await tester.enterText(byKey('profile-username'), 'alice');
    await tap(tester, byKey('profile-save'));

    expect(auth.calls, [
      'sendOtp:alice@example.com',
      'verifyOtp:alice@example.com:654321',
    ]);
    expect(auth.recordedTerms, isNotEmpty);
    expect(router.state.uri.toString(), _destination);
    expect(invites.calls, contains('preview:ABCD1234'));
    expect(memberships.calls, isEmpty);
    expect(c.read(onboardingQuizProvider), isNull);
    expect(
      c.read(sharedPreferencesProvider).getBool(OnboardingComplete.prefsKey),
      isNull,
    );
    await tap(tester, byKey('groups-join-submit'));
    expect(memberships.calls, ['join:ABCD1234']);
    expect(location(c), '/groups/g1');

    router.go(AppRoutes.journeys);
    await tester.pumpAndSettle();
    await tap(tester, byKey('journeys-new'));
    await tap(tester, byKey('journeys-menu-new'));
    expect(byKey('onboarding-quiz-0'), findsOneWidget);
    expect(byKey('onboarding-have-account'), findsNothing);
    await tap(tester, byKey('onboarding-goal-english'));
    await tap(tester, byKey('onboarding-quiz-next'));
    await tap(tester, byKey('onboarding-who-group'));
    await tap(tester, byKey('onboarding-quiz-next'));
    await tap(tester, byKey('onboarding-reminder-21:30'));
    await tap(tester, byKey('onboarding-quiz-next'));
    expect(c.read(onboardingQuizProvider)?.reminder, '21:30');
    expect(location(c), AppRoutes.journeyNew);
    router.pop();
    await tester.pumpAndSettle();
    expect(location(c), AppRoutes.journeys);
  });

  for (final entry in ['ordinary', 'cancel at welcome', 'cancel at sign-in']) {
    testWidgets('$entry finishes ordinary sign-in without an invite', (
      tester,
    ) async {
      coldLaunch(tester, entry == 'ordinary' ? '/capture' : _link);
      final invites = groups.FakeGroupInviteRepository();
      final memberships = groups.FakeGroupRepository();
      final c = await pumpOurneyApp(
        tester,
        config: testBackendConfig,
        auth: RecordingAuthRepository(),
        onboarded: false,
        locale: const Locale('en'),
        overrides: [
          profileRepositoryProvider.overrideWithValue(
            FakeProfileRepository(aliceProfile),
          ),
          groupInviteRepositoryProvider.overrideWithValue(invites),
          groupRepositoryProvider.overrideWithValue(memberships),
        ],
      );
      if (entry == 'cancel at sign-in') {
        await tap(tester, find.text('Continue to invitation'));
        await sendCode(tester);
      }
      if (entry != 'ordinary') await tap(tester, find.text(_leave));
      expect(location(c), AppRoutes.onboarding);
      expect(find.text('Question 1/3'), findsOneWidget);
      expect(find.text('You’re invited to a journey'), findsNothing);
      await tap(tester, byKey('onboarding-skip'));
      expect(location(c), AppRoutes.auth);
      expect(find.text(_context), findsNothing);
      await sendCode(tester);
      await tester.enterText(byKey('auth-code'), '654321');
      await tester.pumpAndSettle();
      expect(location(c), AppRoutes.capture);
      expect(
        invites.calls.where((call) => call.startsWith('preview:')),
        isEmpty,
      );
      expect(memberships.calls, isEmpty);
    });
  }

  testWidgets(
    'malformed invite keeps the ordinary gates and shows the existing invalid-code outcome',
    (tester) async {
      coldLaunch(tester, 'ourney://join/SHORT');
      final invites = groups.FakeGroupInviteRepository();
      final c = await pumpOurneyApp(
        tester,
        config: testBackendConfig,
        auth: RecordingAuthRepository(),
        onboarded: false,
        locale: const Locale('en'),
        overrides: [
          profileRepositoryProvider.overrideWithValue(
            FakeProfileRepository(aliceProfile),
          ),
          groupInviteRepositoryProvider.overrideWithValue(invites),
        ],
      );
      expect(find.text('Question 1/3'), findsOneWidget);
      await tap(tester, byKey('onboarding-skip'));
      expect(find.text(_context), findsNothing);
      await sendCode(tester);
      await tester.enterText(byKey('auth-code'), '654321');
      await tester.pumpAndSettle();
      expect(location(c), '/join/SHORT');
      expect(byKey('groups-join-error'), findsOneWidget);
      expect(
        invites.calls.where((call) => call.startsWith('preview:')),
        isEmpty,
      );
    },
  );

  testWidgets('onboarded recipient can leave a valid invite at sign-in', (
    tester,
  ) async {
    coldLaunch(tester, _link);
    final auth = RecordingAuthRepository();
    final c = await pumpBackendApp(
      tester,
      auth: auth,
      profiles: FakeProfileRepository(aliceProfile),
    );
    expect(
      c.read(routerProvider).state.uri.queryParameters['from'],
      _destination,
    );
    expect(
      find.text(
        'Đăng nhập để xem lời mời và quyết định có tham gia hành trình hay không.',
      ),
      findsOneWidget,
    );
    await tap(tester, find.text('Tiếp tục mà không dùng lời mời'));
    expect(location(c), AppRoutes.auth);
    await sendCode(tester);
    await tester.enterText(byKey('auth-code'), '654321');
    await tester.pumpAndSettle();
    expect(location(c), AppRoutes.capture);
  });

  testWidgets('switching accounts leaves a pushed join preview', (
    tester,
  ) async {
    final auth = RecordingAuthRepository(userId: 'u1');
    final memberships = groups.FakeGroupRepository();
    final c = await pumpOurneyApp(
      tester,
      config: testBackendConfig,
      auth: auth,
      overrides: [
        profileRepositoryProvider.overrideWithValue(
          FakeProfileRepository(aliceProfile),
        ),
        groupRepositoryProvider.overrideWithValue(memberships),
        groupInviteRepositoryProvider.overrideWithValue(
          groups.FakeGroupInviteRepository(preview: groups.groupPreview()),
        ),
      ],
    );
    final router = c.read(routerProvider);
    unawaited(router.push<void>(_destination));
    await tester.pumpAndSettle();
    expect(byKey('groups-join-submit'), findsOneWidget);
    auth.emit('u2');
    await tester.pumpAndSettle();
    expect(location(c), AppRoutes.capture);
    expect(byKey('groups-join-submit'), findsNothing);
    expect(memberships.calls, isEmpty);
  });

  for (final nextAccount in [null, 'u2']) {
    testWidgets(
      'account change to $nextAccount discards the invite during setup',
      (tester) async {
        coldLaunch(tester, _link);
        final auth = RecordingAuthRepository(userId: 'u1');
        final c = await pumpBackendApp(tester, auth: auth);
        expect(c.read(routerProvider).state.uri.path, '/profile/setup');
        expect(
          c.read(routerProvider).state.uri.queryParameters['from'],
          _destination,
        );
        auth.emit(nextAccount);
        await tester.pumpAndSettle();
        expect(
          c.read(routerProvider).state.uri.queryParameters.containsKey('from'),
          isFalse,
        );
        expect(
          c.read(routerProvider).state.uri.path,
          nextAccount == null ? '/auth' : '/profile/setup',
        );
      },
    );
  }
}
