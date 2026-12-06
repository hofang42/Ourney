import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/data/db/app_database.dart';
import 'package:ourney/features/journeys/data/photo_pin.dart';
import 'package:ourney/features/journeys/journeys_paths.dart';

import 'journeys_fakes.dart';

class _Store extends Fake implements PhotoPinStore {
  PhotoPinRow? pin;
  final changes = StreamController<PhotoPinRow?>.broadcast();
  @override
  Stream<PhotoPinRow?> watch(PhotoPinScope scope) async* {
    yield pin;
    yield* changes.stream;
  }

  @override
  Future<void> write(PhotoPinScope scope, PhotoPinRow? value) async {
    pin = value;
    changes.add(value);
  }
}

void main() {
  testWidgets(
    'place a pin inside a wide image, resize, hide, edit, remove and revoke access',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('photo-pin');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/photo.png')
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAgAAAACCAYAAABllJ3tAAAAAXNSR0IArs4c6QAAAARn'
            'QU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAA2SURBVBhXBcFBAQAgEMOw'
            'KZmIvlGCEpSg5JRgqCRJsMEV3METvMEJvmBSbHEVd/EUb3GKr/gBJv8akeRldWwAAAAA'
            'SUVORK5CYII=',
          ),
        );
      await t.pumpWidget(const SizedBox());
      await t.runAsync(
        () => precacheImage(FileImage(file), t.element(find.byType(SizedBox))),
      );
      final j = testJourney();
      final photo = testCheckIn(j.id, testToday);
      final photos = FakeCheckInRepository([photo]);
      final store = _Store();
      addTearDown(store.changes.close);
      await pumpJourneys(
        t,
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
        checkIns: photos,
        location: JourneysPaths.day(j.id, testToday),
        locale: const Locale('en'),
        extraOverrides: [
          mediaFileProvider.overrideWith((_, _) => file.path),
          photoPinStoreProvider.overrideWithValue(store),
        ],
      );
      Future<void> tap(String name) async {
        final item = find.text(name).last;
        await Scrollable.ensureVisible(t.element(item), alignment: .5);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await t.tap(find.bySemanticsLabel('Pin a photo detail'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Position from the left'), findsOneWidget);
      expect(find.bySemanticsLabel('Position from the top'), findsOneWidget);
      final image = find.byKey(const ValueKey('pin-image'));
      await Scrollable.ensureVisible(t.element(image));
      await t.pumpAndSettle();
      final rect = t.getRect(image);
      expect(rect.width / rect.height, closeTo(4, .01));
      await t.tapAt(rect.topLeft + Offset(rect.width * .75, rect.height * .25));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Kitchen valve');
      await tap('Save');
      expect(store.pin?.x, closeTo(.75, .01));
      expect(store.pin?.y, closeTo(.25, .01));
      expect(
        find.bySemanticsLabel('75% from the left, 25% from the top'),
        findsOneWidget,
      );
      final marker = find.byKey(const ValueKey('photo-pin-marker'));
      t.view.physicalSize = const Size(640, 360);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(t.element(image), alignment: .5);
      await t.pumpAndSettle();
      final resized = t.getRect(image);
      expect(
        (t.getCenter(marker).dx - resized.left) / resized.width,
        closeTo(.75, .01),
      );
      final viewer = find.byType(InteractiveViewer);
      final gesture = await t.startGesture(
        resized.center - const Offset(10, 0),
      );
      final other = await t.startGesture(resized.center + const Offset(10, 0));
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(-6, 0));
        await other.moveBy(const Offset(6, 0));
        await t.pump(const Duration(milliseconds: 30));
      }
      await gesture.up();
      await other.up();
      await t.pumpAndSettle();
      expect(viewer, findsOneWidget);
      final zoomed = t.getRect(image);
      expect(zoomed.width, greaterThan(resized.width));
      expect(
        (t.getCenter(marker).dx - zoomed.left) / zoomed.width,
        closeTo(.75, .01),
      );
      await tap('Hide pin');
      expect(marker, findsNothing);
      await tap('Show pin');
      await tap('Edit');
      await t.enterText(find.byType(TextField), 'New label');
      await tap('Save');
      expect(store.pin?.label, 'New label');
      await tap('Remove pin');
      expect(store.pin?.label, 'New label');
      expect(find.text('Remove this pin?'), findsOneWidget);
      await tap('Cancel');
      expect(find.text('New label'), findsOneWidget);
      await tap('Remove pin');
      await tap('Remove pin');
      expect(store.pin, isNull);
      await tap('Pin a photo detail');
      await t.enterText(find.byType(TextField), 'Private note');
      await tap('Save');
      expect(find.text('Private note'), findsOneWidget);
      photos.replaceAll([]);
      await t.pumpAndSettle();
      expect(image, findsNothing);
      expect(find.text('Private note'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
