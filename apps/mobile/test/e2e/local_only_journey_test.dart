// End-to-end (Wave D): the real app, router and data layer in local-only
// mode (in-memory drift database, media on a temp dir). Only the platform
// edges are faked: camera, photo compressor, notifications, device zone.
//
// fresh install -> onboarding -> capture (no journey: CTA) -> create journey
// -> capture -> check-in -> journeys timeline shows the day -> share card.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/data/data_providers.dart';
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_scheduler.dart';
import 'package:ourney/shared/time_zones.dart';
import 'package:ourney/ui/ui.dart' show UiIconButton;
import 'package:ourney_core/ourney_core.dart';

import '../app/test_helpers.dart';
import '../data/data_test_helpers.dart' show memoryDb, tempDir;
import '../features/checkin/fakes.dart' show FakeCameraSession, FakeDraftFiles;
import '../features/reminders/reminders_fakes.dart'
    show FakeNotificationGateway;

const _zone = 'Asia/Ho_Chi_Minh';

/// 1x1 PNG: a decodable image for the timeline and share card.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

/// Writes real files (the repository copies them into the media store).
class _DiskCompressor implements PhotoCompressor {
  _DiskCompressor(this.dir);

  final Directory dir;
  int n = 0;

  @override
  Future<CompressedPhoto> compress(String sourcePath) async {
    n++;
    final photo = File('${dir.path}/draft$n.jpg')..writeAsBytesSync(_png);
    final thumb = File('${dir.path}/draft${n}_t.jpg')..writeAsBytesSync(_png);
    return CompressedPhoto(photoFile: photo.path, thumbFile: thumb.path);
  }
}

