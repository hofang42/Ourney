import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';

import '../../app/test_helpers.dart' show testBackendConfig;
import 'journeys_fakes.dart';

// 8 × 2 and 2 × 8 PNGs with different colors along each axis.
const _widePng =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAACCAYAAABllJ3tAAAAAXNSR0IArs4c6QAAAARn'
    'QU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAA2SURBVBhXBcFBAQAgEMOw'
    'KZmIvlGCEpSg5JRgqCRJsMEV3METvMEJvmBSbHEVd/EUb3GKr/gBJv8akeRldWwAAAAA'
    'SUVORK5CYII=';
const _tallPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAAICAYAAADTLS5CAAAAAXNSR0IArs4c6QAAAARn'
    'QU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAA4SURBVBhXFcZBEQAgEAOx'
    'KqmIvlGCEpSg5JRgaJnmFUnBCpKD3azg1ezg3Zzg09zg20zwNC/4hQ9NdRqRhkGuQQAA'
    'AABJRU5ErkJggg==';

Finder key(String value) => find.byKey(ValueKey(value));

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<String> _cachePng(WidgetTester tester, String png) async {
  final dir = Directory.systemTemp.createTempSync('album-cover-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/photo.png')
    ..writeAsBytesSync(base64Decode(png));
  await tester.pumpWidget(const SizedBox());
  final context = tester.element(find.byType(SizedBox));
  final original = FileImage(file);
  // The viewer resolves the original. The framing controls measure the
  // thumbnail used by the shelf. Decode both before opening the preview.
  await tester.runAsync(
    () => Future.wait([
      precacheImage(original, context),
      precacheImage(ResizeImage(original, width: 400), context),
    ]),
  );
  return file.path;
}

Future<void> _openCover(
  WidgetTester tester,
  JourneysHarness h,
  CheckIn photo,
) async {
  await h.go(tester, JourneysPaths.day(photo.journeyId, photo.localDate));
  await tap(tester, key('album-cover-open'));
}

Future<void> _openShelf(WidgetTester tester, JourneysHarness h) async {
  await h.go(tester, AppRoutes.journeys);
  await tap(tester, key('hub-segment-shelf'));
}

Finder _shelfPhoto(String journeyId) => find.descendant(
  of: key('journey-card-$journeyId'),
  matching: find.byType(JourneyPhoto),
);

Alignment _imageAlignment(WidgetTester tester, Finder parent) {
  final image = tester.widget<Image>(
    find.descendant(of: parent, matching: find.byType(Image)),
  );
  expect(image.fit, BoxFit.cover);
  return image.alignment.resolve(TextDirection.ltr);
}

