import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart' show mediaFileProvider;
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/domain/journey_time.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney/ui/ui.dart' show UiBarIconButton;
import 'package:ourney_core/ourney_core.dart';

import 'day_viewer_test.dart' show viewerPhoto, viewerPixelPng;
import 'journeys_fakes.dart';

Finder key(String value) => find.byKey(ValueKey(value));

Future<void> tap(WidgetTester t, Finder target) async {
  await Scrollable.ensureVisible(t.element(target), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 768.0]) {
    testWidgets(
      'two visits, same-day siblings, replace and Back at width $width',
      (t) async {
        final journey = testJourney(
          startDate: testToday.addDays(-220),
          durationDays: 230,
        );
        final early = viewerPhoto(
          id: 'early',
          date: testToday.addDays(-190),
          caption: 'Old facade',
        );
        final oldKitchen = viewerPhoto(
          id: 'old-kitchen',
          date: early.localDate,
          hour: 18,
        );
        final start = viewerPhoto(id: 'start', caption: 'New facade');
        final kitchen = viewerPhoto(id: 'kitchen', hour: 18);
        final path = JourneysPaths.day(
          journey.id,
          testToday,
          photoId: start.id,
        );
        final h = await pumpJourneys(
          t,
          location: path,
          locale: const Locale('en'),
          journeys: FakeJourneyRepository(
            journeys: [journey],
            memberships: {journey.id: testMembership(journey)},
          ),
          checkIns: FakeCheckInRepository([kitchen, early, oldKitchen, start]),
        );
        t.view.physicalSize = Size(width, 800);
        t.platformDispatcher.textScaleFactorTestValue = width == 320 ? 1.6 : 1;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpAndSettle();
        await tap(t, key('day-compare'));
        final dates = MaterialLocalizations.of(
          t.element(find.text('Compare photos')),
        );
        final month = dates.formatMonthYear(displayDate(early.localDate));
        await tap(t, find.text(month));
        final oldRow = key('pick-early');
        expect(key('pick-old-kitchen'), findsOneWidget);
        final preview = key('preview-old-kitchen');
        await t.ensureVisible(preview);
        expect(t.getSemantics(preview).label, contains('Photo 2 of 2'));
        await tap(t, preview);
        expect(
          t.widget<JourneyPhoto>(key('journey-day-photo')).checkIn.id,
          oldKitchen.id,
        );
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(oldRow, findsOneWidget);
        final node = t.getSemantics(oldRow);
        expect(node.label, contains('Photo 1 of 2'));
        expect(node.label, contains('Old facade'));
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        t.semantics.tap(find.semantics.byPredicate((n) => n.id == node.id));
        await t.pumpAndSettle();
        final images = t
            .widgetList<JourneyPhoto>(find.byType(JourneyPhoto))
            .toList();
        expect(images.map((w) => w.checkIn.id), ['early', 'start']);
        expect(
          images.every((w) => !w.thumbnail && w.fit == BoxFit.contain),
          isTrue,
        );
        final a = t.getTopLeft(
          find.text(dates.formatFullDate(displayDate(early.localDate))),
        );
        final b = t.getTopLeft(
          find.text(dates.formatFullDate(displayDate(testToday))),
        );
        expect(width == 320 ? b.dy > a.dy : b.dx > a.dx, isTrue);
        await tap(t, key('replace-early'));
        await tap(t, find.text(month));
        await tap(t, key('preview-old-kitchen'));
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(key('pick-old-kitchen'), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(key('replace-early'), findsOneWidget);
        expect(key('replace-start'), findsOneWidget);
        await tap(t, key('replace-early'));
        await tap(t, find.text(month));
        await tap(t, key('pick-old-kitchen'));
        expect(key('replace-old-kitchen'), findsOneWidget);
        expect(key('replace-start'), findsOneWidget);
        expect(await t.binding.handlePopRoute(), isTrue);
        await t.pumpAndSettle();
        expect(h.location, path);
        expect(
          t.widget<JourneyPhoto>(key('journey-day-photo')).checkIn.id,
          start.id,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'retry a missing comparison original without losing the selected pair',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('compare-original-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cached = File('${dir.path}/cached.png')
        ..writeAsBytesSync(base64Decode(viewerPixelPng));
      final j = testJourney();
      final current = viewerPhoto(id: 'first', path: cached.path);
      final earlier = viewerPhoto(id: 'older', path: '${dir.path}/gone.png');
      final requests = <String>[];
      var available = false;
      await pumpJourneys(
        t,
        location: JourneysPaths.day(j.id, testToday, photoId: current.id),
        locale: const Locale('en'),
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: FakeCheckInRepository([current, earlier]),
        extraOverrides: [
          mediaFileProvider.overrideWith((ref, path) async {
            requests.add(path);
            if (path == earlier.photoPath && !available) {
              throw StateError('Offline');
            }
            return cached.path;
          }),
        ],
      );
      await tap(t, key('day-compare'));
      await tap(t, key('pick-older'));
      Future<void> waitFor(bool Function() ready) async {
        for (var i = 0; i < 100 && !ready(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
        }
      }

      final retry = find.descendant(
        of: key(earlier.id),
        matching: find.text('Retry'),
      );
      await waitFor(() => retry.evaluate().isNotEmpty);
      expect(requests.where((path) => path == earlier.photoPath), hasLength(1));
      expect(retry, findsOneWidget);
      available = true;
      await tap(t, retry);
      final image = find.descendant(
        of: key(earlier.id),
        matching: find.byType(RawImage),
      );
      await waitFor(
        () =>
            image.evaluate().isNotEmpty &&
            t.widget<RawImage>(image).image != null,
      );
      expect(requests.where((path) => path == earlier.photoPath), hasLength(2));
      expect(requests, isNot(contains(current.photoPath)));
      expect(t.widget<RawImage>(image).image, isNotNull);
      expect(key('replace-first'), findsOneWidget);
      expect(key('replace-older'), findsOneWidget);
    },
  );

  testWidgets('cancel either replacement and keep the live comparison', (
    t,
  ) async {
    final j = testJourney();
    final first = viewerPhoto(id: 'facade', hour: 8);
    final second = viewerPhoto(id: 'window', hour: 9);
    final third = viewerPhoto(id: 'kitchen', hour: 10);
    final path = JourneysPaths.day(j.id, testToday, photoId: first.id);
    final h = await pumpJourneys(
      t,
      location: path,
      journeys: FakeJourneyRepository(
        journeys: [j],
        memberships: {j.id: testMembership(j)},
      ),
      checkIns: FakeCheckInRepository([first, second, third]),
    );
    await tap(t, key('day-compare'));
    await tap(t, key('pick-window'));
    await tap(t, key('replace-facade'));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(key('replace-facade'), findsOneWidget);
    expect(key('replace-window'), findsOneWidget);
    await tap(t, key('replace-window'));
    await tap(t, find.byType(UiBarIconButton).first);
    expect(key('replace-facade'), findsOneWidget);
    expect(key('replace-window'), findsOneWidget);
    await tap(t, key('replace-window'));
    h.container.read(hiddenCheckInIdsProvider.notifier).hide(second.id);
    await t.pumpAndSettle();
    expect(key('pick-window'), findsNothing);
    await tap(t, key('pick-kitchen'));
    expect(key('replace-facade'), findsOneWidget);
    expect(key('replace-kitchen'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(h.location, path);
    expect(
      t.widget<JourneyPhoto>(key('journey-day-photo')).checkIn.id,
      first.id,
    );
  });

  testWidgets(
    'discard unavailable selections and withhold both photos during access changes',
    (t) async {
      final journey = testJourney();
      final member = testMembership(journey);
      final access = Completer<Membership?>();
      var refresh = false;
      final h = await pumpJourneys(
        t,
        locale: const Locale('en'),
        location: JourneysPaths.day(journey.id, testToday, photoId: 'first'),
        journeys: FakeJourneyRepository(
          journeys: [journey],
          memberships: {journey.id: member},
        ),
        checkIns: FakeCheckInRepository([
          for (final id in ['first', 'second', 'third', 'fourth'])
            viewerPhoto(id: id, caption: 'Caption $id'),
          viewerPhoto(id: 'moderated', moderated: true),
          viewerPhoto(id: 'other-user', user: 'u2'),
        ]),
        extraOverrides: [
          myMembershipProvider(journey.id).overrideWith(
            (ref) => refresh ? access.future.asStream() : Stream.value(member),
          ),
        ],
      );
      await tap(t, key('day-compare'));
      expect(key('pick-moderated'), findsNothing);
      expect(key('pick-other-user'), findsNothing);
      await tap(t, key('pick-second'));
      h.container.read(hiddenCheckInIdsProvider.notifier).hide('first');
      await t.pumpAndSettle();
      expect(key('replace-first'), findsNothing);
      expect(key('pick-first'), findsNothing);
      expect(key('pick-second'), findsNothing);
      await tap(t, key('pick-third'));
      expect(key('replace-second'), findsOneWidget);
      h.container.read(hiddenCheckInIdsProvider.notifier).hide('third');
      await t.pumpAndSettle();
      expect(key('pick-third'), findsNothing);
      await tap(t, key('pick-fourth'));
      refresh = true;
      h.container.invalidate(myMembershipProvider(journey.id));
      await t.pump();
      await t.pump();
      expect(find.byType(JourneyPhoto), findsNothing);
      expect(find.textContaining('Caption'), findsNothing);
      access.complete(null);
      await t.pumpAndSettle();
      expect(find.byType(JourneyPhoto), findsNothing);
      expect(
        find.textContaining('view photos from this journey'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
