import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/groups/ui/group_photo.dart';
import 'package:ourney/features/groups/ui/group_safety_hooks.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import 'groups_fakes.dart';

Finder keyed(String key) => find.byKey(ValueKey(key));

void main() {
  for (final progress in [false, true]) {
    testWidgets('Squad overview and member sheets respect progress=$progress', (
      tester,
    ) async {
      final journey = groupJourney().copyWith(
        dna: progress ? const {'cadence': 'progress'} : const {},
      );
      final shot = testCheckIn('g1', testToday, userId: 'u2');
      final reports = <String?>[];
      final h = await pumpGroups(
        tester,
        journeys: FakeJourneyRepository(journeys: [journey]),
        groups: FakeGroupRepository(
          today: {
            'g1': [
              memberToday(me, 'Linh', streak: 3),
              memberToday('u2', 'An', today: shot, streak: 5),
            ],
          },
        ),
        hooks: GroupSafetyHooks(
          onReport: (
            context, {
            required userId,
            required displayName,
            checkInId,
          }) async => reports.add(checkInId),
          onBlock: (context, {required userId, required displayName}) async {},
        ),
      );
      final daily = progress ? findsNothing : findsOneWidget;
      expect(find.text('Today'), daily);
      expect(find.text('1/2 checked in'), daily);
      expect(find.text('not yet'), daily);
      if (progress) {
        expect(find.bySemanticsLabel('Linh'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('checked in|not yet|Open today')),
          findsNothing,
        );
      }

      await tester.tap(keyed('squad-member-u2'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Checked in at'), daily);
      expect(find.text('5-day streak'), daily);
      expect(keyed('squad-member-block'), findsOneWidget);
      await tester.tap(keyed('squad-member-report'));
      await tester.pumpAndSettle();
      expect(reports, [shot.id]);

      await tester.tap(keyed('squad-member-u1'));
      await tester.pumpAndSettle();
      expect(find.text('3-day streak'), daily);
      expect(find.text('Not checked in yet today'), daily);
      expect(
        find.text(progress ? 'Add a photo' : 'Check in now'),
        findsOneWidget,
      );
      await tester.tap(keyed('squad-member-checkin'));
      await tester.pumpAndSettle();
      expect(h.location, '/capture?journeyId=g1');
    });
  }

  testWidgets(
    'mixed cadences keep the daily card in Today and the progress card with its cadence',
    (tester) async {
      final daily = groupJourney(id: 'daily', title: 'Walk');
      final occasional = groupJourney(
        id: 'trip',
        title: 'Trip',
      ).copyWith(dna: const {'cadence': 'progress'});
      final h = await pumpGroups(
        tester,
        journeys: FakeJourneyRepository(journeys: [occasional, daily]),
        groups: FakeGroupRepository(
          today: {
            'daily': [memberToday(me, 'An')],
            'trip': [memberToday(me, 'An'), memberToday('u2', 'Lan')],
          },
        ),
      );
      final headingsAndTitles = [
        'Today',
        'Walk',
        'When there’s progress',
        'Trip',
      ].map((label) => tester.getTopLeft(find.text(label)).dy).toList();
      expect(headingsAndTitles, orderedEquals([...headingsAndTitles]..sort()));
      expect(
        find.bySemanticsLabel('Open squad: Trip, 2 members'),
        findsOneWidget,
      );
      expect(find.text('0/1 checked in'), findsOneWidget);
      await tester.tap(find.text('Trip'));
      await tester.pumpAndSettle();
      expect(h.location, '/groups/trip');
    },
  );

  testWidgets(
    'progress wall keeps a visible older photo at full opacity and removes it after a report or block',
    (tester) async {
      final journey = groupJourney().copyWith(
        dna: const {'cadence': 'progress'},
      );
      final shot = testCheckIn('g1', testToday.addDays(-3), userId: 'u2');
      final h = await pumpGroups(
        tester,
        location: '/groups/g1',
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {'g1': groupMembership(journey)},
        ),
        groups: FakeGroupRepository(
          today: {
            'g1': [memberToday('u2', 'Lan')],
          },
        ),
        checkIns: FakeCheckInRepository([shot]),
      );
      final photo = keyed('group-member-photo-u2');
      expect(tester.widget<GroupPhoto>(photo).checkIn.id, shot.id);
      expect(tester.widget<GroupPhoto>(photo).dimmed, isFalse);
      expect(keyed('groups-reactions-${shot.id}'), findsOneWidget);
      h.container.read(hiddenCheckInIdsProvider.notifier).hide(shot.id);
      await tester.pumpAndSettle();
      expect(photo, findsNothing);
      expect(keyed('groups-reactions-${shot.id}'), findsNothing);
      expect(keyed('group-member-u2'), findsOneWidget);
      await h.safety.block('u2');
      await tester.pumpAndSettle();
      expect(keyed('group-member-u2'), findsNothing);
    },
  );

  for (final (skin, template) in [
    ('squad', TemplateId.englishDaily),
    ('quiet', TemplateId.weightLoss),
    ('memory', TemplateId.travel),
    ('couple', TemplateId.custom),
    ('flexer', TemplateId.workout30),
    ('minimal', TemplateId.custom),
  ]) {
    testWidgets(
      '$skin progress wall shows members and photos without attendance',
      (tester) async {
        final j = groupJourney(
          templateId: template,
          maxMembers: skin == 'couple' ? 2 : 10,
        ).copyWith(dna: const {'cadence': 'progress'});
        final shot = testCheckIn('g1', testToday, userId: 'u2');
        final h = await pumpGroups(
          tester,
          location: '/groups/g1',
          locale: const Locale('vi'),
          journeys: FakeJourneyRepository(
            journeys: [j],
            memberships: {'g1': groupMembership(j)},
          ),
          groups: FakeGroupRepository(
            today: {
              'g1': [
                memberToday(me, 'An', streak: 3),
                memberToday('u2', 'Lan', today: shot, streak: 5),
              ],
            },
          ),
          checkIns: FakeCheckInRepository([shot]),
        );
        expect(find.text('Thành viên'), findsOneWidget);
        expect(find.byType(UiProgressBar), findsNothing);
        expect(keyed('group-member-streak-u2'), findsNothing);
        expect(
          find.bySemanticsLabel(
            RegExp('hôm nay|chuỗi|đang chờ|chưa chụp|/7', caseSensitive: false),
          ),
          findsNothing,
        );
        final mePosition = tester.getTopLeft(keyed('group-member-u1'));
        final otherPosition = tester.getTopLeft(keyed('group-member-u2'));
        expect(
          mePosition.dy < otherPosition.dy || mePosition.dx < otherPosition.dx,
          isTrue,
        );
        expect(keyed('group-member-photo-u2'), findsOneWidget);
        expect(keyed('group-member-menu-u2'), findsOneWidget);
        if (skin == 'quiet') {
          await tester.tap(keyed('group-quiet-toggle-u2'));
          await tester.pumpAndSettle();
          expect(find.text('Ẩn ảnh'), findsOneWidget);
        } else {
          expect(keyed('groups-reactions-${shot.id}'), findsOneWidget);
        }
        if (skin == 'couple') {
          expect(find.bySemanticsLabel('Mở ảnh của Lan'), findsOneWidget);
        } else {
          expect(find.bySemanticsLabel('Ảnh của Lan'), findsOneWidget);
        }
        h.container.read(hiddenCheckInIdsProvider.notifier).hide(shot.id);
        await tester.pumpAndSettle();
        expect(keyed('group-member-photo-u2'), findsNothing);
        expect(keyed('groups-reactions-${shot.id}'), findsNothing);
        expect(keyed('group-member-menu-u2'), findsOneWidget);
      },
    );
  }
}
