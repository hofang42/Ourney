import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../sharing/sharing_fakes.dart' show FakeSharingRepository;
import 'journeys_fakes.dart';

/// Repository whose streams fail like the A3 placeholders (not wired yet).
class _NotWiredJourneyRepository extends FakeJourneyRepository {
  @override
  Stream<List<Journey>> watchActive() => Stream.error(UnimplementedError());
}

class _FailingJourneyRepository extends FakeJourneyRepository {
  @override
  Stream<List<Journey>> watchActive() =>
      Stream.error(const OurneyException(OurneyErrorCode.offline));
}

/// The hub's + opens the add menu; "New journey" starts the create flow.
Future<void> _addJourney(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('journeys-new')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('journeys-menu-new')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'upcoming journeys stay discoverable without counting as due today',
    (tester) async {
      final j = testJourney(id: 'planned', startDate: testToday.addDays(4));
      final daily = testJourney(id: 'today');
      var now = testNow;
      final h = await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(journeys: [j, daily]),
        checkIns: FakeCheckInRepository([testCheckIn(daily.id, testToday)]),
        extraOverrides: [journeysNowProvider.overrideWith((_) => now)],
      );
      expect(find.byKey(const ValueKey('journeys-all-done')), findsOneWidget);
      expect(find.byKey(ValueKey('journeys-today-${j.id}')), findsNothing);
      final futureCard = find.byKey(ValueKey('journey-card-${j.id}'));
      await tester.scrollUntilVisible(
        futureCard,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: futureCard,
          matching: find.textContaining('Starts '),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(futureCard);
      await tester.tap(futureCard);
      await tester.pumpAndSettle();
      expect(h.location, AppRoutes.journey(j.id));
      await h.go(tester, AppRoutes.journeys);
      // The fixture uses Vietnam time. 17:00 UTC is the next local day.
      now = DateTime.utc(
        j.startDate.year,
        j.startDate.month,
        j.startDate.day,
      ).subtract(const Duration(hours: 7));
      h.checkIns.replaceAll([testCheckIn(daily.id, j.startDate)]);
      h.container.invalidate(journeysNowProvider);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('journeys-today-${j.id}')), findsOneWidget);
    },
  );
  testWidgets(
    'progress photos stay optional before and after the daily check-in',
    (tester) async {
      final site = testJourney(
        id: 'site',
        title: 'Site log',
        durationDays: null,
      ).copyWith(dna: {'cadence': 'progress'});
      final daily = testJourney();
      final older = testCheckIn(site.id, testToday.addDays(-3));
      final later = testCheckIn(site.id, testToday.addDays(-3), hour: 4);
      final h = await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [site, daily],
          memberships: {
            site.id: testMembership(site),
            daily.id: testMembership(daily),
          },
        ),
        checkIns: FakeCheckInRepository([older, later]),
      );
      expect(
        find.byKey(ValueKey('journeys-today-${daily.id}')),
        findsOneWidget,
      );
      final card = find.byKey(const ValueKey('journey-card-site'));
      expect(
        find.descendant(of: card, matching: find.textContaining('2 photos')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.textContaining('Last photo:')),
        findsOneWidget,
      );
      h.checkIns.replaceAll([older, later, testCheckIn(daily.id, testToday)]);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journeys-all-done')), findsOneWidget);
      final add = find.byKey(const ValueKey('add-progress-photo-site'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(Uri.parse(h.location).queryParameters['journeyId'], site.id);
    },
  );

  group('Journeys tab (FR-B3/B6)', () {
    testWidgets('day-zero hub offers creating the first journey', (
      tester,
    ) async {
      final h = await pumpJourneys(tester, locale: const Locale('en'));

      expect(find.byKey(const ValueKey('journeys-empty')), findsOneWidget);
      expect(find.text('Start your first journey'), findsOneWidget);
      expect(find.byKey(const ValueKey('journeys-new')), findsNothing);

      await tester.tap(find.text('Start your first journey'));
      await tester.pumpAndSettle();
      expect(h.location, AppRoutes.journeyNew);
      expect(
        find.byKey(const ValueKey('journeys-template-picker')),
        findsOneWidget,
      );
    });

    testWidgets('rows show day N/M and today status; Today card; shelf', (
      tester,
    ) async {
      final active = testJourney();
      final open = testJourney(
        id: 'j2',
        title: 'Đọc sách',
        templateId: TemplateId.travel,
        durationDays: null,
      );
      final ended = testJourney(
        id: 'j3',
        title: 'Old one',
        status: JourneyStatus.ended,
      );
      await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [active, open, ended],
          memberships: {
            for (final j in [active, open, ended]) j.id: testMembership(j),
          },
        ),
        checkIns: FakeCheckInRepository([
          testCheckIn('j1', const LocalDate(2026, 10, 15)),
          testCheckIn('j1', testToday),
          // Same calendar day as j1's 2026-10-15 check-in: Hub counts distinct
          // local dates across active journeys (2, not 3).
          testCheckIn('j2', const LocalDate(2026, 10, 15)),
        ]),
      );

      expect(find.text('Active · 2'), findsOneWidget);
      expect(find.text('Shelf'), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-card-j1')), findsOneWidget);
      expect(find.byType(UiJourneyStripRow), findsNWidgets(2));
      expect(find.textContaining('Workout · Day 7 of 14'), findsOneWidget);
      expect(find.textContaining('Travel · Day 7 ·'), findsOneWidget);
      final j2 = tester.widget<UiJourneyStripRow>(
        find.byKey(const ValueKey('journey-card-j2')),
      );
      expect(j2.today.image, isNull);
      expect(j2.semanticLabel, contains('Not yet, 1 photo in the last 6 days'));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('journey-card-j2'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('journey-card-j1'))).dy,
        ),
      );
      expect(find.byType(UiStreakHero), findsOneWidget);
      expect(find.text('2 days logged'), findsOneWidget);
      expect(find.text('3 days logged'), findsNothing);
      final hero = tester.widget<UiStreakHero>(find.byType(UiStreakHero));
      expect(
        hero.semanticLabel,
        "2 days logged. 1 journey still needs today's photo, 2-day streak",
      );
      expect(hero.semanticLabel, isNot(contains('.,')));
      expect(hero.semanticLabel, isNot(contains('..')));
      // Profile and inbox moved to dock tabs.
      expect(find.byKey(const ValueKey('profile-entry')), findsNothing);
      // j2 has no photo today: it leads the Today card.
      expect(find.byKey(const ValueKey('journeys-today-j2')), findsOneWidget);
      expect(find.text("1 journey still needs today's photo."), findsOneWidget);
      expect(find.byKey(const ValueKey('journeys-new')), findsOneWidget);

      // Ended journeys live on the shelf.
      expect(find.byKey(const ValueKey('journey-card-j3')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('hub-segment-shelf')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journey-card-j3')), findsOneWidget);
      expect(find.text('Ended'), findsOneWidget);
    });

    testWidgets('tapping a card opens the journey', (tester) async {
      final j = testJourney();
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
      );
      await tester.tap(find.byKey(const ValueKey('journey-card-j1')));
      await tester.pumpAndSettle();
      expect(h.location, AppRoutes.journey('j1'));
      expect(find.byKey(const ValueKey('journey-detail')), findsOneWidget);
    });

    testWidgets('strip summary: none on day 1, singular day on day 2', (
      tester,
    ) async {
      final day1 = testJourney(startDate: testToday);
      final day2 = testJourney(
        id: 'j2',
        title: 'Đọc sách',
        startDate: testToday.addDays(-1),
      );
      await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [day1, day2],
          memberships: {
            for (final j in [day1, day2]) j.id: testMembership(j),
          },
        ),
        checkIns: FakeCheckInRepository([
          testCheckIn('j2', testToday.addDays(-1)),
        ]),
      );

      final row1 = tester.widget<UiJourneyStripRow>(
        find.byKey(const ValueKey('journey-card-j1')),
      );
      expect(row1.past, isEmpty);
      expect(row1.emptyHint, 'Your first photo goes here.');
      expect(row1.semanticLabel, isNot(contains('in the last')));
      final row2 = tester.widget<UiJourneyStripRow>(
        find.byKey(const ValueKey('journey-card-j2')),
      );
      expect(row2.semanticLabel, contains('1 photo in the last day'));
      expect(row2.semanticLabel, isNot(contains('1 days')));
    });

    testWidgets('day-1 hint hides once today is done', (tester) async {
      final j = testJourney(startDate: testToday);
      await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([testCheckIn('j1', testToday)]),
      );

      final row = tester.widget<UiJourneyStripRow>(
        find.byKey(const ValueKey('journey-card-j1')),
      );
      expect(row.today.image, isNotNull);
      expect(row.emptyHint, isNull);
      expect(find.text('Your first photo goes here.'), findsNothing);
    });

    testWidgets('journey card: whole card is a labelled button >= 48dp', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final j = testJourney();
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
      );
      final card = find.byKey(const ValueKey('journey-card-j1'));
      final button = find.descendant(
        of: card,
        matching: find.byType(UiPressable),
      );
      final data = tester.getSemantics(button.first).getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.label, contains(j.title));
      expect(data.label, contains('0 ảnh trong 6 ngày qua'));
      expect(tester.getSize(card).height, greaterThanOrEqualTo(48));
      // Tap the top-right corner, nowhere near the title text.
      final r = tester.getRect(card);
      await tester.tapAt(Offset(r.right - 6, r.top + 6));
      await tester.pumpAndSettle();
      expect(h.location, AppRoutes.journey('j1'));
      handle.dispose();
    });

    testWidgets(
      '/journeys?segment=shared opens the Hub on the Shared segment and re-selects after switching to Active (DE-18)',
      (tester) async {
        final j = testJourney();
        final h = await pumpJourneys(
          tester,
          config: testBackendConfig,
          userId: 'u1',
          locale: const Locale('en'),
          location: '${AppRoutes.journeys}?segment=shared',
          journeys: FakeJourneyRepository(
            journeys: [j],
            memberships: {j.id: testMembership(j)},
          ),
          extraOverrides: [
            sharingRepositoryProvider.overrideWithValue(
              FakeSharingRepository(),
            ),
          ],
        );
        expect(
          find.byKey(const ValueKey('shared-with-me-empty')),
          findsOneWidget,
        );

        // Switching manually to Active clears `?segment=shared` so a second
        // navigation to `/journeys?segment=shared` from Inbox re-selects Shared.
        await tester.tap(find.byKey(const ValueKey('hub-segment-active')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('journey-card-j1')), findsOneWidget);
        expect(h.location, AppRoutes.journeys);

        await h.go(tester, '${AppRoutes.journeys}?segment=shared');
        expect(
          find.byKey(const ValueKey('shared-with-me-empty')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'zero-own-journeys user with shared journeys keeps Shared segment and segmented bar (DE-18)',
      (tester) async {
        const friend = PersonSummary(
          userId: 'u2',
          username: 'nam',
          displayName: 'Nam Tran',
        );
        final shared = SharedJourneySummary(
          journeyId: 'sh1',
          title: 'Da Lat Trip',
          emoji: '✈️',
          templateId: TemplateId.travel,
          kind: JourneyKind.solo,
          origin: JourneyOrigin.live,
          status: JourneyStatus.active,
          owner: friend,
          sharedBy: friend,
          sharedAt: DateTime.utc(2026, 10, 15),
          photoCount: 1,
          unseen: false,
          saved: false,
        );
        await pumpJourneys(
          tester,
          config: testBackendConfig,
          userId: 'u1',
          locale: const Locale('en'),
          journeys: FakeJourneyRepository(),
          extraOverrides: [
            sharingRepositoryProvider.overrideWithValue(
              FakeSharingRepository(sharedWithMe: [shared]),
            ),
          ],
        );
        expect(find.byKey(const ValueKey('journeys-empty')), findsNothing);
        expect(find.byKey(const ValueKey('shared-row-sh1')), findsOneWidget);

        // Switching to Active · 0 keeps the segmented bar so Shared remains reachable.
        await tester.ensureVisible(
          find.byKey(const ValueKey('hub-segment-active')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('hub-segment-active')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('journeys-empty')), findsNothing);
        expect(
          find.byKey(const ValueKey('hub-segment-shared')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('hub-segment-shared')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('hub-segment-shared')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('shared-row-sh1')), findsOneWidget);
      },
    );

    testWidgets('no cap: 3 running journeys still open create (FR-B3)', (
      tester,
    ) async {
      final journeys = [
        for (var i = 1; i <= 3; i++) testJourney(id: 'j$i', title: 'J$i'),
        testJourney(id: 'old', status: JourneyStatus.archived),
      ];
      final h = await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(journeys: journeys),
      );
      // Count only, no "x/3" cap (bug 3).
      expect(find.text('Active · 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hub-segment-shelf')));
      await tester.pumpAndSettle();
      expect(find.text('Archived'), findsOneWidget);

      await _addJourney(tester);
      expect(h.location, AppRoutes.journeyNew);
    });

    testWidgets('add menu floats over the hub without reflowing it (bug 1)', (
      tester,
    ) async {
      await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(journeys: [testJourney()]),
      );
      final greeting = find.byKey(const ValueKey('hub-greeting'));
      final before = tester.getTopLeft(greeting);
      await tester.tap(find.byKey(const ValueKey('journeys-new')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journeys-menu-new')), findsOneWidget);
      expect(tester.getTopLeft(greeting), before);

      await tester.tap(find.byKey(const ValueKey('ui-menu-barrier')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journeys-menu-new')), findsNothing);
    });

    testWidgets('data layer not wired: placeholder instead of a crash', (
      tester,
    ) async {
      await pumpJourneys(tester, journeys: _NotWiredJourneyRepository());
      expect(
        find.byKey(const ValueKey('placeholder-journeys')),
        findsOneWidget,
      );
    });

    testWidgets('load error shows a mapped message and retry', (tester) async {
      await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: _FailingJourneyRepository(),
      );
      expect(find.byKey(const ValueKey('journeys-error')), findsOneWidget);
      expect(find.text('could not load. try again?'), findsOneWidget);
      // An offline failure uses the offline state card.
      final card = tester.widget<UiStateCard>(
        find.byKey(const ValueKey('journeys-error')),
      );
      expect(card.kind, UiStateCardKind.offline);
    });

    testWidgets('expired fixed-term journey is ended: no Today card (B-B7)', (
      tester,
    ) async {
      // 7 days from 10-01 ended 10-07; the fake clock is 10-16.
      final j = testJourney(
        startDate: const LocalDate(2026, 10, 1),
        durationDays: 7,
      );
      final repo = FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j)},
      );
      await pumpJourneys(tester, locale: const Locale('en'), journeys: repo);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journeys-today-j1')), findsNothing);
      // Nothing runs, so the hub opens on the shelf, where it now sits.
      expect(find.byKey(const ValueKey('journey-card-j1')), findsOneWidget);
      // The owner's app closes it in the repository.
      expect(repo.calls, contains('end:j1'));
    });

    testWidgets('retry just the archive without hiding finished albums', (
      tester,
    ) async {
      final album = testJourney(status: JourneyStatus.ended);
      final archived = testJourney(
        id: 'saved',
        title: 'Old trip',
        status: JourneyStatus.ended,
      );
      final attempts = <StreamController<List<Journey>>>[];
      addTearDown(() async {
        for (final attempt in attempts) {
          await attempt.close();
        }
      });
      await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [album],
          memberships: {album.id: testMembership(album)},
        ),
        extraOverrides: [
          archivedJourneysProvider.overrideWith((ref) {
            final c = StreamController<List<Journey>>.broadcast();
            attempts.add(c);
            return c.stream;
          }),
        ],
      );
      attempts.single.addError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('journey-card-${album.id}')), findsOneWidget);
      final retry = find.descendant(
        of: find.byKey(const ValueKey('shelf-archive-error')),
        matching: find.text('Retry'),
      );
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(attempts, hasLength(2));
      attempts.last.add([archived]);
      await tester.pumpAndSettle();
      expect(find.text('Old trip'), findsOneWidget);
      attempts.last.add([]);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf-archived-title')), findsNothing);
    });

    testWidgets(
      'open an archived album and return to the shelf without restoring it',
      (tester) async {
        final j = testJourney(status: JourneyStatus.ended);
        final repo = FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        );
        await repo.archive(j.id);
        final h = await pumpJourneys(
          tester,
          locale: const Locale('en'),
          journeys: repo,
        );
        await tester.pumpAndSettle();
        final open = find.bySemanticsLabel('Open album ${j.title}');
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(h.location, AppRoutes.journey(j.id));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('unarchive-${j.id}')), findsOneWidget);
        expect(repo.calls, isNot(contains('unarchive:${j.id}')));
      },
    );
    testWidgets('archived journeys can be restored from the shelf (U12)', (
      tester,
    ) async {
      final j = testJourney(status: JourneyStatus.ended);
      final other = testJourney(id: 'j2', durationDays: null);
      final repo = FakeJourneyRepository(
        journeys: [j, other],
        memberships: {j.id: testMembership(j), other.id: testMembership(other)},
      );
      await repo.archive(j.id);
      await pumpJourneys(tester, locale: const Locale('en'), journeys: repo);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hub-segment-shelf')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('shelf-archived-title')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('unarchive-j1')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('unarchive:j1'));
      expect(find.byKey(const ValueKey('shelf-archived-title')), findsNothing);
      expect(find.byKey(const ValueKey('journey-card-j1')), findsOneWidget);
    });

    testWidgets('only archived journeys: the shelf opens, not Day Zero (U12)', (
      tester,
    ) async {
      final j = testJourney(status: JourneyStatus.ended);
      final repo = FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j)},
      );
      await repo.archive(j.id);
      await pumpJourneys(tester, locale: const Locale('en'), journeys: repo);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journeys-empty')), findsNothing);
      expect(
        find.byKey(const ValueKey('shelf-archived-title')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('unarchive-j1')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('unarchive:j1'));
    });

    testWidgets('inside the 3 day upload grace the RPC is not called (B-B7)', (
      tester,
    ) async {
      // 14 days from 10-01 ended 10-14; the fake clock is 10-16: shown ended,
      // but the server still takes late uploads until 10-17.
      final j = testJourney(
        startDate: const LocalDate(2026, 10, 1),
        durationDays: 14,
      );
      final repo = FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j)},
      );
      await pumpJourneys(tester, locale: const Locale('en'), journeys: repo);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('journeys-today-j1')), findsNothing);
      expect(repo.calls, isNot(contains('end:j1')));
    });

    testWidgets('hero is done once every journey has a photo today', (
      tester,
    ) async {
      final j = testJourney();
      await pumpJourneys(
        tester,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([testCheckIn(j.id, testToday)]),
      );
      final hero = tester.widget<UiStreakHero>(find.byType(UiStreakHero));
      expect(hero.state, UiStreakHeroState.done);
      expect(find.byKey(const ValueKey('journeys-all-done')), findsOneWidget);
      final card = tester.widget<UiJourneyStripRow>(
        find.byType(UiJourneyStripRow),
      );
      expect(card.today.image, isA<JourneyPhoto>());
    });

    testWidgets('unresolved check-ins show the loading strip in pending', (
      tester,
    ) async {
      final pending = testJourney();
      final done = testJourney(id: 'done');
      final checkIns = StreamController<List<CheckIn>>();
      addTearDown(checkIns.close);
      await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [pending, done],
          memberships: {
            for (final j in [pending, done]) j.id: testMembership(j),
          },
        ),
        checkIns: FakeCheckInRepository([testCheckIn(done.id, testToday)]),
        extraOverrides: [
          myCheckInsProvider(pending.id).overrideWith((ref) => checkIns.stream),
        ],
      );
      final card = find.byKey(const ValueKey('journey-card-j1'));
      final row = tester.widget<UiJourneyStripRow>(card);
      expect(row.loading, isTrue);
      expect(row.today.image, isNull);
      expect(
        tester.getTopLeft(card).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('journey-card-done'))).dy,
        ),
      );

      checkIns.add([]);
      await pumpAppFrames(tester);
      expect(tester.widget<UiJourneyStripRow>(card).loading, isFalse);
    });

    testWidgets('an unavailable past photo displays its type fallback', (
      tester,
    ) async {
      final j = testJourney();
      await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([
          testCheckIn(j.id, testToday.addDays(-1)),
        ]),
      );
      final photo = find.descendant(
        of: find.byType(UiJourneyStripRow),
        matching: find.byType(JourneyPhoto),
      );
      expect(tester.widget<JourneyPhoto>(photo).cacheWidth, 38);
      final fallback = tester.widget<ColoredBox>(
        find.descendant(of: photo, matching: find.byType(ColoredBox)),
      );
      expect(fallback.color, UiTypeBadge.pastelFor('workout'));
      expect(
        find.descendant(
          of: photo,
          matching: find.byWidgetPredicate(
            (widget) => widget is OurneyIcon && widget.name == 'type-workout',
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('today uses the local photo while its upload is pending', (
      tester,
    ) async {
      final j = testJourney();
      final path = File('assets/samples/workout_30/01.webp').absolute.path;
      await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([
          CheckIn(
            id: 'uploading',
            journeyId: j.id,
            userId: 'u1',
            localDate: testToday,
            capturedAt: testNow,
            photoPath: 'uploading.jpg',
            thumbPath: 'uploading_t.jpg',
            localPhotoFile: path,
            uploaded: false,
          ),
        ]),
      );
      final today = find.byKey(const ValueKey('journey-strip-row-done'));
      expect(
        find.descendant(of: today, matching: find.byKey(ValueKey(path))),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-strip-row-snap')),
        findsNothing,
      );
    });
  });
}