void main() {
  testOurneyFlow(
    'local-only: first journey, check-in, private photo pin and share card',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 1800);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      final raw = File('${tempDir().path}/capture.png')..writeAsBytesSync(_png);
      final camera = FakeCameraSession(picturePath: raw.path);
      final notifications = FakeNotificationGateway(granted: true);
      final drafts = tempDir();
      final overrides = [
        ...dataOverrides(
          DataEnvironment(
            db: memoryDb(),
            mediaRoot: Directory('${tempDir().path}/media'),
            listenLifecycle: false,
            autoSync: false,
          ),
        ),
        cameraSessionFactoryProvider.overrideWithValue(() => camera),
        photoCompressorProvider.overrideWithValue(_DiskCompressor(drafts)),
        draftFilesProvider.overrideWithValue(FakeDraftFiles()),
        notificationGatewayProvider.overrideWithValue(notifications),
        deviceTimezoneProvider.overrideWith((ref) async => _zone),
        reminderDeviceTimezoneProvider.overrideWith((ref) async => _zone),
      ];
      var c = await pumpOurneyApp(
        tester,
        onboarded: false,
        overrides: overrides,
      );
      String path() => c.read(routerProvider).state.uri.path;
      Finder key(String k) => find.byKey(ValueKey(k));

      // File I/O needs the real event loop. Advance frames only while the
      // state this action depends on is missing; animations may run forever.
      Future<void> waitUntil(bool Function() ready, String description) async {
        final elapsed = Stopwatch()..start();
        var frames = 0;
        while (!ready()) {
          if (elapsed.elapsed >= const Duration(seconds: 30)) {
            fail(
              'Waiting for $description on ${path()} after '
              '$frames frames (${elapsed.elapsed}).',
            );
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          frames++;
        }
      }

      Future<void> waitFor(Finder finder) =>
          waitUntil(() => finder.evaluate().isNotEmpty, finder.toString());

      Future<void> tapTarget(Finder target) async {
        await waitFor(target);
        await tester.ensureVisible(target);
        await tester.pump();
        final visible = target.hitTestable();
        await waitFor(visible);
        await tester.tap(visible);
        await tester.pump();
      }

      Future<void> tap(String id) => tapTarget(key(id));

      // Fresh install: onboarding first.
      expect(path(), AppRoutes.onboarding);
      await tap('onboarding-skip');
      await waitFor(key('capture-no-journeys'));
      expect(path(), AppRoutes.capture);

      // No journey yet: the camera stays off and offers to create one.
      expect(key('capture-no-journeys'), findsOneWidget);
      expect(camera.starts, 0);
      await tapTarget(find.text('Tạo hành trình'));
      await waitFor(key('journeys-template-picker'));
      expect(key('journeys-template-picker'), findsOneWidget);

      await tap('template-${TemplateId.workout30.wireName}');
      await tap('create-choose');
      // V2 step 2 starts with the workout DNA questions (sport, measure).
      for (final c in ['sport-run', 'measure-km']) {
        await tap('dna-choice-$c');
        await tap('create-next');
      }
      // V2 five-step flow: name (2), who (3), rhythm (4), review (5).
      expect(key('journeys-create-flow'), findsOneWidget);
      for (final step in [2, 3, 4]) {
        await tap('create-next');
        await waitFor(key('create-step-body-$step'));
      }
      await tap('journey-create');
      await waitFor(key('journey-checkin'));
      expect(path(), startsWith('/journey/'));
      final journeyId = path().split('/').last;
      final journeys = await tester.runAsync(
        () => c.read(journeyRepositoryProvider).watchActive().first,
      );
      expect(journeys!.single.id, journeyId);
      expect(journeys.single.timezone, _zone);
      expect(notifications.scheduled, isEmpty, reason: 'no streak to protect');

      // "Check in now" -> capture: the camera opens after the pre-prompt.
      await tap('journey-checkin');
      await waitFor(find.text('Cho phép camera'));
      expect(path(), AppRoutes.capture);
      // The panel scrolls; bring the button above the camera tools first.
      await tapTarget(find.text('Cho phép camera'));
      await waitUntil(() => camera.isReady, 'camera ready');
      await waitFor(key('capture-journey-chip'));
      expect(camera.isReady, isTrue);
      // One journey: no disc strip (bug #5 camera V2); the name chip names it.
      expect(key('capture-journey-chip'), findsOneWidget);

      await tap('capture-shutter');
      await waitFor(key('checkin-caption'));
      expect(path(), AppRoutes.checkin);
      await tester.enterText(key('checkin-caption'), 'First training session');
      void backgroundAndReturn() {
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }

      backgroundAndReturn();
      expect(
        c.read(checkinDraftStorageProvider)!.read(journeyId)?.caption,
        'First training session',
      );
      await tap('checkin-close');
      await waitFor(key('capture-draft-cue'));
      expect(key('capture-draft-cue'), findsOneWidget);
      final retained = c.read(checkinDraftsProvider).photoFor(journeyId)!;
      expect(File(retained.path).readAsBytesSync(), orderedEquals(_png));
      expect(retained.path, isNot(raw.path));
      raw.deleteSync(); // The OS can reclaim the original camera cache.
      final prefs = c.read(sharedPreferencesProvider);
      final values = {for (final k in prefs.keys) k: prefs.get(k)!};
      final oldScheduler = c.read(reminderSchedulerProvider);
      await tester.pumpWidget(const SizedBox());
      // The resume above queued reminder work. Finish it before replacing
      // its provider container; the post assertion uses the next container.
      var remindersDrained = false;
      final drain = oldScheduler.reschedule().whenComplete(
        () => remindersDrained = true,
      );
      await waitUntil(
        () => remindersDrained,
        'finish reminders before restart',
      );
      await drain;
      c.dispose();
      c = await pumpOurneyApp(
        tester,
        overrides: overrides,
        initialPrefs: values,
      );
      c.read(routerProvider).go(AppRoutes.capture);
      await waitFor(key('capture-draft-cue'));
      await tap('capture-draft-cue');
      await waitFor(key('checkin-caption'));
      expect(
        tester.widget<TextField>(key('checkin-caption')).controller!.text,
        'First training session',
      );
      final beforePost = await tester.runAsync(
        () =>
            c.read(checkInRepositoryProvider).watchForJourney(journeyId).first,
      );
      expect(beforePost, isEmpty);
      await tap('checkin-post');
      await waitFor(key('checkin-success'));
      expect(key('checkin-success'), findsOneWidget);
      backgroundAndReturn();
      expect(c.read(checkinDraftStorageProvider)!.read(journeyId), isNull);
      await tap('checkin-done');
      await waitUntil(
        () => path() == AppRoutes.capture,
        'capture route after posting',
      );
      expect(path(), AppRoutes.capture);

      final now = DateTime.now();
      final today = localDateOf(now, timeZoneOffsetAt(_zone, now));
      final saved = await tester.runAsync(
        () =>
            c.read(checkInRepositoryProvider).watchForJourney(journeyId).first,
      );
      expect(saved!.single.localDate, today);
      expect(saved.single.caption, 'First training session');
      expect(c.read(checkinDraftStorageProvider)!.read(journeyId), isNull);
      expect(File(saved.single.localPhotoFile!).existsSync(), isTrue);

      // Reminders were rescheduled after the check-in: the 21:00 alert now
      // protects tomorrow, nothing is left for today.
      await waitUntil(
        () => notifications.scheduled.isNotEmpty,
        'post-check-in reminders',
      );
      expect(notifications.scheduled, isNotEmpty);
      expect(
        notifications.scheduled.values.map(
          (n) => localDateOf(n.fireAt, timeZoneOffsetAt(_zone, n.fireAt)),
        ),
        everyElement(isNot(today)),
      );

      // Journeys tab: the timeline shows the day as checked in.
      await tapTarget(find.text('Hành trình'));
      await waitFor(key('journey-card-$journeyId'));
      await tap('journey-card-$journeyId');
      await waitFor(key('day-$today'));
      expect(path(), AppRoutes.journey(journeyId));
      expect(key('journey-timeline'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester.getSemantics(key('day-$today')),
        isSemantics(isButton: true),
        reason: 'only checked-in days are tappable',
      );
      semantics.dispose();

      // Keep this journey's real database and media store for the pin round trip.
      final original = File(saved.single.localPhotoFile!);
      final originalBytes = original.readAsBytesSync();
      final enabledPin = find.byWidgetPredicate(
        (w) =>
            w is UiIconButton &&
            w.key == const ValueKey('day-photo-pin') &&
            w.onPressed != null,
        description: 'enabled photo pin button',
      );
      await tap('day-$today');
      await tapTarget(enabledPin);
      await waitFor(key('pin-image'));
      expect(key('pin-image'), findsOneWidget);

      final label = find.byType(TextField);
      await tester.ensureVisible(label);
      await tester.enterText(label, 'Van bếp tầng hai');
      await tester.pump();
      await tapTarget(find.text('Lưu'));
      await waitFor(find.text('Ẩn ghim'));
      expect(key('photo-pin-marker'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await waitUntil(
        () => key('pin-image').evaluate().isEmpty,
        'close pin editor',
      );
      await tapTarget(enabledPin);
      await waitFor(find.text('Ẩn ghim'));
      expect(find.text('Van bếp tầng hai'), findsOneWidget);
      await tapTarget(find.text('Ẩn ghim'));
      expect(key('photo-pin-marker'), findsNothing);
      await tapTarget(find.text('Hiện ghim'));
      expect(key('photo-pin-marker'), findsOneWidget);
      await tapTarget(find.text('Bỏ ghim'));
      await waitFor(find.text('Bỏ ghim này?'));
      expect(find.text('Bỏ ghim này?'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await waitUntil(
        () => find.text('Bỏ ghim này?').evaluate().isEmpty,
        'dismiss pin confirmation',
      );
      expect(key('photo-pin-marker'), findsOneWidget);
      expect(find.text('Van bếp tầng hai'), findsOneWidget);
      await tapTarget(find.text('Bỏ ghim'));
      await tap('confirm-remove-photo-pin');
      await waitUntil(
        () => key('photo-pin-marker').evaluate().isEmpty,
        'remove photo pin',
      );
      expect(find.text('Van bếp tầng hai'), findsNothing);
      expect(key('photo-pin-marker'), findsNothing);
      expect(original.readAsBytesSync(), orderedEquals(originalBytes));
      await tester.binding.handlePopRoute();
      await waitFor(key('day-photo-pin').hitTestable());
      await tester.binding.handlePopRoute();

      // The share screen can render before the selected original decodes.
      await tap('journey-share');
      final screen = key('share-card-screen');
      await waitFor(screen);
      expect(path(), AppRoutes.share(journeyId));
      expect(screen, findsOneWidget);
      final preview = key('share-card-preview-story');
      await waitFor(preview);
      expect(preview, findsOneWidget);
      expect(
        find.descendant(of: preview, matching: key('share-card-photo')),
        findsOneWidget,
      );
      // The picker reads the same file separately. Let its frame arrive
      // before teardown removes the temporary media directory on Windows.
      final thumbnail = find.descendant(
        of: key('share-card-photo-${saved.single.id}'),
        matching: find.byWidgetPredicate(
          (w) => w is RawImage && w.image != null,
        ),
      );
      await waitFor(thumbnail);
      expect(thumbnail, findsOneWidget);
    },
  );
}
