import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/groups/data/groups_providers.dart';
import 'package:ourney/features/profile/settings_providers.dart';
import 'package:ourney/features/profile/share_privacy_sync.dart';
import 'package:ourney/features/social/data/social_providers.dart';
import 'package:ourney/features/social/social_paths.dart';
import 'package:ourney_core/ourney_core.dart';

import '../groups/groups_fakes.dart'
    show FakeGroupInviteRepository, groupInvitation, groupJourney;
import '../journeys/journeys_fakes.dart' show FakeJourneyRepository;
import 'social_fakes.dart';

void main() {
  for (final blur in [false, true]) {
    testWidgets('Activity accepts once and applies blur=$blur after a retry', (
      tester,
    ) async {
      final invites = FakeGroupInviteRepository(
        invitations: [groupInvitation('i1')],
      );
      final journeys = FakeJourneyRepository(journeys: [groupJourney(id: 'g1')])
        ..prefError = const OurneyException(OurneyErrorCode.offline);
      final router = await pumpSocial(
        tester,
        location: SocialPaths.inbox,
        overrides: [
          groupInviteRepositoryProvider.overrideWithValue(invites),
          journeyRepositoryProvider.overrideWithValue(journeys),
        ],
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('inbox-screen'))),
      );
      await container.read(blurPhotosOnShareProvider.notifier).set(blur);
      await tester.tap(
        find.byKey(const ValueKey('inbox-group-invite-join-i1')),
      );
      await tester.pump();
      await tester.pump();
      expect(router.routeInformationProvider.value.uri.path, '/groups/g1');
      expect(invites.invitations, isEmpty);
      expect(
        pendingSharePrivacy(container),
        blur ? {'g1': (hide: false, blur: true)} : isEmpty,
      );
      journeys.prefError = null;
      await healSharePrivacy(container);
      expect(
        journeys.prefUpdates,
        blur ? [(id: 'g1', hideMetric: null, blurMedia: true)] : isEmpty,
      );
      expect(invites.calls.where((call) => call == 'accept:i1'), hasLength(1));
      expect(pendingSharePrivacy(container), isEmpty);
    });
  }
  testWidgets('pending group invitation shows Join / Skip in Activity', (
    tester,
  ) async {
    final invites = FakeGroupInviteRepository(
      invitations: [groupInvitation('i1')],
    );
    final router = await pumpSocial(
      tester,
      location: SocialPaths.inbox,
      overrides: [groupInviteRepositoryProvider.overrideWithValue(invites)],
    );
    expect(find.text('Ha invited you to Hoi IELTS'), findsOneWidget);
    expect(find.text('5 of 10 members'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inbox-group-invite-skip-i1')));
    await tester.pumpAndSettle();
    expect(invites.calls, contains('decline:i1'));
    expect(find.byKey(const ValueKey('inbox-group-invite-i1')), findsNothing);
    expect(router.state.uri.path, SocialPaths.inbox);
  });

  testWidgets('Join accepts the invitation and opens the group', (
    tester,
  ) async {
    final invites = FakeGroupInviteRepository(
      invitations: [groupInvitation('i1')],
    );
    final router = await pumpSocial(
      tester,
      location: SocialPaths.inbox,
      overrides: [groupInviteRepositoryProvider.overrideWithValue(invites)],
    );
    await tester.tap(find.byKey(const ValueKey('inbox-group-invite-join-i1')));
    await tester.pump();
    await tester.pump();
    expect(invites.calls, contains('accept:i1'));
    expect(router.routeInformationProvider.value.uri.path, '/groups/g1');
  });

  for (final action in ['join', 'skip']) {
    testWidgets('$action refreshes a stale invitation and its inbox count', (
      tester,
    ) async {
      final other = groupInvitation('i2');
      final invites = FakeGroupInviteRepository(
        invitations: [groupInvitation('i1'), other],
      );
      final router = await pumpSocial(
        tester,
        location: SocialPaths.inbox,
        locale: Locale(action == 'join' ? 'en' : 'vi'),
        overrides: [
          groupInviteRepositoryProvider.overrideWithValue(invites),
          rawInboxCountsProvider.overrideWith(
            (ref) => Stream.value(
              InboxCounts(
                friendRequests: 0,
                publicRequests: 0,
                newShares: 0,
                unreadMessages: 0,
                consentRequests: 0,
                groupInvitations: invites.invitations.length,
              ),
            ),
          ),
        ],
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('inbox-screen'))),
      );
      int pendingCount() =>
          container.read(inboxCountsProvider).requireValue.groupInvitations;
      expect(pendingCount(), 2);

      // The inviter revokes i1 after the recipient has opened Activity.
      const gone = GroupException.of(OurneyErrorCode.notFound);
      final refresh = Completer<void>();
      invites
        ..invitations = [other]
        ..acceptError = gone
        ..declineError = gone
        ..pendingGate = refresh;
      await tester.tap(find.byKey(ValueKey('inbox-group-invite-$action-i1')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          action == 'join'
              ? 'This group invitation is no longer available.'
              : 'Lời mời vào nhóm này không còn hiệu lực.',
        ),
        findsOneWidget,
      );
      expect(router.state.uri.path, SocialPaths.inbox);
      expect(find.byKey(const ValueKey('inbox-group-invite-i1')), findsNothing);
      expect(invites.calls, [
        'pending',
        action == 'join' ? 'accept:i1' : 'decline:i1',
        'pending',
      ]);
      expect(pendingCount(), 1);

      // Other invitations can still be acted on during the slow refresh.
      invites.declineError = null;
      await tester.tap(
        find.byKey(const ValueKey('inbox-group-invite-skip-i2')),
      );
      await tester.pump();
      refresh.complete();
      await tester.pumpAndSettle();
      expect(invites.calls, contains('decline:i2'));
      expect(find.byKey(const ValueKey('inbox-group-invite-i2')), findsNothing);
      expect(pendingCount(), 0);
    });
  }

  testWidgets('an offline Join leaves the invitation available for retry', (
    tester,
  ) async {
    final invites = FakeGroupInviteRepository(
      invitations: [groupInvitation('i1')],
    )..acceptError = const GroupException.of(OurneyErrorCode.offline);
    final router = await pumpSocial(
      tester,
      location: SocialPaths.inbox,
      overrides: [groupInviteRepositoryProvider.overrideWithValue(invites)],
    );
    final join = find.byKey(const ValueKey('inbox-group-invite-join-i1'));
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(
      find.text("You're offline. Ourney will sync when you're back online."),
      findsOneWidget,
    );
    expect(router.state.uri.path, SocialPaths.inbox);
    expect(invites.calls, ['pending', 'accept:i1']);

    invites.acceptError = null;
    await tester.tap(join);
    await tester.pump();
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.path, '/groups/g1');
    expect(invites.calls.where((call) => call == 'accept:i1'), hasLength(2));
  });

  testWidgets('without a group invite backend the feed is unchanged', (
    tester,
  ) async {
    await pumpSocial(tester, location: SocialPaths.inbox);
    expect(find.byKey(const ValueKey('inbox-screen')), findsOneWidget);
    expect(find.textContaining('invited you to'), findsNothing);
  });
}
