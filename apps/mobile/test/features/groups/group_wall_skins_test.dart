import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/data_providers.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../data/data_test_helpers.dart' as data;
import 'groups_fakes.dart';

/// The six Figma group walls on a 320dp phone at 1.35x text, light and dark.
void main() {
  const skins = <String, TemplateId>{
    'quiet': TemplateId.weightLoss,
    'squad': TemplateId.englishDaily,
    'memory': TemplateId.travel,
    'couple': TemplateId.custom, // custom + 2 members = couple skin
    'flexer': TemplateId.workout30,
    'minimal': TemplateId.custom,
  };

  for (final dark in [false, true]) {
    for (final e in skins.entries) {
      testWidgets('${dark ? 'dark' : 'light'}: ${e.key} wall', (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final g = groupJourney(
          title: 'Một nhóm có cái tên khá là dài',
          templateId: e.value,
          maxMembers: e.key == 'couple' ? 2 : 10,
        );
        final annToday = testCheckIn('g1', testToday, userId: 'u2');
        await pumpGroups(
          tester,
          location: '/groups/g1',
          locale: const Locale('vi'),
          journeys: FakeJourneyRepository(
            journeys: [g],
            memberships: {'g1': groupMembership(g)},
          ),
          checkIns: FakeCheckInRepository([annToday]),
          groups: FakeGroupRepository(
            today: {
              'g1': [
                memberToday(me, 'Minh', role: MemberRole.owner),
                memberToday('u2', 'Ann', today: annToday, streak: 5),
                memberToday('u3', 'Bao'),
              ],
            },
          ),
        );
        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('group-member-photo-u2')),
          findsOneWidget,
        );
        // The couple wall only has two halves.
        expect(
          find.byKey(const ValueKey('group-member-u3')),
          e.key == 'couple' ? findsNothing : findsOneWidget,
        );
        switch (e.key) {
          case 'squad':
            expect(
              find.text('1/3 ĐÃ CHECK-IN'),
              findsNothing,
            ); // U10: one bar only
            expect(
              find.text('1/3 ĐÃ ĐIỂM DANH'),
              findsNothing,
            );
            expect(find.text('BAO · CHƯA CHỤP'), findsOneWidget);
          case 'quiet':
            expect(find.text('Nhóm hôm nay.'), findsOneWidget);
            expect(find.text('Chưa chụp'), findsNWidgets(2));
            expect(find.text('Xem ảnh'), findsOneWidget);
            await tester.tap(
              find.byKey(const ValueKey('group-quiet-toggle-u2')),
            );
            await tester.pumpAndSettle();
            expect(find.text('Ẩn ảnh'), findsOneWidget);
          case 'memory':
            expect(find.text('HÔM NAY · 1/3 ĐÃ CÓ KHUNG'), findsOneWidget);
            expect(find.text('BAO · CHƯA CÓ KHUNG'), findsOneWidget);
          case 'couple':
            expect(find.text('Hôm nay của hai đứa'), findsOneWidget);
            expect(find.textContaining('đang chờ'), findsOneWidget);
          case 'flexer':
            expect(find.text('1/3 ĐÃ CHẠY'), findsOneWidget);
            expect(find.text('CHƯA CHẠY'), findsNWidgets(2));
          case 'minimal':
            expect(find.text('1/3 ĐÃ XONG'), findsOneWidget);
            expect(find.text('CHƯA'), findsNWidgets(2));
        }
      });
    }
  }

  testWidgets(
    'couple wall opens the tapped photo, respects hide, and returns to the wall',
    (tester) async {
      final g = groupJourney(templateId: TemplateId.custom, maxMembers: 2);
      final mine = testCheckIn('g1', testToday, hour: 2);
      final early = testCheckIn('g1', testToday, userId: 'u2', hour: 3);
      final partner = testCheckIn('g1', testToday, userId: 'u2', hour: 4);
      final remote = data.FakeRemoteApi(userId: me)
        ..tables['check_ins'] = [
          for (final photo in [early, partner])
            {
              'id': photo.id,
              'journey_id': g.id,
              'user_id': photo.userId,
              'updated_at': testNow.toIso8601String(),
            },
        ];
      final layer = data.supabaseLayer(
        db: data.memoryDb(),
        media: data.tempDir(),
        clock: data.TestClock(testNow),
        remote: remote,
      );
      final h = await pumpGroups(
        tester,
        overrides: [dataLayerProvider.overrideWithValue(layer)],
        location: '/groups/g1',
        journeys: FakeJourneyRepository(
          journeys: [g],
          memberships: {'g1': groupMembership(g)},
        ),
        checkIns: FakeCheckInRepository([mine, early, partner]),
        groups: FakeGroupRepository(
          today: {
            'g1': [
              memberToday(me, 'Minh', role: MemberRole.owner, today: mine),
              memberToday('u2', 'An', today: partner),
            ],
          },
        ),
      );
      final open = find.bySemanticsLabel('Open photo by An');
      expect(open, findsOneWidget);
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final current = find.byKey(const ValueKey('journey-day-photo'));
      expect(tester.widget<JourneyPhoto>(current).checkIn.id, partner.id);
      expect(find.byKey(ValueKey(partner.id)), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(h.location, '/groups/g1');
      expect(open, findsOneWidget);

      // An address can point to an older visible post on the same day.
      await h.go(tester, '/journey/g1/day/$testToday?photo=${early.id}');
      expect(tester.widget<JourneyPhoto>(current).checkIn.id, early.id);
      h.container.read(hiddenCheckInIdsProvider.notifier).hide(early.id);
      await tester.pumpAndSettle();
      expect(current, findsNothing);
      expect(
        find.byKey(const ValueKey('day-target-unavailable')),
        findsOneWidget,
      );

      await h.go(tester, '/groups/g1');
      await tester.tap(open);
      await tester.pumpAndSettle();
      h.groups.setToday('g1', [memberToday('u2', 'An', today: partner)]);
      await tester.pumpAndSettle();
      expect(current, findsNothing);
      expect(find.byKey(const ValueKey('day-target-unavailable')), findsOneWidget);
      h.groups.setToday('g1', [
        memberToday(me, 'Minh', role: MemberRole.owner, today: mine),
        memberToday('u2', 'An', today: partner),
      ]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      h.container.read(hiddenCheckInIdsProvider.notifier).hide(partner.id);
      await tester.pumpAndSettle();
      expect(open, findsNothing);
      await h.go(tester, '/journey/g1/day/$testToday?photo=${partner.id}');
      expect(
        find.byKey(const ValueKey('day-target-unavailable')),
        findsOneWidget,
      );
      expect(current, findsNothing);
    },
  );

  // C-B8: every skin offers the member menu (remove / report / block).
  for (final e in skins.entries) {
    testWidgets('${e.key} wall: owner gets the member menu (C-B8)', (
      tester,
    ) async {
      final g = groupJourney(
        templateId: e.value,
        maxMembers: e.key == 'couple' ? 2 : 10,
      );
      await pumpGroups(
        tester,
        location: '/groups/g1',
        journeys: FakeJourneyRepository(
          journeys: [g],
          memberships: {'g1': groupMembership(g)},
        ),
        checkIns: FakeCheckInRepository(),
        groups: FakeGroupRepository(
          today: {
            'g1': [
              memberToday(me, 'Minh', role: MemberRole.owner),
              memberToday('u2', 'Ann'),
            ],
          },
        ),
      );
      expect(
        find.byKey(const ValueKey('group-member-menu-u2')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('group-member-menu-$me')), findsNothing);
    });
  }

  // C-B10: a hidden photo of today must not show yesterday's photo as today's.
  for (final key in ['memory', 'couple', 'flexer', 'minimal']) {
    testWidgets(
      '$key wall: hidden photo is not replaced by an old one (C-B10)',
      (tester) async {
        final g = groupJourney(
          templateId: skins[key]!,
          maxMembers: key == 'couple' ? 2 : 10,
        );
        final old = testCheckIn('g1', testToday.addDays(-1), userId: 'u2');
        final today = testCheckIn('g1', testToday, userId: 'u2');
        final h = await pumpGroups(
          tester,
          location: '/groups/g1',
          journeys: FakeJourneyRepository(
            journeys: [g],
            memberships: {'g1': groupMembership(g)},
          ),
          checkIns: FakeCheckInRepository([old, today]),
          groups: FakeGroupRepository(
            today: {
              'g1': [
                memberToday(me, 'Minh', role: MemberRole.owner),
                memberToday('u2', 'Ann', today: today),
              ],
            },
          ),
        );
        expect(find.byKey(ValueKey('groups-reactions-${today.id}')), findsOne);
        h.container.read(hiddenCheckInIdsProvider.notifier).hide(today.id);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('groups-reactions-${old.id}')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey('groups-reactions-${today.id}')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('group-member-photo-u2')),
          findsNothing,
        );
      },
    );
  }

  testWidgets('flexer wall: non-running workout in VI shows ĐÃ TẬP / CHƯA TẬP (UX-24)', (
    tester,
  ) async {
    final g = groupJourney(
      templateId: TemplateId.workout30,
    ).copyWith(dna: const {'sport': 'gym', 'measure': 'min'});
    final annToday = testCheckIn('g1', testToday, userId: 'u2');
    await pumpGroups(
      tester,
      location: '/groups/g1',
      locale: const Locale('vi'),
      journeys: FakeJourneyRepository(
        journeys: [g],
        memberships: {'g1': groupMembership(g)},
      ),
      checkIns: FakeCheckInRepository([annToday]),
      groups: FakeGroupRepository(
        today: {
          'g1': [
            memberToday(me, 'Minh', role: MemberRole.owner),
            memberToday('u2', 'Ann', today: annToday, streak: 5),
            memberToday('u3', 'Bao'),
          ],
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1/3 ĐÃ TẬP'), findsOneWidget);
    expect(find.text('CHƯA TẬP'), findsNWidgets(2));
    expect(find.text('1/3 ĐÃ CHẠY'), findsNothing);
  });
}
