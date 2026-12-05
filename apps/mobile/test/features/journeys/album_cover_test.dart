import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';

Finder key(String value) => find.byKey(ValueKey(value));

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'preview, cancel, save, use latest and fall back when the cover disappears',
    (tester) async {
      final j = testJourney(status: JourneyStatus.ended);
      final first = testCheckIn(j.id, testToday.addDays(-7));
      final latest = testCheckIn(j.id, testToday);
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([first, latest]),
      );
      final coverKey = (memberId: 'u1', journeyId: j.id);
      final prefs = h.container.read(sharedPreferencesProvider);
      Future<void> openPreview() async {
        await h.go(tester, JourneysPaths.day(j.id, first.localDate));
        await tap(tester, key('album-cover-open'));
        expect(find.text('Bìa album trên máy này'), findsOneWidget);
      }

      Future<void> shelf() async {
        await h.go(tester, AppRoutes.journeys);
        await tap(tester, key('hub-segment-shelf'));
      }

      String shelfPhoto() => tester
          .widget<JourneyPhoto>(
            find.descendant(
              of: key('journey-card-${j.id}'),
              matching: find.byType(JourneyPhoto),
            ),
          )
          .checkIn
          .id;
      await openPreview();
      await tap(tester, find.text('Hủy'));
      expect(prefs.getString(shelfCoverPrefKey(coverKey)), isNull);
      await openPreview();
      await tap(tester, key('album-cover-save'));
      expect(prefs.getString(shelfCoverPrefKey(coverKey)), first.id);
      expect(isPerJourneyAccountPrefKey(shelfCoverPrefKey(coverKey)), isTrue);
      h.container.invalidate(shelfCoverIdProvider(coverKey));
      expect(h.container.read(shelfCoverIdProvider(coverKey)), first.id);
      await shelf();
      expect(shelfPhoto(), first.id);
      final newer = testCheckIn(j.id, testToday, hour: 9);
      h.checkIns.replaceAll([newer, first, latest]);
      await tester.pumpAndSettle();
      expect(shelfPhoto(), first.id);
      h.checkIns.replaceAll([newer, latest]);
      await tester.pumpAndSettle();
      expect(shelfPhoto(), newer.id);
      h.checkIns.replaceAll([first, newer, latest]);
      await tester.pumpAndSettle();
      await openPreview();
      await tap(tester, key('album-cover-auto'));
      expect(prefs.getString(shelfCoverPrefKey(coverKey)), isNull);
      await shelf();
      expect(shelfPhoto(), newer.id);
    },
  );

  testWidgets('a group member cannot change the private album cover', (
    tester,
  ) async {
    final j = testJourney(kind: JourneyKind.group, ownerId: 'another-owner');
    final first = testCheckIn(j.id, testToday);
    await pumpJourneys(
      tester,
      journeys: FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j, role: MemberRole.member)},
      ),
      checkIns: FakeCheckInRepository([first]),
      location: JourneysPaths.day(j.id, first.localDate),
    );
    expect(key('journey-day-viewer'), findsOneWidget);
    expect(key('album-cover-open'), findsNothing);
  });
}
