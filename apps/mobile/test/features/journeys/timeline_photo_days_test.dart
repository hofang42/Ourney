import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/data/group_daily_checkins_provider.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/domain/journey_time.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/ui/ui.dart' show UiMonthHeader;
import 'package:ourney_core/ourney_core.dart';

import 'journeys_fakes.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  for (final (skin, language) in [
    (PersonaSkinId.quietTransformer, 'vi'),
    (PersonaSkinId.aestheticFlexer, 'en'),
  ]) {
    testWidgets('12 uncaptioned photos in 18 months: ${skin.name}, $language', (
      tester,
    ) async {
      final journey = testJourney(
        startDate: const LocalDate(2025, 5, 7),
        durationDays: null,
        templateId: TemplateId.custom,
      ).copyWith(layout: skin);
      const offsets = [0, 1, 55, 56, 111, 168, 223, 224, 279, 334, 390, 391];
      final photos = [
        for (final offset in offsets)
          testCheckIn(journey.id, journey.startDate.addDays(offset)),
      ];
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository(photos),
        location: AppRoutes.journey(journey.id),
        locale: Locale(language),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final index = h.container.read(journeyTimelineIndexProvider(journey.id))!;
      expect(index.progress.elapsedDays, 528);
      expect(index.months, hasLength(18));
      expect(index.months.where((m) => m.photos == 0), hasLength(10));
      expect(index.recent.days, hasLength(16));
      expect(index.recent.days.where((day) => day.canOpen), isEmpty);
      expect(index.photoDays.map((d) => d.cover), photos.reversed);

      final mode = _key('timeline-mode-photo-days');
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(mode, 200, scrollable: scrollable);
      await tester.tap(mode);
      await tester.pumpAndSettle();
      expect(
        find.text(language == 'vi' ? 'Ngày có ảnh' : 'Photo days'),
        findsOneWidget,
      );
      expect(find.byType(UiMonthHeader), findsNothing);
      final newest = _key('photo-day-${photos.last.localDate}');
      expect(newest.hitTestable(), findsOneWidget);
      expect(find.text(language == 'vi' ? '1 ảnh' : '1 photo'), findsWidgets);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      // A second capture syncs to the foundation day while the list is open.
      // Its UTC date is the previous day; the journey-local date is unchanged.
      final foundation = photos.first.localDate;
      final extra = testCheckIn(journey.id, foundation, hour: -1);
      h.checkIns.replaceAll([...photos, extra]);
      await tester.pumpAndSettle();
      final row = _key('photo-day-$foundation');
      await tester.scrollUntilVisible(row, 220, scrollable: scrollable);
      await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
      await tester.pumpAndSettle();
      final fullDate = MaterialLocalizations.of(tester.element(row))
          .formatFullDate(displayDate(foundation));
      final count = language == 'vi' ? '2 ảnh' : '2 photos';
      final button = tester.getSemantics(
        find.bySemanticsLabel('$fullDate, $count'),
      );
      expect(button.flagsCollection.isButton, isTrue);
      expect(button.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(
        find.descendant(of: row, matching: find.text(fullDate)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text(count)),
        findsOneWidget,
      );
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      final position = tester.state<ScrollableState>(scrollable).position;
      final offset = position.pixels;
      final cover = tester
          .widget<JourneyPhoto>(
            find.descendant(of: row, matching: find.byType(JourneyPhoto)),
          )
          .checkIn;
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        h.location,
        JourneysPaths.day(journey.id, foundation, photoId: cover.id),
      );
      expect(
        tester.widget<JourneyPhoto>(_key('journey-day-photo')).checkIn.id,
        cover.id,
      );
      expect(find.text('2/2'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(offset, 1),
      );
      expect(
        tester.getSemantics(mode).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      h.checkIns.replaceAll([]);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      expect(newest, findsNothing);
      expect(
        find.text(
          language == 'vi'
              ? 'Ảnh check-in sẽ ở đây.'
              : 'Your check-in photos will appear here.',
        ),
        findsOneWidget,
      );
      final month = _key('timeline-mode-month');
      await tester.tap(month);
      await tester.pumpAndSettle();
      expect(find.byType(UiMonthHeader), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Back keeps the selected photo day in place after newer days sync',
    (tester) async {
      final journey = testJourney(
        startDate: testToday.addDays(-120),
        durationDays: null,
      );
      final photos = [
        for (var i = 0; i < 40; i++)
          testCheckIn(journey.id, journey.startDate.addDays(i)),
      ];
      final selected = photos[8];
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository(photos),
        location: AppRoutes.journey(journey.id),
      );
      tester.view.physicalSize = const Size(360, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final scrollable = find.byType(Scrollable).first;
      final mode = _key('timeline-mode-photo-days');
      await tester.scrollUntilVisible(mode, 200, scrollable: scrollable);
      await tester.tap(mode);
      await tester.pumpAndSettle();
      final row = _key('photo-day-${selected.localDate}');
      await tester.scrollUntilVisible(row, 320, scrollable: scrollable);
      await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(row).dy;
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        tester.widget<JourneyPhoto>(_key('journey-day-photo')).checkIn.id,
        selected.id,
      );
      final arrivals = [
        for (var i = 60; i < 74; i++)
          testCheckIn(journey.id, journey.startDate.addDays(i)),
      ];
      h.checkIns.replaceAll([...photos, ...arrivals]);
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(row.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(row).dy, closeTo(top, 1));
      expect(
        tester.getSemantics(mode).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      // Reopening the restored row must still reach the same photo.
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        tester.widget<JourneyPhoto>(_key('journey-day-photo')).checkIn.id,
        selected.id,
      );
      h.checkIns.replaceAll([
        ...photos.where((photo) => photo.id != selected.id),
        ...arrivals,
      ]);
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(row, findsNothing);
      final newest = _key('photo-day-${arrivals.last.localDate}');
      await tester.scrollUntilVisible(newest, -320, scrollable: scrollable);
      expect(newest, findsOneWidget);
    },
  );

  testWidgets('month and photo days count visible photos from both authors', (
    tester,
  ) async {
    final journey = testJourney(
      kind: JourneyKind.group,
      maxMembers: 2,
      startDate: testToday.addDays(-60),
      durationDays: null,
    );
    final date = testToday.addDays(-7);
    final own = testCheckIn(journey.id, date);
    final partner = testCheckIn(journey.id, date, userId: 'u2', hour: 3);
    final older = testCheckIn(journey.id, date, userId: 'u2', hour: 1);
    final earlier = testCheckIn(journey.id, date.addDays(-8), userId: 'u2');
    final earlierSecond = testCheckIn(
      journey.id,
      earlier.localDate,
      userId: 'u2',
      hour: 1,
    );
    final hidden = testCheckIn(journey.id, date.addDays(-9), userId: 'u2');
    final pending = testCheckIn(
      journey.id,
      date.addDays(-10),
      userId: 'u2',
      uploaded: false,
    );
    final future = testCheckIn(journey.id, testToday.addDays(1));
    final outside = testCheckIn(journey.id, journey.startDate.addDays(-1));
    final couple = GroupDailySnapshot.build(
      journey: journey,
      allCheckIns: [
        own,
        partner,
        older,
        earlier,
        earlierSecond,
        hidden,
        pending,
      ],
      members: const [
        MemberToday(userId: 'u2', displayName: 'An', role: MemberRole.member),
        MemberToday(userId: 'u1', displayName: 'Mai', role: MemberRole.owner),
      ],
      myUserId: 'u1',
      hiddenCheckInIds: {hidden.id},
    );
    final h = await pumpJourneys(
      tester,
      journeys: FakeJourneyRepository(
        journeys: [journey],
        memberships: {journey.id: testMembership(journey)},
      ),
      checkIns: FakeCheckInRepository([own, future, outside]),
      location: AppRoutes.journey(journey.id),
      extraOverrides: [
        groupDailySnapshotProvider(journey).overrideWithValue(couple),
      ],
    );
    final index = h.container.read(journeyTimelineIndexProvider(journey.id))!;
    expect(index.photoDays, [
      (date: date, cover: partner, count: 3),
      (date: earlier.localDate, cover: earlier, count: 2),
    ]);
    final month = index.months.last;
    expect(month.photos, 5);
    expect(month.covers, [earlier, own]);
    expect(index.summary.frames, 1);
    expect(index.summary.done, 1);

    final mode = _key('timeline-mode-month');
    await tester.scrollUntilVisible(
      mode,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(mode);
    await tester.pumpAndSettle();
    expect(find.text('2/16 ngày · 5 ảnh'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('2 trên 16 ngày đã check-in, 5 ảnh')),
      findsOneWidget,
    );
  });
}