void main() {
  for (final (language, notice) in [
    (
      'vi',
      'Bìa sẽ trở về chế độ tự động khi bạn đăng xuất hoặc đổi tài khoản.',
    ),
    (
      'en',
      'This cover resets to automatic when you sign out or switch accounts.',
    ),
  ]) {
    testWidgets('shows the account reset notice before saving ($language)', (
      tester,
    ) async {
      final journey = testJourney();
      final photo = testCheckIn(journey.id, testToday);
      final path = await _cachePng(tester, _widePng);
      final h = await pumpJourneys(
        tester,
        config: testBackendConfig,
        userId: photo.userId,
        locale: Locale(language),
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository([photo]),
        extraOverrides: [mediaFileProvider.overrideWith((ref, _) => path)],
      );
      await _openCover(tester, h, photo);
      final save = key('album-cover-save');
      expect(find.text(notice), findsOneWidget);
      expect(
        tester.getBottomLeft(find.text(notice)).dy,
        lessThanOrEqualTo(tester.getTopLeft(save).dy),
      );
      await tap(tester, save);
      expect(
        h.container.read(
          shelfCoverIdProvider((memberId: photo.userId, journeyId: journey.id)),
        ),
        photo.id,
      );
    });
  }

  testWidgets('an unreadable photo keeps the current cover', (tester) async {
    final j = testJourney(status: JourneyStatus.ended);
    final existing = testCheckIn(j.id, testToday.addDays(-1));
    final candidate = testCheckIn(j.id, testToday);
    final pref = shelfCoverPrefKey((
      memberId: existing.userId,
      journeyId: j.id,
    ));
    final path = await _cachePng(tester, _widePng);
    final h = await pumpJourneys(
      tester,
      journeys: FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j)},
      ),
      checkIns: FakeCheckInRepository([existing, candidate]),
      prefsPlatform: (defaults) => InMemorySharedPreferencesAsync.withData({
        ...defaults,
        pref: existing.id,
      }),
      extraOverrides: [
        mediaFileProvider.overrideWith((ref, storagePath) {
          if (storagePath == candidate.photoPath ||
              storagePath == candidate.thumbPath) {
            throw StateError('Missing photo');
          }
          return path;
        }),
      ],
    );
    await _openCover(tester, h, candidate);
    expect(tester.widget<UiButton>(key('album-cover-save')).onPressed, isNull);
    expect(
      h.container.read(sharedPreferencesProvider).getString(pref),
      existing.id,
    );
    await tap(tester, find.text('Hủy'));
    await _openShelf(tester, h);
    expect(
      tester.widget<JourneyPhoto>(_shelfPhoto(j.id)).checkIn.id,
      existing.id,
    );
  });
  testWidgets(
    'preview, cancel, save, use latest and fall back when the cover disappears',
    (tester) async {
      final j = testJourney(status: JourneyStatus.ended);
      final first = testCheckIn(j.id, testToday.addDays(-7));
      final path = await _cachePng(tester, _widePng);
      final latest = testCheckIn(j.id, testToday);
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([first, latest]),
        extraOverrides: [
          mediaFileProvider.overrideWith((ref, key) {
            if (key == first.thumbPath) {
              throw StateError('Thumbnail unavailable');
            }
            return path;
          }),
        ],
      );
      final coverKey = (memberId: 'u1', journeyId: j.id);
      final prefs = h.container.read(sharedPreferencesProvider);
      Future<void> openPreview() async {
        await _openCover(tester, h, first);
        expect(find.text('Bìa album trên máy này'), findsOneWidget);
        expect(
          find.text(
            'Bìa sẽ trở về chế độ tự động khi bạn đăng xuất hoặc đổi tài khoản.',
          ),
          findsNothing,
        );
      }

      String shelfPhoto() =>
          tester.widget<JourneyPhoto>(_shelfPhoto(j.id)).checkIn.id;
      await openPreview();
      await tap(tester, find.text('Hủy'));
      expect(prefs.containsKey(shelfCoverPrefKey(coverKey)), isFalse);
      await openPreview();
      final beforeSave = prefs.keys;
      expect(key('album-cover-left'), findsOneWidget);
      await tap(tester, key('album-cover-save'));
      final savedKeys = prefs.keys.difference(beforeSave);
      expect(savedKeys, hasLength(1));
      expect(isPerJourneyAccountPrefKey(savedKeys.single), isTrue);
      h.container.invalidate(shelfCoverIdProvider(coverKey));
      expect(h.container.read(shelfCoverIdProvider(coverKey)), first.id);
      await _openShelf(tester, h);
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
      expect(prefs.containsKey(savedKeys.single), isFalse);
      await _openShelf(tester, h);
      expect(shelfPhoto(), newer.id);
    },
  );

  testWidgets('active cover stays separate from today and follows visibility', (
    tester,
  ) async {
    final path = await _cachePng(tester, _widePng);
    final j = testJourney();
    final other = testJourney(id: 'second', title: j.title);
    final chosen = testCheckIn(j.id, testToday.addDays(-2));
    final today = testCheckIn(j.id, testToday);
    final h = await pumpJourneys(
      tester,
      journeys: FakeJourneyRepository(
        journeys: [j, other],
        memberships: {
          for (final item in [j, other]) item.id: testMembership(item),
        },
      ),
      checkIns: FakeCheckInRepository([chosen]),
      extraOverrides: [mediaFileProvider.overrideWith((ref, _) => path)],
    );
    final header = key('active-cover-${j.id}');
    UiJourneyStripRow activeRow() =>
        tester.widget<UiJourneyStripRow>(key('journey-card-${j.id}'));
    expect(header, findsNothing);
    await _openCover(tester, h, chosen);
    await tap(tester, key('album-cover-left'));
    final alignment = _imageAlignment(tester, key('album-cover-frame'));
    await tap(tester, key('album-cover-save'));
    await h.go(tester, AppRoutes.journeys);
    expect(tester.widget<JourneyPhoto>(header).checkIn.id, chosen.id);
    expect(tester.widget<JourneyPhoto>(header).alignment, alignment);
    expect(tester.getSize(header).aspectRatio, closeTo(0.75, 0.001));
    expect(key('active-cover-${other.id}'), findsNothing);
    expect(activeRow().today.onSnap, isNotNull);

    h.checkIns.replaceAll([today, chosen]);
    await tester.pumpAndSettle();
    expect(tester.widget<JourneyPhoto>(header).checkIn.id, chosen.id);
    expect((activeRow().today.image! as JourneyPhoto).checkIn.id, today.id);
    expect(activeRow().today.onSnap, isNull);

    h.checkIns.replaceAll([today]);
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    expect(activeRow().leading, isNull);
    h.checkIns.replaceAll([today, chosen]);
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    h.container.read(hiddenCheckInIdsProvider.notifier).hide(chosen.id);
    await tester.pumpAndSettle();
    expect(header, findsNothing);
    expect((activeRow().today.image! as JourneyPhoto).checkIn.id, today.id);
  });

  for (final (width, scale) in [(320.0, 2.0), (420.0, 1.0)]) {
    testWidgets('tap the cover with a ${width}px viewport and ${scale}x text', (
      tester,
    ) async {
      final journey = testJourney();
      final photo = testCheckIn(journey.id, testToday.addDays(-4));
      final h = await pumpJourneys(
        tester,
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: testMembership(journey)},
        ),
        checkIns: FakeCheckInRepository([photo]),
        prefsPlatform: (defaults) => InMemorySharedPreferencesAsync.withData({
          ...defaults,
          shelfCoverPrefKey((memberId: photo.userId, journeyId: journey.id)):
              photo.id,
        }),
      );
      tester.view.physicalSize = Size(width, 780);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final header = key('active-cover-${journey.id}');
      final scrollable = find
          .descendant(
            of: key('journeys-list'),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(header, 240, scrollable: scrollable);
      await tester.pumpAndSettle();
      final snap = find.descendant(
        of: key('journey-card-${journey.id}'),
        matching: key('journey-strip-row-snap'),
      );
      final camera = tester.getRect(snap);
      expect(tester.getRect(header).overlaps(camera), isFalse);
      expect(camera.shortestSide, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(h.location, AppRoutes.journey(journey.id));
    });
  }

  for (final wide in [true, false]) {
    testWidgets(
      '${wide ? 'wide' : 'tall'} cover buttons, drag, cancel and save',
      (tester) async {
        final path = await _cachePng(tester, wide ? _widePng : _tallPng);
        final j = testJourney(status: JourneyStatus.ended);
        final first = testCheckIn(j.id, testToday.addDays(-1));
        final latest = testCheckIn(j.id, testToday);
        final h = await pumpJourneys(
          tester,
          journeys: FakeJourneyRepository(
            journeys: [j],
            memberships: {j.id: testMembership(j)},
          ),
          checkIns: FakeCheckInRepository([first, latest]),
          extraOverrides: [mediaFileProvider.overrideWith((ref, _) => path)],
        );
        final frame = key('album-cover-frame');
        final center = key('album-cover-center');
        final start = key(wide ? 'album-cover-left' : 'album-cover-up');
        final end = key(wide ? 'album-cover-right' : 'album-cover-down');
        final drag = wide ? const Offset(60, 0) : const Offset(0, 60);
        double cropOffset() {
          final alignment = _imageAlignment(tester, frame);
          expect(wide ? alignment.y : alignment.x, 0);
          final offset = wide ? alignment.x : alignment.y;
          expect(offset, inInclusiveRange(-1, 1));
          return offset;
        }

        await _openCover(tester, h, first);
        final pixels = tester
            .widget<RawImage>(
              find.descendant(of: frame, matching: find.byType(RawImage)),
            )
            .image!;
        expect(pixels.width / pixels.height, wide ? 4 : 0.25);
        expect(tester.getSize(frame).aspectRatio, closeTo(3 / 4, 0.001));
        expect(_imageAlignment(tester, frame), Alignment.center);
        Color glyphColor(Finder button) {
          final icon = find.descendant(of: button, matching: find.byType(Icon));
          return tester.widget<Icon>(icon).color ??
              IconTheme.of(tester.element(icon)).color!;
        }

        final centerAtStart = glyphColor(center);
        final arrowAtStart = glyphColor(start);
        await tap(tester, start);
        final direction = wide ? 'trái' : 'trên';
        expect(cropOffset(), -0.25);
        expect(
          find.bySemanticsLabel('Lệch $direction 25% so với tâm'),
          findsOneWidget,
        );
        await tap(tester, start);
        expect(cropOffset(), -0.5);
        expect(
          find.bySemanticsLabel('Lệch $direction 50% so với tâm'),
          findsOneWidget,
        );
        await tap(tester, start);
        await tap(tester, start);
        expect(cropOffset(), -1.0);
        expect(centerAtStart, isNot(arrowAtStart));
        expect(glyphColor(start), isNot(glyphColor(end)));
        await tap(tester, center);
        expect(_imageAlignment(tester, frame), Alignment.center);
        await tap(tester, end);
        expect(cropOffset(), greaterThan(0));
        await tap(tester, find.text('Hủy'));

        await _openShelf(tester, h);
        final shelf = _shelfPhoto(j.id);
        expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, latest.id);
        expect(_imageAlignment(tester, shelf), Alignment.center);
        await _openCover(tester, h, first);
        expect(_imageAlignment(tester, frame), Alignment.center);
        // Pulling the image right/down reveals its left/top edge.
        await tester.drag(frame, drag);
        await tester.pumpAndSettle();
        expect(cropOffset(), lessThan(0));
        await tap(tester, center);
        await tester.drag(frame, -drag);
        await tester.pumpAndSettle();
        expect(cropOffset(), greaterThan(0));
        final saved = _imageAlignment(tester, frame);
        final beforeSave = await SharedPreferencesAsync().getKeys();
        await tap(tester, key('album-cover-save'));
        final afterSave = await SharedPreferencesAsync().getKeys();
        expect(
          afterSave.difference(beforeSave),
          hasLength(1),
          reason: 'The photo ID and its crop must share a preference.',
        );

        await _openShelf(tester, h);
        expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, first.id);
        expect(tester.widget<JourneyPhoto>(shelf).alignment, saved);
        expect(_imageAlignment(tester, shelf), saved);
        await _openCover(tester, h, first);
        expect(_imageAlignment(tester, frame), saved);
        await tap(tester, center);
        await tap(tester, find.text('Hủy'));
        await _openShelf(tester, h);
        expect(_imageAlignment(tester, shelf), saved);

        h.checkIns.replaceAll([latest]);
        await tester.pumpAndSettle();
        expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, latest.id);
        expect(_imageAlignment(tester, shelf), Alignment.center);
        h.checkIns.replaceAll([first, latest]);
        await tester.pumpAndSettle();
        await _openCover(tester, h, first);
        await tap(tester, center);
        await tap(tester, key('album-cover-save'));
        await _openShelf(tester, h);
        expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, first.id);
        expect(_imageAlignment(tester, shelf), Alignment.center);
        await _openCover(tester, h, latest);
        expect(_imageAlignment(tester, frame), Alignment.center);
        await tap(tester, key('album-cover-auto'));
        await _openShelf(tester, h);
        expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, latest.id);
        expect(_imageAlignment(tester, shelf), Alignment.center);
        await _openCover(tester, h, first);
        expect(_imageAlignment(tester, frame), Alignment.center);
      },
    );
  }

  testWidgets(
    'an ID-only cover opens centered and saved framing is private to its account',
    (tester) async {
      final path = await _cachePng(tester, _widePng);
      const journeyId = 'shared-journey-id';
      final first = testCheckIn(journeyId, testToday.addDays(-1));
      final latest = testCheckIn(journeyId, testToday);
      var disk = <String, Object?>{
        shelfCoverPrefKey((memberId: 'u1', journeyId: journeyId)): first.id,
      };
      Future<JourneysHarness> openAccount(String userId) async {
        await tester.pumpWidget(const SizedBox());
        final journey = testJourney(
          id: journeyId,
          ownerId: userId,
          status: JourneyStatus.ended,
        );
        // Use the same photo IDs in both accounts so filtering by ID alone
        // cannot make the account-isolation assertions pass.
        return pumpJourneys(
          tester,
          userId: userId,
          journeys: FakeJourneyRepository(
            journeys: [journey],
            memberships: {journeyId: testMembership(journey, userId: userId)},
          ),
          checkIns: FakeCheckInRepository([
            testCheckIn(journeyId, first.localDate, userId: userId),
            testCheckIn(journeyId, latest.localDate, userId: userId),
          ]),
          extraOverrides: [mediaFileProvider.overrideWith((ref, _) => path)],
          prefsPlatform: (defaults) => InMemorySharedPreferencesAsync.withData({
            ...defaults,
            ...disk.cast<String, Object>(),
          }),
        );
      }

      final shelf = _shelfPhoto(journeyId);
      final frame = key('album-cover-frame');
      var h = await openAccount('u1');
      await _openShelf(tester, h);
      expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, first.id);
      expect(_imageAlignment(tester, shelf), Alignment.center);
      await _openCover(tester, h, first);
      expect(_imageAlignment(tester, frame), Alignment.center);
      await tap(tester, key('album-cover-left'));
      final saved = _imageAlignment(tester, frame);
      expect(saved.x, lessThan(0));
      await tap(tester, key('album-cover-save'));
      disk = Map<String, Object>.from(await SharedPreferencesAsync().getAll());

      h = await openAccount('u2');
      await _openShelf(tester, h);
      expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, latest.id);
      expect(_imageAlignment(tester, shelf), Alignment.center);
      await _openCover(tester, h, first);
      expect(_imageAlignment(tester, frame), Alignment.center);
      await tap(tester, key('album-cover-right'));
      final other = _imageAlignment(tester, frame);
      expect(other.x, greaterThan(0));
      await tap(tester, key('album-cover-save'));
      await _openShelf(tester, h);
      expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, first.id);
      expect(_imageAlignment(tester, shelf), other);
      disk = Map<String, Object>.from(await SharedPreferencesAsync().getAll());

      h = await openAccount('u1');
      await _openShelf(tester, h);
      expect(tester.widget<JourneyPhoto>(shelf).checkIn.id, first.id);
      expect(_imageAlignment(tester, shelf), saved);
    },
  );

  testWidgets('a group member cannot change the private album cover', (
    tester,
  ) async {
    final j = testJourney(kind: JourneyKind.group, ownerId: 'another-owner');
    final first = testCheckIn(j.id, testToday);
    final h = await pumpJourneys(
      tester,
      journeys: FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j, role: MemberRole.member)},
      ),
      checkIns: FakeCheckInRepository([first]),
      prefsPlatform: (defaults) => InMemorySharedPreferencesAsync.withData({
        ...defaults,
        shelfCoverPrefKey((memberId: first.userId, journeyId: j.id)): first.id,
      }),
      location: JourneysPaths.day(j.id, first.localDate),
    );
    expect(key('journey-day-viewer'), findsOneWidget);
    expect(key('album-cover-open'), findsNothing);
    await h.go(tester, AppRoutes.journeys);
    expect(key('journey-card-${j.id}'), findsOneWidget);
    expect(key('active-cover-${j.id}'), findsNothing);
  });
}
