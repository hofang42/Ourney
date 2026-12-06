import 'package:clock/clock.dart';
// /capture inside the real router and tab shell (A3).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ourney/app/gallery_recovery.dart';
import 'package:ourney/app/journey_clock.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../checkin/fakes.dart';
import '../reminders/reminders_fakes.dart';

void main() {
  testWidgets('cold start keeps the recovered group photo in the editor', (
    tester,
  ) async {
    final auth = FakeAuthRepository(userId: 'me');
    final files = FakeDraftFiles();
    final container = await pumpOurneyApp(
      tester,
      config: testBackendConfig,
      auth: auth,
      initialPrefs: {
        GalleryRecovery.prefsKey:
            '{"owner":"me","flow":"checkin","journey":"j1"}',
      },
      overrides: [
        lostGalleryFilesProvider.overrideWithValue(
          () async => [XFile('recovered.jpg')],
        ),
        journeysClockProvider.overrideWithValue(Clock.fixed(testNowUtc)),
        journeyRepositoryProvider.overrideWithValue(
          FakeJourneyRepository(
            journeys: [
              testJourney(
                kind: JourneyKind.group,
                visibility: JourneyVisibility.group,
              ),
            ],
          ),
        ),
        checkInRepositoryProvider.overrideWithValue(FakeCheckInRepository()),
        draftFilesProvider.overrideWithValue(files),
        notificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
        cameraSessionFactoryProvider.overrideWithValue(FakeCameraSession.new),
      ],
    );
    final router = container.read(routerProvider);
    expect(router.state.uri.path, AppRoutes.checkin);
    expect(find.byKey(const ValueKey('checkin-from-library')), findsOneWidget);
    final photo = router.state.extra! as CapturedPhoto;
    expect(photo.path, 'recovered.jpg');
    expect(photo.journeyId, 'j1');
    expect(photo.libraryOwner, 'me');
    expect(files.discarded, isEmpty);

    auth.emit('other');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('checkin-post')), findsNothing);
  });

  testWidgets('camera is released on another tab and reopened on return', (
    tester,
  ) async {
    final camera = FakeCameraSession();
    await pumpOurneyApp(
      tester,
      overrides: [
        journeysClockProvider.overrideWithValue(
          Clock.fixed(DateTime.utc(2026, 10, 16, 5)),
        ),
        journeyRepositoryProvider.overrideWithValue(FakeJourneyRepository()),
        cameraSessionFactoryProvider.overrideWithValue(() => camera),
      ],
    );
    // First launch: the in-context pre-prompt comes before the OS prompt.
    // The panel scrolls; bring the button above the camera tools first.
    await tester.ensureVisible(find.text('Cho phép camera'));
    await tester.pump();
    await tester.tap(find.text('Cho phép camera'));
    await tester.pumpAndSettle();
    expect(camera.starts, 1);
    expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);

    await tester.tap(find.text('Hành trình'));
    await tester.pumpAndSettle();
    expect(camera.stops, greaterThanOrEqualTo(1));
    expect(camera.isReady, isFalse);

    await tester.tap(find.byKey(const ValueKey('dock-snap-pill')));
    await tester.pumpAndSettle();
    expect(camera.starts, 2);
    expect(camera.isReady, isTrue);
  });
}
