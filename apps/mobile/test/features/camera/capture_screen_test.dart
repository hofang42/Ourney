import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ourney/app/gallery_recovery.dart';
import 'package:ourney/app/providers.dart' show checkInRepositoryProvider;
import 'package:ourney/features/camera/camera_providers.dart';
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/camera/capture_services.dart';
import 'package:ourney/features/camera/routes.dart';
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/checkin_clock.dart';
import 'package:ourney/features/checkin/checkin_controller.dart'
    show checkinJourneyProvider;
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/checkin/post_extras.dart';
import 'package:ourney/features/checkin/routes.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/test_helpers.dart';
import '../../data/data_test_helpers.dart' show tempDir;
import '../checkin/fakes.dart';
import '../reminders/reminders_fakes.dart' show FakeNotificationGateway;

void main() {
  late FakeCameraSession camera;
  late FakeGalleryPicker gallery;
  late FakeSettingsOpener settings;
  late FakeJourneyRepository journeys;
  late RouteLog log;
  late SharedPreferencesWithCache prefs;

  setUp(() {
    camera = FakeCameraSession();
    gallery = FakeGalleryPicker();
    settings = FakeSettingsOpener();
    journeys = FakeJourneyRepository(
      journeys: [
        testJourney(),
        testJourney(id: 'j2', title: 'Học tiếng Anh'),
      ],
    );
    log = RouteLog();
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Map<String, Object> prefsValues = const {CameraPrefs.permissionAsked: true},
    String location = '/capture',
    bool compose = false,
    DraftFiles? draftFiles,
    AppSettingsOpener? settingsOpener,
    Locale locale = const Locale('vi'),
    List<Override> overrides = const [],
  }) async {
    prefs = await testPrefs(prefsValues);
    final container = ProviderContainer(
      overrides: [
        ...baseOverrides(
          prefs: prefs,
          draftFiles: draftFiles,
          journeys: journeys,
          checkIns: compose ? FakeCheckInRepository() : null,
        ),
        checkinClockProvider.overrideWithValue(FakeCheckinClock()),
        cameraSessionFactoryProvider.overrideWithValue(() => camera),
        galleryPickerProvider.overrideWithValue(gallery),
        appSettingsOpenerProvider.overrideWithValue(settingsOpener ?? settings),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      routedTestApp(
        container: container,
        routes: [...cameraRoutes, if (compose) ...checkinRoutes],
        initialLocation: location,
        locale: locale,
        log: log,
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  CapturedPhoto lastPhoto() => log.extras.last! as CapturedPhoto;

  group('pending capture', () {
    final shutter = find.byKey(const ValueKey('capture-shutter'));
    final library = find.byKey(const ValueKey('capture-gallery'));
    final retry = find.byKey(const ValueKey('capture-retry'));
    late _PendingCamera pending;
    late FakeDraftFiles files;

    setUp(() {
      camera = pending = _PendingCamera();
      files = FakeDraftFiles();
    });

    testWidgets('timeout releases gallery while native stop is pending', (
      tester,
    ) async {
      await pump(tester, location: '/capture?journeyId=j2', draftFiles: files);
      pending.stopGate = Completer<void>();
      await tester.tap(shutter);
      await tester.pump(const Duration(milliseconds: 9999));
      expect(pending.shots, hasLength(1));
      expect(tester.widget<UiLibraryThumb>(library).onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Chụp ảnh mất quá nhiều thời gian.'), findsOneWidget);
      expect(retry, findsOneWidget);
      await tester.tap(library);
      await tester.pumpAndSettle();
      expect(lastPhoto().journeyId, 'j2');
      expect(lastPhoto().fromLibrary, isTrue);
      expect(lastPhoto().path, '/tmp/library.jpg');

      pending.shots.single.complete('/tmp/late.jpg');
      pending.stopGate!.complete();
      await tester.pumpAndSettle();
      expect(log.extras.whereType<CapturedPhoto>(), hasLength(1));
      expect(files.discarded, ['/tmp/late.jpg']);
    });

    testWidgets('late native error leaves a retried shutter in flight', (
      tester,
    ) async {
      await pump(tester, draftFiles: files, locale: const Locale('en'));
      await tester.tap(shutter);
      await tester.pump(const Duration(seconds: 10));
      expect(camera.stops, 1);
      expect(
        find.text('Try again or choose a photo from your library.'),
        findsOneWidget,
      );
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(camera.starts, 2);
      await tester.tap(shutter);
      await tester.pump();
      expect(pending.shots, hasLength(2));
      pending.shots.first.completeError(StateError('old controller closed'));
      await tester.pump();
      expect(tester.widget<UiShutter>(shutter).onPressed, isNull);
      expect(tester.widget<UiLibraryThumb>(library).onPressed, isNull);
      pending.shots.last.complete('/tmp/retry.jpg');
      await tester.pumpAndSettle();
      expect(log.extras.whereType<CapturedPhoto>(), hasLength(1));
      expect(lastPhoto().path, '/tmp/retry.jpg');
      expect(lastPhoto().fromLibrary, isFalse);
      expect(files.discarded, isEmpty);
    });

    testWidgets('native result during navigation leaves destination on top', (
      tester,
    ) async {
      await pump(tester, draftFiles: files);
      final router = GoRouter.of(tester.element(shutter));
      await tester.tap(shutter);
      await tester.pump();
      unawaited(router.push<void>('/journeys/new'));
      await tester.pump();
      pending.shots.single.complete('/tmp/left.jpg');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stub-journeys-new')), findsOneWidget);
      expect(log.extras.whereType<CapturedPhoto>(), isEmpty);
      expect(files.discarded, ['/tmp/left.jpg']);
      router.pop();
      await tester.pumpAndSettle();
      expect(tester.widget<UiShutter>(shutter).onPressed, isNotNull);
    });

    testWidgets(
      'late result after leaving and returning preserves a lens switch',
      (tester) async {
        await pump(tester, draftFiles: files);
        final router = GoRouter.of(tester.element(shutter));
        await tester.tap(shutter);
        await tester.pump();
        unawaited(router.push<void>('/journeys/new'));
        await tester.pumpAndSettle();
        router.pop();
        await tester.pumpAndSettle();
        camera.startGate = Completer<void>();
        await tester.tap(find.byKey(const ValueKey('capture-switch')));
        await tester.pump();
        expect(camera.starts, 3);
        pending.shots.single.complete('/tmp/old-lens.jpg');
        await tester.pump(const Duration(seconds: 11));
        expect(tester.widget<UiLibraryThumb>(library).onPressed, isNull);
        expect(files.discarded, ['/tmp/old-lens.jpg']);
        expect(log.extras.whereType<CapturedPhoto>(), isEmpty);
        camera.startGate!.complete();
        await tester.pumpAndSettle();
        expect(camera.isFront, isTrue);
        expect(tester.widget<UiShutter>(shutter).onPressed, isNotNull);
      },
    );

    testWidgets(
      'switching journeys abandons a shot and preserves a busy picker',
      (tester) async {
        final picker = _PendingPicker();
        gallery = picker;
        await pump(tester, draftFiles: files);
        await tester.tap(shutter);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
        await tester.pumpAndSettle();
        await tester.tap(library);
        await tester.pump();
        expect(picker.calls, 1);
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        pending.shots.single.complete('/tmp/other-journey.jpg');
        await tester.pump(const Duration(seconds: 11));
        expect(tester.widget<UiLibraryThumb>(library).onPressed, isNull);
        expect(log.extras.whereType<CapturedPhoto>(), isEmpty);
        expect(files.discarded, ['/tmp/other-journey.jpg']);
        picker.resultGate.complete('/tmp/chosen.jpg');
        await tester.pumpAndSettle();
        expect(lastPhoto().journeyId, 'j2');
        expect(lastPhoto().path, '/tmp/chosen.jpg');
      },
    );

    testWidgets('late flash setup cannot take a picture after timeout', (
      tester,
    ) async {
      await pump(tester);
      pending.flashGate = Completer<void>();
      await tester.tap(shutter);
      await tester.pump(const Duration(seconds: 10));
      pending.flashGate!.complete();
      await tester.pump();
      expect(pending.shots, isEmpty);
      expect(tester.widget<UiLibraryThumb>(library).onPressed, isNotNull);
    });

    testWidgets(
      'changing the requested journey during draft copy discards both files',
      (tester) async {
        final storage = _PendingStorage();
        await pump(
          tester,
          location: '/capture?journeyId=j1',
          draftFiles: files,
          overrides: [checkinDraftStorageProvider.overrideWithValue(storage)],
        );
        final router = GoRouter.of(tester.element(shutter));
        await tester.tap(shutter);
        await tester.pump();
        pending.shots.single.complete('/tmp/raw.jpg');
        await tester.pump();
        expect(storage.copied, '/tmp/raw.jpg');
        router.go('/capture?journeyId=j2');
        await tester.pumpAndSettle();
        storage.result.complete('/drafts/retained.jpg');
        await tester.pumpAndSettle();
        expect(log.extras.whereType<CapturedPhoto>(), isEmpty);
        expect(files.discarded, ['/tmp/raw.jpg', '/drafts/retained.jpg']);
        expect(prefs.getString(CameraPrefs.lastJourneyId), 'j2');
      },
    );
  });

  testWidgets(
    'restored gallery photo opens the original journey once even with camera access denied',
    (tester) async {
      camera.failure = CameraFailure.permissionDenied;
      var reads = 0;
      await pump(
        tester,
        prefsValues: {
          CameraPrefs.permissionAsked: true,
          CameraPrefs.lastJourneyId: 'j2',
          GalleryRecovery.prefsKey:
              '{"owner":"local","flow":"checkin","journey":"j1"}',
        },
        overrides: [
          lostGalleryFilesProvider.overrideWithValue(() async {
            reads++;
            return [XFile('recovered.jpg')];
          }),
        ],
      );
      expect(log.extras.whereType<CapturedPhoto>(), hasLength(1));
      expect(lastPhoto().journeyId, 'j1');
      expect(lastPhoto().path, 'recovered.jpg');
      expect(lastPhoto().fromLibrary, isTrue);
      expect(prefs.containsKey(GalleryRecovery.prefsKey), isFalse);
      expect(reads, 1);
      expect(gallery.calls, 0);
    },
  );

  for (final (label, context) in [
    ('missing intent', null),
    ('damaged intent', '{'),
    (
      'unavailable journey',
      '{"owner":"local","flow":"checkin","journey":"gone"}',
    ),
  ]) {
    testWidgets('recovery requires a new choice for $label', (tester) async {
      await pump(
        tester,
        prefsValues: {
          CameraPrefs.permissionAsked: true,
          GalleryRecovery.prefsKey: ?context,
        },
        overrides: [
          lostGalleryFilesProvider.overrideWithValue(
            () async => [XFile('orphan.jpg')],
          ),
        ],
      );
      expect(find.text('Chọn nơi dùng ảnh'), findsOneWidget);
      expect(log.extras.whereType<CapturedPhoto>(), isEmpty);
      Navigator.of(tester.element(find.text('Chọn nơi dùng ảnh'))).pop(false);
      await tester.pumpAndSettle();
      expect(gallery.calls, 0);
      expect(find.text('Chọn nơi dùng ảnh'), findsNothing);
    });
  }

  testWidgets(
    'camera discard after restart touches only the confirmed journey draft',
    (t) async {
      final root = tempDir();
      final storage = CheckinDraftStorage(root, 'local');
      final other = CheckinDraftStorage(root, 'other');
      final files = LocalDraftFiles(rootsOf: () async => [root.path]);
      final extras = PostExtrasController();
      addTearDown(extras.dispose);
      Future<String> seed(CheckinDraftStorage target, String id) async {
        final source = File('${root.path}/source.jpg')
          ..writeAsBytesSync([1, 2, 3]);
        final path = await target.copyPhoto(source.path);
        target.save((
          photo: CapturedPhoto(
            journeyId: id,
            path: path,
            capturedAt: testNowUtc,
          ),
          caption: 'Keep this',
          metric: '15',
          extras: extras.draft,
        ));
        return path;
      }

      late String saved;
      late String sibling;
      late String foreign;
      await t.runAsync(() async {
        saved = await seed(storage, 'j1');
        sibling = await seed(storage, 'j2');
        foreign = await seed(other, 'j1');
      });
      camera.failure = CameraFailure.permissionDenied;
      await pump(
        t,
        draftFiles: files,
        overrides: [checkinDraftStorageProvider.overrideWithValue(storage)],
      );
      final discard = find.byKey(const ValueKey('capture-draft-discard'));
      await t.tap(discard);
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(storage.read('j1')?.photo.path, saved);
      await t.tap(discard);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('capture-draft-confirm')));
      await t.pumpAndSettle();
      expect(CheckinDraftStorage(root, 'local').read('j1'), isNull);
      expect(find.byKey(const ValueKey('capture-draft-cue')), findsNothing);
      await t.runAsync(() async {
        // File deletion is scheduled after the manifest commit.
        for (var i = 0; i < 100 && File(saved).existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(File(saved).existsSync(), isFalse);
      expect(storage.read('j2')?.photo.path, sibling);
      expect(other.read('j1')?.photo.path, foreign);
      expect(File(sibling).existsSync() && File(foreign).existsSync(), isTrue);
    },
  );

  testWidgets('opens the camera at once and shows the preview (FR-C1)', (
    tester,
  ) async {
    await pump(tester);
    expect(camera.starts, 1);
    expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-chip-j1')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-chip-j2')), findsOneWidget);
  });

  testWidgets('shutter has an accessible label naming the journey (NFR-5)', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
      find.bySemanticsLabel('Chụp ảnh check-in cho Chạy bộ'),
      findsOneWidget,
    );
    expect(find.byTooltip('Đổi camera trước/sau'), findsOneWidget);
    expect(find.byTooltip('Chọn ảnh từ thư viện'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('shutter opens /checkin with the photo and remembers journey', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();

    expect(camera.pictures, 1);
    expect(find.byKey(const ValueKey('stub-checkin')), findsOneWidget);
    final photo = lastPhoto();
    expect(photo.journeyId, 'j2');
    expect(photo.fromLibrary, isFalse);
    expect(photo.path, '/tmp/shot1.jpg');
    expect(prefs.getString(CameraPrefs.lastJourneyId), 'j2');
  });

  testWidgets('system back preserves the draft for the same journey', (
    tester,
  ) async {
    final container = await pump(tester, compose: true);
    final files = container.read(draftFilesProvider) as FakeDraftFiles;
    final shutter = find.byKey(const ValueKey('capture-shutter'));
    final caption = find.byKey(const ValueKey('checkin-caption'));

    await tester.tap(find.byKey(const ValueKey('capture-switch')));
    await tester.pumpAndSettle();
    await tester.tap(shutter);
    await tester.pumpAndSettle();
    await tester.enterText(caption, 'Bản nháp của mình');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(shutter, findsOneWidget);
    expect(find.byKey(const ValueKey('capture-draft-cue')), findsOneWidget);
    expect(find.text('Bản nháp · chạm để mở lại'), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-draft-discard')), findsOneWidget);
    expect(files.discarded, isEmpty);

    await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('capture-draft-cue')), findsNothing);
    await tester.tap(shutter);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(caption).controller!.text, isEmpty);
    expect(camera.pictures, 2);
    await tester.tap(find.byKey(const ValueKey('checkin-close')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('journey-chip-j1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('capture-draft-cue')), findsOneWidget);
    await tester.tap(shutter);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(caption).controller!.text,
      'Bản nháp của mình',
    );
    expect(camera.pictures, 2);
    expect(files.discarded, isEmpty);

    await tester.tap(find.byKey(const ValueKey('checkin-retake')));
    await tester.pumpAndSettle();
    expect(camera.isFront, isTrue);
    await tester.tap(find.byKey(const ValueKey('retake-switch')));
    await tester.pumpAndSettle();
    expect(camera.isFront, isFalse);
    expect(files.discarded, isEmpty);
    await tester.tap(find.byKey(const ValueKey('retake-shutter')));
    await tester.pumpAndSettle();
    expect(files.discarded, isEmpty);
    await tester.tap(find.byKey(const ValueKey('retake-accept')));
    await tester.pumpAndSettle();
    expect(camera.pictures, 3);
    expect(files.discarded, ['/tmp/shot1.jpg']);
    expect(
      tester.widget<TextField>(caption).controller!.text,
      'Bản nháp của mình',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      container.read(checkinDraftsProvider).photoFor('j1')?.path,
      '/tmp/shot3.jpg',
    );
    await tester.tap(shutter);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(caption).controller!.text,
      'Bản nháp của mình',
    );
    expect(camera.pictures, 3);
  });

  testWidgets(
    'trying a gallery photo preserves the camera draft and all its fields',
    (tester) async {
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            templateId: TemplateId.weightLoss,
            metricName: 'Cân nặng',
            metricUnit: 'kg',
          ),
        ],
      );
      final container = await pump(tester, compose: true);
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      final shutter = find.byKey(const ValueKey('capture-shutter'));
      final caption = find.byKey(const ValueKey('checkin-caption'));
      final metric = find.byKey(const ValueKey('checkin-metric'));
      final moodLight = find.byKey(const ValueKey('checkin-mood-light'));

      await tester.tap(shutter);
      await tester.pumpAndSettle();
      await tester.enterText(caption, 'Nháp giảm cân');
      await tester.enterText(metric, '64,5');
      await tester.ensureVisible(moodLight);
      await tester.tap(moodLight);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      expect(files.discarded, isEmpty);
      expect(find.byKey(const ValueKey('capture-draft-cue')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('capture-draft-discard')),
        findsOneWidget,
      );

      final drafts = container.read(checkinDraftsProvider);
      final cameraPhoto = drafts.photoFor('j1')!;
      final discard = find.byKey(const ValueKey('capture-draft-discard'));
      await tester.tap(discard);
      await tester.pumpAndSettle();
      expect(find.text('Giữ bản nháp'), findsOneWidget);
      expect(files.discarded, isEmpty);
      await tester.tap(find.text('Giữ bản nháp'));
      await tester.pumpAndSettle();
      await tester.tap(discard);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(drafts.photoFor('j1'), same(cameraPhoto));
      gallery.error = StateError('picker unavailable');
      await tester.tap(find.byKey(const ValueKey('capture-gallery')));
      await tester.pumpAndSettle();
      expect(drafts.photoFor('j1'), same(cameraPhoto));
      expect(files.discarded, isEmpty);

      gallery.error = null;
      await tester.tap(find.byKey(const ValueKey('capture-gallery-retry')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('checkin-from-library')),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(caption).controller!.text, isEmpty);
      expect(tester.widget<UiChip>(moodLight).selected, isFalse);
      expect(drafts.photoFor('j1'), same(cameraPhoto));
      expect(files.discarded, isEmpty);
      await tester.enterText(caption, 'Thử ảnh khác');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(files.discarded, ['/tmp/library.jpg']);

      // Reopen via the visible draft cue: caption, metric, and mood restore.
      await tester.tap(find.byKey(const ValueKey('capture-draft-cue')));
      await tester.pumpAndSettle();
      expect(camera.pictures, 1);
      expect(
        tester.widget<TextField>(caption).controller!.text,
        'Nháp giảm cân',
      );
      final metricField = tester.widget<EditableText>(
        find.descendant(
          of: metric,
          matching: find.byType(EditableText),
          matchRoot: true,
        ),
      );
      expect(metricField.controller.text, '64,5');
      expect(tester.widget<UiChip>(moodLight).selected, isTrue);

      // Close again, then discard the draft from the camera cue.
      await tester.ensureVisible(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('capture-draft-discard')));
      await tester.pumpAndSettle();
      expect(files.discarded, ['/tmp/library.jpg']);
      await tester.tap(find.byKey(const ValueKey('capture-draft-confirm')));
      await tester.pumpAndSettle();
      expect(files.discarded, ['/tmp/library.jpg', cameraPhoto.path]);
      expect(find.byKey(const ValueKey('capture-draft-cue')), findsNothing);

      // Tapping shutter now takes a fresh camera photo with empty fields.
      await tester.tap(shutter);
      await tester.pumpAndSettle();
      expect(camera.pictures, 2);
      expect(tester.widget<TextField>(caption).controller!.text, isEmpty);
      final freshMetric = tester.widget<EditableText>(
        find.descendant(
          of: metric,
          matching: find.byType(EditableText),
          matchRoot: true,
        ),
      );
      expect(freshMetric.controller.text, isEmpty);
      expect(tester.widget<UiChip>(moodLight).selected, isFalse);
    },
  );

  testWidgets(
    'posting a gallery photo in another journey keeps the camera draft',
    (tester) async {
      final container = await pump(
        tester,
        compose: true,
        overrides: [
          photoCompressorProvider.overrideWithValue(FakePhotoCompressor()),
          notificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(granted: true),
          ),
        ],
      );
      final drafts = container.read(checkinDraftsProvider);
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      final caption = find.byKey(const ValueKey('checkin-caption'));
      await tester.tap(find.byKey(const ValueKey('capture-shutter')));
      await tester.pumpAndSettle();
      await tester.enterText(caption, 'Nháp hành trình A');
      await tester.tap(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      final cameraPhoto = drafts.photoFor('j1')!;

      await tester.tap(find.byKey(const ValueKey('journey-chip-j2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('capture-gallery')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(caption).controller!.text, isEmpty);
      await tester.tap(find.byKey(const ValueKey('checkin-post')));
      await tester.pumpAndSettle();
      final checkIns =
          container.read(checkInRepositoryProvider) as FakeCheckInRepository;
      expect(checkIns.submitted.single.journeyId, 'j2');
      expect(checkIns.submitted.single.fromLibrary, isTrue);
      expect(files.discarded, [
        '/tmp/library.jpg.1080.jpg',
        '/tmp/library.jpg.thumb.jpg',
        '/tmp/library.jpg',
      ]);
      expect(drafts.photoFor('j2'), isNull);
      expect(drafts.photoFor('j1'), same(cameraPhoto));
    },
  );

  testWidgets(
    'library pick is discarded on back or close and never hijacks the camera shutter',
    (tester) async {
      final container = await pump(tester, compose: true);
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      final shutter = find.byKey(const ValueKey('capture-shutter'));
      final caption = find.byKey(const ValueKey('checkin-caption'));

      await tester.tap(find.byKey(const ValueKey('capture-gallery')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('checkin-from-library')),
        findsOneWidget,
      );
      await tester.enterText(caption, 'Ảnh thư viện');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(files.discarded, ['/tmp/library.jpg']);
      expect(find.byKey(const ValueKey('capture-draft-cue')), findsNothing);

      // Pick from library again and close via ✕: also discarded.
      await tester.tap(find.byKey(const ValueKey('capture-gallery')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      expect(files.discarded, ['/tmp/library.jpg', '/tmp/library.jpg']);
      expect(find.byKey(const ValueKey('capture-draft-cue')), findsNothing);

      // Shutter takes a fresh live camera shot immediately.
      await tester.tap(shutter);
      await tester.pumpAndSettle();
      expect(camera.pictures, 1);
      expect(find.byKey(const ValueKey('checkin-from-library')), findsNothing);
      expect(tester.widget<TextField>(caption).controller!.text, isEmpty);
    },
  );

  testWidgets(
    'system back while the checkin journey is still loading preserves the camera draft',
    (tester) async {
      final pending = Completer<Journey?>();
      final container = await pump(
        tester,
        compose: true,
        overrides: [
          checkinJourneyProvider('j1')
              .overrideWith((ref) => Stream.fromFuture(pending.future)),
        ],
      );
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      final shutter = find.byKey(const ValueKey('capture-shutter'));

      await tester.tap(shutter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(UiSpinner), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(files.discarded, isEmpty);
      expect(
        container.read(checkinDraftsProvider).photoFor('j1')?.path,
        '/tmp/shot1.jpg',
      );
      expect(find.byKey(const ValueKey('capture-draft-cue')), findsOneWidget);
    },
  );

  testWidgets('remembers the last journey across launches', (tester) async {
    await pump(
      tester,
      prefsValues: {
        CameraPrefs.permissionAsked: true,
        CameraPrefs.lastJourneyId: 'j2',
      },
    );
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();
    expect(lastPhoto().journeyId, 'j2');
  });

  testWidgets('journeyId query parameter preselects that journey', (
    tester,
  ) async {
    await pump(
      tester,
      location: '/capture?journeyId=j2',
      prefsValues: {
        CameraPrefs.permissionAsked: true,
        CameraPrefs.lastJourneyId: 'j1',
      },
    );
    await tester.tap(find.byKey(const ValueKey('capture-shutter')));
    await tester.pumpAndSettle();
    expect(lastPhoto().journeyId, 'j2');
  });

  testWidgets('library pick is dated when the picker returns (FR-C3)', (
    tester,
  ) async {
    final picker = _PendingPicker();
    gallery = picker;
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('capture-gallery')));
    await tester.pump();
    expect(picker.calls, 1);
    await tester.pump(const Duration(seconds: 2));
    final pickedAt = clock.now().toUtc();
    picker.resultGate.complete('/tmp/library.jpg');
    await tester.pumpAndSettle();
    expect(lastPhoto().fromLibrary, isTrue);
    expect(lastPhoto().path, '/tmp/library.jpg');
    expect(lastPhoto().capturedAt, pickedAt);
  });

  testWidgets(
    'gallery failure is announced and a retry opens the selected photo once',
    (tester) async {
      final handle = tester.ensureSemantics();
      camera.failure = CameraFailure.permissionDenied;
      gallery.error = StateError('picker unavailable');
      await pump(tester, location: '/capture?journeyId=j2');
      final button = find.byKey(const ValueKey('capture-gallery'));
      await tester.tap(button);
      await tester.pumpAndSettle();
      const message = 'Chưa mở được thư viện ảnh.';
      expect(find.bySemanticsLabel(message), findsOneWidget);
      expect(
        tester.getSemantics(find.text(message)).flagsCollection.isLiveRegion,
        isTrue,
      );
      expect(log.extras.whereType<CapturedPhoto>(), isEmpty);
      expect(settings.opened, 0);

      gallery.error = null;
      final retry = find.byKey(const ValueKey('capture-gallery-retry'));
      await tester.tap(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(gallery.calls, 2);
      expect(log.extras.whereType<CapturedPhoto>(), hasLength(1));
      expect(lastPhoto().journeyId, 'j2');
      expect(lastPhoto().path, '/tmp/library.jpg');
      expect(lastPhoto().fromLibrary, isTrue);
      handle.dispose();
    },
  );

  testWidgets('cancelling the library picker leaves the shutter draft intact', (
    tester,
  ) async {
    gallery = FakeGalleryPicker(null);
    final container = await pump(tester, compose: true);
    final files = container.read(draftFilesProvider) as FakeDraftFiles;
    final shutter = find.byKey(const ValueKey('capture-shutter'));
    final caption = find.byKey(const ValueKey('checkin-caption'));
    await tester.tap(shutter);
    await tester.pumpAndSettle();
    await tester.enterText(caption, 'Giữ ảnh này');
    await tester.tap(find.byKey(const ValueKey('checkin-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('capture-gallery')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('capture-gallery-retry')), findsNothing);
    expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-draft-cue')), findsOneWidget);
    await tester.tap(shutter);
    await tester.pumpAndSettle();
    expect(camera.pictures, 1);
    expect(tester.widget<TextField>(caption).controller!.text, 'Giữ ảnh này');
    expect(files.discarded, isEmpty);
  });

  testWidgets('flash cycles off, auto, on (FR-C2)', (tester) async {
    await pump(tester);
    expect(find.byTooltip('Đèn flash: tắt'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-flash')));
    await tester.pump();
    expect(find.byTooltip('Đèn flash: tự động'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-flash')));
    await tester.pump();
    expect(find.byTooltip('Đèn flash: bật'), findsOneWidget);
    expect(camera.flashes.last, FlashSetting.on);
  });

  testWidgets('switch lens restarts on the front camera (FR-C2)', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('capture-switch')));
    await tester.pumpAndSettle();
    expect(camera.isFront, isTrue);
    expect(camera.starts, 2);
    // Front lens: no flash toggle.
    expect(find.byKey(const ValueKey('capture-flash')), findsNothing);
  });

  group('permission', () {
    void returnFromBackground(WidgetTester tester) {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    void mockCameraAccess(
      WidgetTester tester,
      FutureOr<String> Function() status, {
      bool grantOnly = false,
    }) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(PlatformSettingsOpener.channel, (
        call,
      ) async {
        return switch (call.method) {
          'cameraPermissionStatus' when !grantOnly => await status(),
          'cameraGranted' => await status() == 'granted',
          _ => throw MissingPluginException(),
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          PlatformSettingsOpener.channel,
          null,
        ),
      );
    }

    testWidgets(
      'iOS refreshes restriction and denial before the next capture',
      (tester) async {
        var status = 'restricted';
        mockCameraAccess(tester, () => status);
        camera.failure = CameraFailure.restricted;
        await pump(
          tester,
          location: '/capture?journeyId=j2',
          settingsOpener: const PlatformSettingsOpener(),
        );
        final restricted = find.byKey(const ValueKey('capture-restricted'));
        final settings = find.byKey(const ValueKey('capture-open-settings'));
        expect(restricted, findsOneWidget);
        expect(settings, findsNothing);

        status = 'denied';
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(settings, findsOneWidget);
        expect(restricted, findsNothing);
        expect(camera.starts, 1);

        status = 'restricted';
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(restricted, findsOneWidget);
        expect(settings, findsNothing);
        expect(camera.starts, 1);

        status = 'granted';
        camera.failure = null;
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(camera.starts, 2);
        await tester.tap(find.byKey(const ValueKey('capture-shutter')));
        await tester.pumpAndSettle();
        expect(camera.pictures, 1);
        expect(lastPhoto().journeyId, 'j2');
      },
      variant: const TargetPlatformVariant({TargetPlatform.iOS}),
    );

    testWidgets(
      'iOS waits for an explicit permission request after a restriction lifts',
      (tester) async {
        mockCameraAccess(tester, () => 'notDetermined');
        camera.failure = CameraFailure.restricted;
        await pump(tester, settingsOpener: const PlatformSettingsOpener());
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('capture-pre-prompt')),
          findsOneWidget,
        );
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(camera.starts, 1);
        camera.failure = CameraFailure.permissionDenied;
        final allow = find.text('Cho phép camera');
        await tester.ensureVisible(allow);
        await tester.tap(allow);
        await tester.pumpAndSettle();
        expect(camera.starts, 2);
        expect(find.byKey(const ValueKey('capture-denied')), findsOneWidget);
        camera.failure = null;
        final retry = find.byKey(const ValueKey('capture-retry'));
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(camera.starts, 3);
        expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
      },
      variant: const TargetPlatformVariant({TargetPlatform.iOS}),
    );

    testWidgets('an older grant reply cannot replace a newer iOS restriction', (
      tester,
    ) async {
      final first = Completer<String>();
      var reads = 0;
      mockCameraAccess(
        tester,
        () => ++reads == 1 ? first.future : 'restricted',
      );
      camera.failure = CameraFailure.permissionDenied;
      await pump(tester, settingsOpener: const PlatformSettingsOpener());
      returnFromBackground(tester);
      await tester.pump();
      returnFromBackground(tester);
      await tester.pumpAndSettle();
      expect(reads, 2);
      first.complete('granted');
      await tester.pumpAndSettle();
      expect(camera.starts, 1);
      expect(find.byKey(const ValueKey('capture-restricted')), findsOneWidget);
      expect(find.byKey(const ValueKey('capture-open-settings')), findsNothing);
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

    testWidgets(
      'grant-only hosts preserve denial controls and recover on grant',
      (tester) async {
        var status = 'denied';
        mockCameraAccess(tester, () => status, grantOnly: true);
        camera.failure = CameraFailure.permissionDenied;
        await pump(tester, settingsOpener: const PlatformSettingsOpener());
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(camera.starts, 1);
        expect(
          find.byKey(const ValueKey('capture-open-settings')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('capture-retry')), findsOneWidget);

        camera.failure = null;
        status = 'granted';
        returnFromBackground(tester);
        await tester.pumpAndSettle();
        expect(camera.starts, 2);
        expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    testWidgets('first launch shows the pre-prompt before the OS prompt', (
      tester,
    ) async {
      await pump(tester, prefsValues: const {});
      expect(find.byKey(const ValueKey('capture-pre-prompt')), findsOneWidget);
      expect(camera.starts, 0);

      // The panel scrolls; bring the button above the camera tools first.

      await tester.ensureVisible(find.text('Cho phép camera'));

      await tester.pump();

      await tester.tap(find.text('Cho phép camera'));
      await tester.pumpAndSettle();
      expect(camera.starts, 1);
      expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
      expect(prefs.getBool(CameraPrefs.permissionAsked), isTrue);
    });

    testWidgets('denied permanently shows open-settings', (tester) async {
      camera.failure = CameraFailure.permissionDeniedPermanently;
      await pump(tester);
      expect(find.byKey(const ValueKey('capture-denied')), findsOneWidget);
      // Shutter is disabled, library still works.
      await tester.tap(find.byKey(const ValueKey('capture-shutter')));
      await tester.pump();
      expect(camera.pictures, 0);

      // The panel scrolls inside the viewfinder at large text / short screens.
      await tester.ensureVisible(
        find.byKey(const ValueKey('capture-open-settings')),
      );
      await tester.tap(find.byKey(const ValueKey('capture-open-settings')));
      await tester.pump();
      expect(settings.opened, 1);
    });

    testWidgets('returning from Settings retries the camera', (tester) async {
      camera.failure = CameraFailure.permissionDeniedPermanently;
      await pump(tester);
      camera.failure = null;
      settings.granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
    });

    testWidgets('plain denial (Android never-ask-again) offers Settings and '
        'retries when back from it (U7)', (tester) async {
      // CameraX reports "don't ask again" as a plain CameraAccessDenied.
      camera.failure = CameraFailure.permissionDenied;
      await pump(tester);
      expect(find.byKey(const ValueKey('capture-denied')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('capture-open-settings')),
      );
      await tester.tap(find.byKey(const ValueKey('capture-open-settings')));
      await tester.pump();
      expect(settings.opened, 1);

      camera.failure = null;
      settings.granted = true;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
    });

    testWidgets(
      'external Settings checks access without prompting while denied',
      (tester) async {
        camera.failure = CameraFailure.permissionDenied;
        await pump(tester, location: '/capture?journeyId=j2');
        void returnFromSettings() {
          tester.binding
            ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
            ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
            ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
            ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
            ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
            ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        }

        returnFromSettings();
        await tester.pumpAndSettle();
        expect(camera.starts, 1);
        expect(find.byKey(const ValueKey('capture-denied')), findsOneWidget);
        camera.failure = null;
        settings.granted = true;
        returnFromSettings();
        await tester.pumpAndSettle();
        expect(camera.starts, 2);
        expect(settings.opened, 0);
        await tester.tap(find.byKey(const ValueKey('capture-shutter')));
        await tester.pumpAndSettle();
        expect(lastPhoto().journeyId, 'j2');
      },
    );

    testWidgets(
      'failed Settings link shows the manual path and keeps gallery usable',
      (tester) async {
        camera.failure = CameraFailure.permissionDeniedPermanently;
        settings.opens = false;
        await pump(tester);
        final open = find.byKey(const ValueKey('capture-open-settings'));
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(find.textContaining('Cài đặt › Ứng dụng'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('capture-gallery')));
        await tester.pumpAndSettle();
        expect(lastPhoto().fromLibrary, isTrue);
      },
    );

    testWidgets('leaving while the camera starts does not throw and still '
        'remembers the permission was asked (B-B4)', (tester) async {
      camera.startGate = Completer<void>();
      await pump(tester, prefsValues: const {});
      await tester.ensureVisible(find.text('Cho phép camera'));
      await tester.pump();
      await tester.tap(find.text('Cho phép camera'));
      await tester.pump();
      expect(camera.starts, 1);

      await tester.pumpWidget(const SizedBox());
      camera.startGate!.complete();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(prefs.getBool(CameraPrefs.permissionAsked), isTrue);
    });

    testWidgets('denied without Settings URL (Android) shows the path', (
      tester,
    ) async {
      camera.failure = CameraFailure.permissionDenied;
      settings = FakeSettingsOpener(supported: false);
      await pump(tester);
      expect(find.byKey(const ValueKey('capture-denied')), findsOneWidget);
      expect(find.byKey(const ValueKey('capture-open-settings')), findsNothing);
      expect(find.textContaining('Cài đặt ›'), findsOneWidget);
      expect(find.byKey(const ValueKey('capture-retry')), findsOneWidget);
    });
  });

  testWidgets('no camera hardware degrades to library only', (tester) async {
    camera.failure = CameraFailure.unavailable;
    await pump(tester);
    expect(find.byKey(const ValueKey('capture-unavailable')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-gallery')));
    await tester.pumpAndSettle();
    expect(lastPhoto().fromLibrary, isTrue);
  });

  testWidgets('no active journey shows a CTA to create one', (tester) async {
    journeys.journeys.clear();
    await pump(tester);
    expect(find.byKey(const ValueKey('capture-no-journeys')), findsOneWidget);
    // The camera is not opened for nothing.
    expect(camera.starts, 0);
    await tester.tap(find.text('Tạo hành trình'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stub-journeys-new')), findsOneWidget);
  });

  testWidgets('journey load error offers retry', (tester) async {
    journeys.activeError = StateError('boom');
    await pump(tester);
    expect(find.text('Không tải được hành trình'), findsOneWidget);
    journeys.activeError = null;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journey-chip-j1')), findsOneWidget);
  });

  testWidgets('releases the camera when the app is hidden', (tester) async {
    await pump(tester);
    expect(camera.stops, 0);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(camera.stops, greaterThanOrEqualTo(1));
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(camera.starts, 2);
    expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
  });

  testWidgets('releases the camera on dispose', (tester) async {
    await pump(tester);
    await tester.pumpWidget(const SizedBox());
    expect(camera.stops, greaterThanOrEqualTo(1));
  });

  testWidgets('UX-16: journey picker sheet excludes ended journeys', (
    tester,
  ) async {
    journeys = FakeJourneyRepository(
      journeys: [
        testJourney(id: 'j1', title: 'Đang chạy'),
        testJourney(
          id: 'j-ended',
          title: 'Đã xong',
          status: JourneyStatus.ended,
        ),
      ],
    );
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('capture-journey-chip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journey-picker-j1')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-picker-j-ended')), findsNothing);
  });

  test('pickInitialJourney prefers the remembered active journey', () {
    final list = [testJourney(), testJourney(id: 'j2')];
    expect(pickInitialJourney(list, 'j2')?.id, 'j2');
    expect(pickInitialJourney(list, 'gone')?.id, 'j1');
    expect(pickInitialJourney(const [], 'j1'), isNull);
  });
}

class _PendingCamera extends FakeCameraSession {
  final shots = <Completer<String>>[];
  Completer<void>? flashGate;
  Completer<void>? stopGate;

  @override
  Future<void> setFlash(FlashSetting flash) async {
    await flashGate?.future;
    await super.setFlash(flash);
  }

  @override
  Future<String> takePicture() {
    final shot = Completer<String>();
    shots.add(shot);
    return shot.future;
  }

  @override
  Future<void> stop() async {
    await super.stop();
    await stopGate?.future;
  }
}

class _PendingPicker extends FakeGalleryPicker {
  final resultGate = Completer<String?>();

  @override
  Future<String?> pickPhoto() {
    calls++;
    return resultGate.future;
  }
}

class _PendingStorage extends Fake implements CheckinDraftStorage {
  final result = Completer<String>();
  String? copied;

  @override
  CheckinDraft? read(String journey) => null;

  @override
  Future<String> copyPhoto(String path) {
    copied = path;
    return result.future;
  }
}
