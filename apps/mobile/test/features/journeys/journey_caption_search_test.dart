import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/config.dart';
import 'package:ourney/data/data_providers.dart';
import 'package:ourney/data/group_daily_checkins_provider.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/domain/journey_time.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney/ui/ui.dart' show UiSpinner;
import 'package:ourney_core/ourney_core.dart';

import '../../data/data_test_helpers.dart' as data;
import 'day_viewer_test.dart' show viewerPhoto;
import 'journeys_fakes.dart';

Finder _result(CheckIn photo) =>
    find.byKey(ValueKey('caption-result-${photo.id}'));
Finder get _field => find.byType(TextField);

Future<void> _search(WidgetTester t, String query) async {
  await t.enterText(_field, query);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await t.pumpAndSettle();
}

void main() {
  final locales = ValueVariant<Locale>({
    const Locale('vi'),
    const Locale('en'),
  });
  testWidgets(
    'own place and dish are searchable without repeating them in captions',
    (t) async {
      final locale = locales.currentValue!;
      final vi = locale.languageCode == 'vi';
      final journey = testJourney();
      final lake = testCheckIn(
        journey.id,
        testToday,
        hour: 1,
        extras: const CheckInExtras(place: '  Đà Lạt  '),
      );
      final meal = testCheckIn(
        journey.id,
        testToday,
        hour: 3,
        caption: 'Mẹ nấu',
        extras: const CheckInExtras(dish: 'Canh chua'),
      );
      final h = await pumpJourneys(
        t,
        locale: locale,
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository([
          meal,
          lake,
          testCheckIn(
            journey.id,
            testToday,
            extras: const CheckInExtras(place: '   ', mood: 'Đà Lạt'),
          ),
          viewerPhoto(
            id: 'unavailable',
            moderated: true,
            extras: const CheckInExtras(place: 'Đà Lạt'),
          ),
        ]),
        location: JourneysPaths.search(journey.id),
      );
      await _search(t, 'LAT da');
      expect(find.text(vi ? '1 ảnh' : '1 photo'), findsOneWidget);
      final place = vi ? 'Địa điểm: Đà Lạt' : 'Place: Đà Lạt';
      expect(find.text(place), findsOneWidget);
      expect(t.getSemantics(_result(lake)).label, contains(place));
      expect(find.text('1/3'), findsOneWidget);
      await t.tap(_result(lake));
      await t.pumpAndSettle();
      expect(
        t
            .widget<JourneyPhoto>(
              find.byKey(const ValueKey('journey-day-photo')),
            )
            .checkIn
            .id,
        lake.id,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_field).controller!.text, 'LAT da');
      h.container.read(hiddenCheckInIdsProvider.notifier).hide(lake.id);
      await t.pumpAndSettle();
      expect(_result(lake), findsNothing);
      await _search(t, 'me CHUA');
      expect(_result(meal), findsOneWidget);
      final dish = vi ? 'Món ăn: Canh chua' : 'Dish: Canh chua';
      expect(find.textContaining(dish), findsOneWidget);
      final label = t.getSemantics(_result(meal)).label;
      expect(label, contains('Mẹ nấu'));
      expect(label, contains(dish));
      await _search(t, 'chua lat');
      expect(_result(meal), findsNothing);
    },
    variant: locales,
  );

  testWidgets(
    'same-day caption matches have distinct visible and accessible photo numbers',
    (t) async {
      final locale = locales.currentValue!;
      final j = testJourney();
      const caption = 'Mẹ nấu canh chua';
      final first = testCheckIn(j.id, testToday, hour: 1, caption: caption);
      final blank = testCheckIn(j.id, testToday, hour: 2);
      final last = testCheckIn(j.id, testToday, hour: 3, caption: caption);
      final hidden = testCheckIn(j.id, testToday, hour: 4, caption: caption);
      final h = await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([last, hidden, blank, first]),
        location: JourneysPaths.search(j.id),
        locale: locale,
      );
      h.container.read(hiddenCheckInIdsProvider.notifier).hide(hidden.id);
      await _search(t, 'CANH CHUA');
      final vi = locale.languageCode == 'vi';
      expect(find.text(vi ? '2 ảnh' : '2 photos'), findsOneWidget);
      for (final (photo, number) in [(first, 1), (last, 3)]) {
        final ordinal = vi ? 'Ảnh $number trong số 3' : 'Photo $number of 3';
        final visibleLabel = find.text('$number/3');
        expect(visibleLabel, findsOneWidget);
        final node = t.getSemantics(_result(photo));
        expect(ordinal.allMatches(node.label), hasLength(1));
        expect(node.label, contains(caption));
        await t.tap(visibleLabel);
        await t.pumpAndSettle();
        expect(
          t
              .widget<JourneyPhoto>(
                find.byKey(const ValueKey('journey-day-photo')),
              )
              .checkIn
              .id,
          photo.id,
        );
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(t.widget<TextField>(_field).controller!.text, 'CANH CHUA');
      }
    },
    variant: locales,
  );

  test(
    'server-visible IDs constrain cached pair history across batches',
    () async {
      final journey = testJourney(kind: JourneyKind.group, maxMembers: 2);
      final photos = [
        for (var i = 0; i < 102; i++)
          viewerPhoto(id: 'p$i', user: 'u2', date: testToday.addDays(-1)),
      ];
      final pair = GroupDailySnapshot.build(
        journey: journey,
        today: testToday,
        myUserId: 'u1',
        allCheckIns: photos,
        members: const [
          MemberToday(userId: 'u1', displayName: 'Mai', role: MemberRole.owner),
          MemberToday(userId: 'u2', displayName: 'An', role: MemberRole.member),
        ],
      );
      final remote = data.FakeRemoteApi(userId: 'u1')
        ..tables['check_ins'] = [
          for (final p in photos.skip(1))
            {
              'id': p.id,
              'journey_id': journey.id,
              'user_id': 'u2',
              'updated_at': testNow.toIso8601String(),
              if (p == photos[1]) 'deleted_at': testNow.toIso8601String(),
            },
        ];
      final layer = data.supabaseLayer(
        db: data.memoryDb(),
        media: data.tempDir(),
        clock: data.TestClock(testNow),
        remote: remote,
      );
      final container = ProviderContainer.test(
        overrides: [
          groupDailySnapshotProvider(journey).overrideWithValue(pair),
          dataLayerProvider.overrideWithValue(layer),
        ],
      );
      final visible = await container.read(
        visiblePartnerPhotoIdsProvider(journey).future,
      );
      expect(visible, photos.skip(2).map((p) => p.id).toSet());
      expect(remote.callsOf('select'), hasLength(2));
    },
  );
  testWidgets(
    '90 days: accent folding, duplicate captions, exact photo and Back',
    (t) async {
      final journey = testJourney(
        startDate: testToday.addDays(-89),
        durationDays: 90,
      );
      const caption = 'Mẹ nấu canh chua ở Đà Lạt';
      final photos = [
        for (var i = 0; i < 90; i += 3)
          testCheckIn(
            journey.id,
            journey.startDate.addDays(i),
            caption: caption,
          ),
      ];
      final member = testMembership(journey);
      final refresh = Completer<Membership?>();
      var refreshing = false;
      final selected = photos.first;
      final newer = testCheckIn(
        journey.id,
        selected.localDate,
        hour: 5,
        caption: caption,
      );
      final h = await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository([...photos, newer]),
        extraOverrides: [
          myMembershipProvider(journey.id).overrideWith(
            (ref) =>
                refreshing ? refresh.future.asStream() : Stream.value(member),
          ),
        ],
        location: AppRoutes.journey(journey.id),
      );
      t.view.physicalSize = const Size(390, 844);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Tìm trong hành trình'));
      await t.pumpAndSettle();
      expect(h.location, JourneysPaths.search(journey.id));
      for (final query in [
        'MẸ NẤU',
        'ME NAU',
        'đa\u0300 la\u0323t',
        '  DA LAT  ',
      ]) {
        await _search(t, query);
        expect(find.text('31 ảnh'), findsOneWidget);
      }
      final scrollable = find.byType(CustomScrollView).last;
      final scroll = t.widget<CustomScrollView>(scrollable).controller!;
      final row = _result(selected);
      await t.scrollUntilVisible(
        row,
        430,
        scrollable: find
            .descendant(of: scrollable, matching: find.byType(Scrollable))
            .first,
      );
      await Scrollable.ensureVisible(t.element(row));
      await t.pumpAndSettle();
      final offset = scroll.offset;
      expect(offset, greaterThan(0));
      final semantic = t.getSemantics(row);
      final dateLabel = MaterialLocalizations.of(t.element(row))
          .formatFullDate(displayDate(selected.localDate));
      expect(semantic.label, contains(dateLabel));
      expect(semantic.label, contains(caption));
      expect(semantic.flagsCollection.isButton, isTrue);
      expect(
        semantic.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      expect(
        t
            .widget<JourneyPhoto>(
              find.descendant(of: row, matching: find.byType(JourneyPhoto)),
            )
            .checkIn
            .id,
        selected.id,
      );
      t.semantics.tap(
        find.semantics.byPredicate((node) => node.id == semantic.id),
      );
      await t.pumpAndSettle();
      expect(
        h.location,
        JourneysPaths.day(journey.id, selected.localDate, photoId: selected.id),
      );
      expect(
        t
            .widget<JourneyPhoto>(
              find.byKey(const ValueKey('journey-day-photo')),
            )
            .checkIn
            .id,
        selected.id,
      );
      // Access is rechecked while the photo is open. Back may land while
      // the previous matches are withheld, before the membership resolves.
      refreshing = true;
      h.container.invalidate(myMembershipProvider(journey.id));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('journey-day-photo')), findsNothing);
      expect(await t.binding.handlePopRoute(), isTrue);
      await t.pumpAndSettle();
      expect(row, findsNothing);
      refresh.complete(member);
      await t.pumpAndSettle();
      expect(h.location, JourneysPaths.search(journey.id));
      expect(row.hitTestable(), findsOneWidget);
      expect(scroll.offset, closeTo(offset, 1));
      scroll.jumpTo(0);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_field).controller!.text, '  DA LAT  ');
      await t.tap(find.bySemanticsLabel('Xóa tìm kiếm'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_field).controller!.text, isEmpty);
      expect(find.text(caption), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('room and pipe keywords find one visit across a sparse journal', (
    t,
  ) async {
    final journey = testJourney(
      startDate: testToday.addDays(-230),
      durationDays: 231,
    );
    final pipe = testCheckIn(
      journey.id,
      journey.startDate,
      caption: 'Đường ống nước trước khi lát gạch · WC tầng hai',
    );
    final wrongFloor = testCheckIn(
      journey.id,
      journey.startDate,
      hour: 18,
      caption: 'Đường ống nước trước khi lát gạch · WC tầng một',
    );
    final later = testCheckIn(
      journey.id,
      testToday,
      caption: 'Lát gạch xong · WC tầng hai',
    );
    final h = await pumpJourneys(
      t,
      journeys: FakeJourneyRepository(
        journeys: [journey],
        memberships: {journey.id: testMembership(journey)},
      ),
      checkIns: FakeCheckInRepository([pipe, wrongFloor, later]),
      location: JourneysPaths.search(journey.id),
    );
    await _search(t, 'WC tang hai');
    expect(_result(pipe), findsOneWidget);
    expect(_result(later), findsOneWidget);
    expect(_result(wrongFloor), findsNothing);

    await _search(t, '  WC   tang hai  ong nuoc  ');
    expect(_result(pipe), findsOneWidget);
    expect(_result(wrongFloor), findsNothing);
    expect(_result(later), findsNothing);
    await t.tap(_result(pipe));
    await t.pumpAndSettle();
    expect(
      h.location,
      JourneysPaths.day(journey.id, pipe.localDate, photoId: pipe.id),
    );
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(_result(pipe), findsOneWidget);
  });

  testWidgets(
    'Back keeps the selected match in place after newer matches arrive',
    (t) async {
      final journal = testJourney(
        startDate: testToday.addDays(-89),
        durationDays: 90,
      );
      final photos = [
        for (var day = 0; day < 40; day++)
          testCheckIn(
            journal.id,
            journal.startDate.addDays(day),
            caption: 'Canh chua',
          ),
      ];
      final selected = photos[8];
      final h = await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [journal],
          memberships: {journal.id: testMembership(journal)},
        ),
        checkIns: FakeCheckInRepository(photos),
        location: JourneysPaths.search(journal.id),
      );
      t.view.physicalSize = const Size(360, 740);
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await _search(t, 'CANH');
      final view = find.byType(CustomScrollView).last;
      final scrollable = find
          .descendant(of: view, matching: find.byType(Scrollable))
          .first;
      final row = _result(selected);
      await t.scrollUntilVisible(row, 380, scrollable: scrollable);
      await Scrollable.ensureVisible(t.element(row), alignment: 0.4);
      await t.pumpAndSettle();
      final top = t.getTopLeft(row).dy;
      await t.tap(row);
      await t.pumpAndSettle();
      expect(
        h.location,
        JourneysPaths.day(journal.id, selected.localDate, photoId: selected.id),
      );
      final arrivals = [
        for (var i = 0; i < 14; i++)
          testCheckIn(
            journal.id,
            testToday.addDays(-i),
            caption: i.isEven ? 'Canh' : 'Canh chua với rau nhút và cá lóc trong bữa cơm cuối tuần của cả gia đình',
          ),
      ];
      h.checkIns.replaceAll([...photos, ...arrivals]);
      await t.pumpAndSettle();
      expect(await t.binding.handlePopRoute(), isTrue);
      await t.pumpAndSettle();
      expect(h.location, JourneysPaths.search(journal.id));
      expect(row.hitTestable(), findsOneWidget);
      expect(t.getTopLeft(row).dy, closeTo(top, 1));
      await t.scrollUntilVisible(_field, -400, scrollable: scrollable);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_field).controller!.text, 'CANH');
      expect(find.text('54 ảnh'), findsOneWidget);
      expect(_result(arrivals.first).hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'local-only scope, hidden and moderated photos, and empty states',
    (t) async {
      final journey = testJourney();
      final shown = viewerPhoto(id: 'mine', caption: 'Soup');
      final h = await pumpJourneys(
        t,
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository([
          shown,
          viewerPhoto(id: 'moderated', caption: 'Soup hidden', moderated: true),
          viewerPhoto(id: 'another-user', user: 'u2', caption: 'Soup private'),
          testCheckIn('j2', testToday, caption: 'Soup elsewhere'),
          viewerPhoto(id: 'blank', caption: '  '),
        ]),
        location: JourneysPaths.search(journey.id),
      );
      expect(find.textContaining('loaded on this device'), findsOneWidget);
      await _search(t, 'unmatched');
      expect(
        find.text('No matching photos. Try another word.'),
        findsOneWidget,
      );
      await _search(t, 'SOUP');
      expect(find.text('1 photo'), findsOneWidget);
      expect(find.text('Soup'), findsOneWidget);
      await t.tap(_result(shown));
      await t.pumpAndSettle();
      // The blank photo is openable; the moderated same-day photo is not.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-day-viewer')),
          matching: find.text('2/2'),
        ),
        findsOneWidget,
      );
      h.container.read(hiddenCheckInIdsProvider.notifier).hide(shown.id);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('day-target-unavailable')),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        find.text(
          'No captions, places or dishes to search on this device yet.',
        ),
        findsOneWidget,
      );
      expect(find.text('Soup'), findsNothing);
    },
  );

  testWidgets(
    'pair search follows current roster, blocked authors, and membership',
    (t) async {
      final journey = testJourney(kind: JourneyKind.group, maxMembers: 2);
      final member = testMembership(journey);
      const me = MemberToday(
        userId: 'u1',
        displayName: 'Mai',
        role: MemberRole.owner,
      );
      const partner = MemberToday(
        userId: 'u2',
        displayName: 'An',
        role: MemberRole.member,
      );
      final roster = StreamController<List<MemberToday>>();
      final blocks = StreamController<Set<String>>();
      final membership = StreamController<Membership?>();
      addTearDown(roster.close);
      addTearDown(blocks.close);
      addTearDown(membership.close);
      roster.add([me, partner]);
      blocks.add({});
      membership.add(member);
      final date = testToday.addDays(-1);
      final mine = viewerPhoto(id: 'mine', date: date, caption: 'Soup');
      final other = viewerPhoto(
        id: 'partner',
        user: 'u2',
        date: date,
        caption: 'Soup too',
        extras: const CheckInExtras(dish: 'Private ravioli'),
      );
      // Only this historical ID is still visible through the server policy.
      final access = Completer<Set<String>>();
      var attempts = 0;
      final h = await pumpJourneys(
        t,
        userId: 'u1',
        config: const AppConfig(
          supabaseUrl: 'https://example.supabase.co',
          supabaseAnonKey: 'anon',
        ),
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: member},
        ),
        checkIns: FakeCheckInRepository([
          mine,
          other,
          viewerPhoto(
            id: 'reported',
            user: 'u2',
            date: date,
            caption: 'Soup stale',
          ),
          viewerPhoto(
            id: 'outsider',
            user: 'u3',
            date: date,
            caption: 'Soup private',
          ),
        ]),
        extraOverrides: [
          visiblePartnerPhotoIdsProvider(journey).overrideWith((ref) async {
            attempts++;
            return attempts == 1 ? await access.future : {other.id};
          }),
          groupMembersTodaySafeProvider(journey.id)
              .overrideWith((ref) => roster.stream),
          blockedUserIdsProvider.overrideWith((ref) => blocks.stream),
          myMembershipProvider(journey.id)
              .overrideWith((ref) => membership.stream),
        ],
        location: JourneysPaths.search(journey.id),
      );
      await _search(t, 'soup');
      expect(find.byType(UiSpinner), findsOneWidget);
      expect(_result(other), findsNothing);
      access.completeError(StateError('history is offline'));
      await t.pumpAndSettle();
      expect(
        find.text('Something went wrong. Please try again.'),
        findsOneWidget,
      );
      expect(_result(other), findsNothing);
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.text('2 photos'), findsOneWidget);
      await _search(t, 'ravioli');
      expect(_result(other), findsNothing);
      await _search(t, 'soup too');
      expect(_result(other), findsOneWidget);
      expect(t.getSemantics(_result(other)).label, isNot(contains('ravioli')));
      await _search(t, 'soup');
      expect(attempts, 2);
      await t.tap(_result(other));
      await t.pumpAndSettle();
      expect(
        h.location,
        JourneysPaths.day(journey.id, date, photoId: other.id),
      );
      expect(
        t
            .widget<JourneyPhoto>(
              find.byKey(const ValueKey('journey-day-photo')),
            )
            .checkIn
            .id,
        other.id,
      );
      blocks.add({'u2'});
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('day-target-unavailable')),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(_result(other), findsNothing);
      expect(_result(mine), findsOneWidget);
      roster.add([partner]);
      await t.pumpAndSettle();
      expect(
        find.text('You can’t view photos from this journey.'),
        findsOneWidget,
      );
      expect(_result(mine), findsNothing);
      roster.add([me, partner]);
      await t.pumpAndSettle();
      expect(_result(mine), findsOneWidget);
      membership.add(null);
      await t.pumpAndSettle();
      expect(_result(mine), findsNothing);
      expect(
        find.text('You can’t view photos from this journey.'),
        findsOneWidget,
      );
    },
  );
}
