import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/account_reset.dart';
import 'package:ourney/app/config.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/data/data_providers.dart'
    show deadJourneyUploadsProvider, pendingGroupPhotoProvider;
import 'package:ourney/data/dead_uploads.dart' show DeadUpload;
import 'package:ourney/features/camera/camera_session.dart';
import 'package:ourney/features/camera/capture_services.dart'
    show galleryPickerProvider;
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/checkin_clock.dart';
import 'package:ourney/features/checkin/checkin_controller.dart'
    show checkinJourneyProvider, myCheckInsProvider;
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/checkin_success.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/checkin/post_extras.dart';
import 'package:ourney/features/checkin/routes.dart';
import 'package:ourney/features/journeys/ui/home/journey_home_intro.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/reminders/data/reminder_settings.dart';
import 'package:ourney/features/share_card/data/share_card_providers.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart';
import '../../data/data_test_helpers.dart' show tempDir;
import '../reminders/reminders_fakes.dart';
import '../share_card/share_card_fakes.dart' show FakeSaver;
import '../sharing/sharing_fakes.dart' show FakeSharingRepository, person;
import 'fakes.dart';

class _PendingCompressor extends FakePhotoCompressor {
  final gate = Completer<void>();
  bool started = false;

  @override
  Future<CompressedPhoto> compress(String sourcePath) async {
    started = true;
    await gate.future;
    return super.compress(sourcePath);
  }
}

void main() {
  late FakeJourneyRepository journeys;
  late FakeCheckInRepository checkIns;
  late FakePhotoCompressor compressor;
  late RouteLog log;

  final photo = CapturedPhoto(
    journeyId: 'j1',
    path: '/tmp/shot.jpg',
    capturedAt: testNowUtc,
  );

  setUp(() {
    journeys = FakeJourneyRepository(
      journeys: [testJourney(templateId: TemplateId.weightLoss)],
    );
    checkIns = FakeCheckInRepository();
    compressor = FakePhotoCompressor();
    log = RouteLog();
  });

  Future<void> pump(
    WidgetTester tester, {
    CapturedPhoto? extra,
    bool noPhoto = false,
    bool settle = true,
    Map<String, Object> prefsValues = const {},
    Brightness brightness = Brightness.light,
    Locale locale = const Locale('vi'),
    CheckinClock? clock,
    AppConfig config = const AppConfig.localOnly(),
    void Function(ProviderContainer)? before,
    List<Override> overrides = const [],
  }) async {
    final prefs = await testPrefs(prefsValues);
    final container = ProviderContainer(
      overrides: [
        ...baseOverrides(
          prefs: prefs,
          journeys: journeys,
          checkIns: checkIns,
          config: config,
        ),
        photoCompressorProvider.overrideWithValue(compressor),
        checkinClockProvider.overrideWithValue(clock ?? FakeCheckinClock()),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    before?.call(container);
    await tester.pumpWidget(
      routedTestApp(
        container: container,
        routes: checkinRoutes,
        initialLocation: '/checkin',
        initialExtra: noPhoto ? null : (extra ?? photo),
        log: log,
        brightness: brightness,
        locale: locale,
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> tapPost(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const ValueKey('checkin-post')));
    await tester.tap(find.byKey(const ValueKey('checkin-post')));
    await tester.pump();
    await tester.pump();
  }

  /// Lets the auto-close timer run out (not for milestones, which stay).
  Future<void> finishSuccess(WidgetTester tester) async {
    await tester.pump(CheckinSuccessView.autoCloseDelay);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'posting keeps the displayed metric equal to the submitted metric',
    (tester) async {
      final pending = _PendingCompressor();
      compressor = pending;
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            templateId: TemplateId.weightLoss,
            metricName: 'Weight',
            metricUnit: 'kg',
          ),
        ],
      );
      await pump(tester);
      final field = find.byKey(const ValueKey('checkin-metric'));
      await tester.enterText(field, '72.5');
      await tapPost(tester);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pump();
      expect(tester.widget<TextField>(field).readOnly, isTrue);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(tester.widget<TextField>(field).controller!.text, '72.5');
      pending.gate.complete();
      await tester.pumpAndSettle();
      expect(checkIns.submitted.single.metricValue, 72.5);
      expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);
      await finishSuccess(tester);
    },
  );

  testWidgets(
    'posting keeps the chosen mood until completion and allows edits after failure',
    (tester) async {
      final pending = _PendingCompressor()..fail = true;
      compressor = pending;
      await pump(tester);
      final light = find.byKey(const ValueKey('checkin-mood-light'));
      final tired = find.byKey(const ValueKey('checkin-mood-tired'));
      await tester.ensureVisible(light);
      await tester.tap(light);
      await tester.pump();
      await tapPost(tester);
      await tester.ensureVisible(tired);
      await tester.tap(tired);
      await tester.pump();
      expect(tester.widget<UiChip>(light).selected, isTrue);
      expect(tester.widget<UiChip>(tired).selected, isFalse);
      pending.gate.complete();
      await tester.pumpAndSettle();
      expect(checkIns.submitted, isEmpty);
      await tester.pump(
        const Duration(seconds: 6),
      ); // Let the error snackbar close.
      await tester.pumpAndSettle();
      await tester.ensureVisible(tired);
      await tester.tap(tired);
      await tester.pump();
      expect(tester.widget<UiChip>(tired).selected, isTrue);
      pending.fail = false;
      await tapPost(tester);
      await tester.pumpAndSettle();
      expect(checkIns.submitted.single.extras.mood, 'tired');
      await finishSuccess(tester);
    },
  );

  testWidgets('posting disables the travel place field and its suggestions', (
    tester,
  ) async {
    final pending = _PendingCompressor();
    compressor = pending;
    journeys = FakeJourneyRepository(
      journeys: [testJourney(templateId: TemplateId.travel)],
    );
    await pump(tester);
    final field = find.byKey(const ValueKey('checkin-place'));
    await tester.ensureVisible(field);
    await tester.enterText(field, 'Hanoi');
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(field).flagsCollection.isExpanded,
      Tristate.isTrue,
    );
    await tapPost(tester);
    expect(tester.widget<TextField>(field).enabled, isFalse);
    expect(
      tester.getSemantics(field).flagsCollection.isExpanded,
      Tristate.isFalse,
    );
    pending.gate.complete();
    await tester.pumpAndSettle();
    expect(checkIns.submitted.single.extras.place, 'Hanoi');
    await finishSuccess(tester);
  });

  Future<CapturedPhoto> seedCameraDraft(
    WidgetTester tester,
    File source,
    CheckinDraftStorage storage,
  ) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );
    source.writeAsBytesSync(bytes);
    final retained = await tester.runAsync(
      () => storage.copyPhoto(source.path),
    );
    final cameraPhoto = CapturedPhoto(
      journeyId: 'j1',
      path: retained!,
      capturedAt: testNowUtc,
    );
    final controller = PostExtrasController();
    addTearDown(controller.dispose);
    storage.save((
      photo: cameraPhoto,
      caption: 'Earlier caption',
      metric: '60',
      extras: controller.draft,
    ));
    return cameraPhoto;
  }

  void backgroundAndReturn(WidgetTester tester) {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  testWidgets(
    'backgrounding the editor preserves current camera draft edits on disk',
    (tester) async {
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            templateId: TemplateId.weightLoss,
            metricName: 'Weight',
            metricUnit: 'kg',
          ),
        ],
      );
      final root = tempDir();
      final source = File('${root.path}/source.png');
      final storage = CheckinDraftStorage(root, 'owner');
      final cameraPhoto = await seedCameraDraft(tester, source, storage);
      await pump(
        tester,
        extra: cameraPhoto,
        overrides: [checkinDraftStorageProvider.overrideWithValue(storage)],
      );
      final caption = find.byKey(const ValueKey('checkin-caption'));
      final metric = find.byKey(const ValueKey('checkin-metric'));
      await tester.enterText(caption, 'Tường bếp tầng hai');
      await tester.enterText(metric, '64,5');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final mood = find.byKey(const ValueKey('checkin-mood-light'));
      await tester.ensureVisible(mood);
      await tester.tap(mood);
      await tester.pumpAndSettle();
      backgroundAndReturn(tester);

      // A killed process cannot run the editor's dispose callback. Read the
      // manifest from a fresh store while the original editor is still mounted.
      final recovered = CheckinDraftStorage(root, 'owner').read('j1');
      expect(recovered?.caption, 'Tường bếp tầng hai');
      expect(recovered?.metric, '64,5');
      expect(recovered?.extras.mood, 'light');
      expect(
        File(recovered!.photo.path).readAsBytesSync(),
        orderedEquals(source.readAsBytesSync()),
      );
      expect(checkIns.submitted, isEmpty);
      expect(CheckinDraftStorage(root, 'other').read('j1'), isNull);
    },
  );

  testWidgets(
    'backgrounding during photo compression preserves the pending post draft',
    (tester) async {
      final pending = _PendingCompressor();
      compressor = pending;
      final root = tempDir();
      final storage = CheckinDraftStorage(root, 'owner');
      final source = File('${root.path}/source.png');
      final cameraPhoto = await seedCameraDraft(tester, source, storage);
      await pump(
        tester,
        extra: cameraPhoto,
        overrides: [checkinDraftStorageProvider.overrideWithValue(storage)],
      );
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'Ready to post',
      );
      await tapPost(tester);
      expect(pending.started, isTrue);
      backgroundAndReturn(tester);
      final reopened = CheckinDraftStorage(root, 'owner');
      final draft = reopened.read('j1');
      expect(draft?.caption, 'Ready to post');
      expect(
        File(draft!.photo.path).readAsBytesSync(),
        source.readAsBytesSync(),
      );
      expect(checkIns.submitted, isEmpty);

      pending.gate.complete();
      await tester.pumpAndSettle();
      expect(checkIns.submitted.single.caption, 'Ready to post');
      expect(reopened.read('j1'), isNull);
      await finishSuccess(tester);
    },
  );

  testWidgets(
    'backgrounding a library preview preserves the saved camera draft',
    (tester) async {
      final root = tempDir();
      final source = File('${root.path}/source.png');
      final storage = CheckinDraftStorage(root, 'owner');
      final cameraPhoto = await seedCameraDraft(tester, source, storage);
      final preview = CapturedPhoto(
        journeyId: 'j1',
        path: source.path,
        capturedAt: testNowUtc,
        fromLibrary: true,
      );
      await pump(
        tester,
        extra: preview,
        overrides: [checkinDraftStorageProvider.overrideWithValue(storage)],
      );
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'Gallery preview',
      );
      backgroundAndReturn(tester);
      final recovered = CheckinDraftStorage(root, 'owner').read('j1');
      expect(recovered?.photo.path, cameraPhoto.path);
      expect(recovered?.caption, 'Earlier caption');
      expect(checkIns.submitted, isEmpty);
    },
  );

  testWidgets('squad post waits for its own upload after reconnecting', (
    tester,
  ) async {
    final upload = StreamController<List<CheckIn>>.broadcast();
    final connectivity = StreamController<bool>.broadcast();
    addTearDown(upload.close);
    addTearDown(connectivity.close);
    checkIns = _CheckInsWithUpdates(upload.stream);
    journeys = FakeJourneyRepository(
      journeys: [
        testJourney(
          templateId: TemplateId.englishDaily,
          kind: JourneyKind.group,
          visibility: JourneyVisibility.group,
        ),
      ],
    );
    late ProviderContainer container;
    await pump(
      tester,
      config: testBackendConfig,
      prefsValues: {ReminderPrefs.permissionAsked: true},
      before: (value) => container = value,
      overrides: [
        notificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
        sharingRepositoryProvider.overrideWithValue(FakeSharingRepository()),
        journeyHomeOfflineProvider.overrideWith((ref) => connectivity.stream),
      ],
    );
    final offline = container.listen(journeyHomeOfflineProvider, (_, _) {});
    addTearDown(offline.close);
    connectivity.add(true);
    upload.add(const []);
    await tester.pump();
    expect(offline.read().value, isTrue);

    const pending = 'Đã lưu ảnh của bạn, có mạng sẽ gửi lên nhóm';
    const delivered = 'Đã gửi ảnh lên nhóm rồi.';
    await tapPost(tester);
    expect(checkIns.submitted, hasLength(1));
    expect(find.text(pending), findsOneWidget);
    expect(find.text(delivered), findsNothing);

    connectivity.add(false);
    upload.add([testCheckIn(testToday, uploaded: true)]);
    await tester.pump();
    expect(offline.read().value, isFalse);
    expect(find.text(pending), findsOneWidget);
    expect(find.text(delivered), findsNothing);

    upload.add([testCheckIn(testToday, id: 'new-1', uploaded: true)]);
    await tester.pump();
    expect(find.text(pending), findsNothing);
    expect(find.text(delivered), findsOneWidget);
    await finishSuccess(tester);
  });

  testWidgets(
    'couple post uses couple pending and delivered copy, never squad',
    (tester) async {
      final upload = StreamController<List<CheckIn>>.broadcast();
      final connectivity = StreamController<bool>.broadcast();
      addTearDown(upload.close);
      addTearDown(connectivity.close);
      checkIns = _CheckInsWithUpdates(upload.stream);
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            kind: JourneyKind.group,
            maxMembers: 2,
            visibility: JourneyVisibility.group,
          ),
        ],
      );
      await pump(
        tester,
        config: testBackendConfig,
        prefsValues: {ReminderPrefs.permissionAsked: true},
        overrides: [
          notificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
          sharingRepositoryProvider.overrideWithValue(FakeSharingRepository()),
          journeyHomeOfflineProvider.overrideWith((ref) => connectivity.stream),
        ],
      );
      connectivity.add(true);
      upload.add(const []);
      await tester.pump();

      const pending = 'Đã lưu nửa ảnh của bạn, có mạng sẽ gửi cho người ấy';
      const delivered = 'Đã gửi nửa ảnh của bạn rồi.';
      await tapPost(tester);
      expect(checkIns.submitted, hasLength(1));
      expect(find.text(pending), findsOneWidget);
      expect(find.textContaining('nhóm'), findsNothing);

      connectivity.add(false);
      upload.add([testCheckIn(testToday, uploaded: true)]);
      await tester.pump();
      expect(find.text(pending), findsOneWidget);
      expect(find.text(delivered), findsNothing);

      upload.add([testCheckIn(testToday, id: 'new-1', uploaded: true)]);
      await tester.pump();
      expect(find.text(pending), findsNothing);
      expect(find.text(delivered), findsOneWidget);
      expect(find.textContaining('nhóm'), findsNothing);
      await finishSuccess(tester);
    },
  );

  testWidgets(
    'dead upload switches success view to failed copy until retried and uploaded',
    (tester) async {
      final upload = StreamController<List<CheckIn>>.broadcast();
      final dead = StreamController<List<DeadUpload>>.broadcast();
      addTearDown(upload.close);
      addTearDown(dead.close);
      checkIns = _CheckInsWithUpdates(upload.stream);
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            templateId: TemplateId.englishDaily,
            kind: JourneyKind.group,
            visibility: JourneyVisibility.group,
          ),
        ],
      );
      await pump(
        tester,
        config: testBackendConfig,
        prefsValues: {ReminderPrefs.permissionAsked: true},
        overrides: [
          notificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
          sharingRepositoryProvider.overrideWithValue(FakeSharingRepository()),
          deadJourneyUploadsProvider('j1').overrideWith((ref) => dead.stream),
        ],
      );
      upload.add(const []);
      dead.add(const []);
      await tester.pump();

      const pending = 'Đã lưu ảnh của bạn, có mạng sẽ gửi lên nhóm';
      const failed =
          'Đã lưu ảnh trên máy. Bạn có thể thử gửi lại từ hành trình.';
      const delivered = 'Đã gửi ảnh lên nhóm rồi.';

      await tapPost(tester);
      expect(find.text(pending), findsOneWidget);
      expect(find.text(failed), findsNothing);

      // Outbox gives up on this check-in ('new-1').
      dead.add(const [
        DeadUpload(
          queueId: 1,
          checkInId: 'new-1',
          journeyId: 'j1',
          userId: 'u1',
          localDate: LocalDate(2026, 10, 16),
        ),
      ]);
      await tester.pump();
      expect(find.text(pending), findsNothing);
      expect(find.text(failed), findsOneWidget);

      // Re-queued for retry, then synced.
      dead.add(const []);
      await tester.pump();
      expect(find.text(pending), findsOneWidget);
      expect(find.text(failed), findsNothing);

      upload.add([testCheckIn(testToday, id: 'new-1', uploaded: true)]);
      await tester.pump();
      expect(find.text(delivered), findsOneWidget);
      await finishSuccess(tester);
    },
  );

  testWidgets('accessible navigation keeps success open until Done', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(
      tester,
      prefsValues: {ReminderPrefs.permissionAsked: true},
      overrides: [
        notificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
      ],
    );
    await tapPost(tester);
    await tester.pumpAndSettle();
    await finishSuccess(tester);
    expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('checkin-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
  });

  for (final skin in PersonaSkinId.values) {
    testWidgets('${skin.name} posts only after tapping Post', (tester) async {
      journeys = FakeJourneyRepository(
        journeys: [testJourney().copyWith(layout: skin)],
      );
      await pump(
        tester,
        prefsValues: {ReminderPrefs.permissionAsked: true},
        overrides: [
          notificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
        ],
      );

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(compressor.sources, isEmpty);
      expect(checkIns.submitted, isEmpty);

      if (skin == PersonaSkinId.minimalistHabit) {
        expect(find.text('Đăng'), findsOneWidget);
      }
      await tapPost(tester);
      expect(checkIns.submitted, hasLength(1));
      await finishSuccess(tester);
    });
  }

  testWidgets('UX-03: post while audience stream is loading, then resolve it', (
    tester,
  ) async {
    checkIns.submitUploaded = true;
    final sharing = _AudienceStream(viewers: [person('friend')]);
    addTearDown(sharing.updates.close);
    await pump(
      tester,
      config: testBackendConfig,
      overrides: [sharingRepositoryProvider.overrideWithValue(sharing)],
    );
    expect(find.text('Trong hành trình này'), findsOneWidget);
    expect(find.text('Chỉ mình bạn'), findsNothing);

    await tapPost(tester);
    expect(find.text('Đã lưu vào hành trình của bạn.'), findsOneWidget);
    expect(find.text('Chỉ mình bạn xem được ảnh này.'), findsNothing);

    sharing.updates.add(sharing.state);
    await tester.pump();
    expect(find.text('Đã hiển thị trên hành trình chia sẻ.'), findsOneWidget);
    await finishSuccess(tester);
  });

  testWidgets('UX-03: compose and completion stay neutral when sharing fails', (
    tester,
  ) async {
    checkIns.submitUploaded = true;
    final sharing = _AudienceStream();
    addTearDown(sharing.updates.close);
    await pump(
      tester,
      config: testBackendConfig,
      overrides: [sharingRepositoryProvider.overrideWithValue(sharing)],
    );
    sharing.updates.addError(const OurneyException(OurneyErrorCode.offline));
    await tester.pump();
    expect(find.text('Trong hành trình này'), findsOneWidget);
    expect(find.text('Chỉ mình bạn'), findsNothing);

    await tapPost(tester);
    expect(find.text('Đã lưu vào hành trình của bạn.'), findsOneWidget);
    expect(find.text('Chỉ mình bạn xem được ảnh này.'), findsNothing);
    await finishSuccess(tester);
  });

  testWidgets('one tap on Post saves through the repository (FR-C4/C5)', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('checkin-caption')),
      '  Ngày đầu  ',
    );
    await tapPost(tester);

    expect(compressor.sources, ['/tmp/shot.jpg']);
    expect(checkIns.submitted, hasLength(1));
    final draft = checkIns.submitted.single;
    expect(draft.journeyId, 'j1');
    expect(draft.capturedAt, testNowUtc);
    expect(draft.photoFile, '/tmp/shot.jpg.1080.jpg');
    expect(draft.thumbFile, '/tmp/shot.jpg.thumb.jpg');
    expect(draft.caption, 'Ngày đầu');
    expect(draft.fromLibrary, isFalse);
    expect(draft.metricValue, isNull);

    expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);
    expect(find.text('Ảnh đầu tiên của bạn'), findsOneWidget);
    expect(find.text('Chỉ mình bạn xem được ảnh này.'), findsOneWidget);
    expect(find.byKey(const ValueKey('checkin-milestone')), findsNothing);

    // No milestone: closes by itself back to the camera.
    await finishSuccess(tester);
    expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
  });

  group('first check-in notification offer (B-B2)', () {
    testWidgets('the auto-close does not pop the offer sheet', (tester) async {
      final gateway = FakeNotificationGateway();
      await pump(
        tester,
        overrides: [notificationGatewayProvider.overrideWithValue(gateway)],
      );
      await tapPost(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notification-sheet')), findsNothing);
      final invite = find.byKey(const ValueKey('checkin-reminder-invite'));
      expect(invite.hitTestable(), findsOneWidget);
      expect(gateway.requests, 0);
      await tester.pump(CheckinSuccessView.autoCloseDelay * 3);
      await tester.tap(invite);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notification-sheet')), findsOneWidget);

      // Reading the sheet for longer than the success delay keeps it up.
      await tester.pump(CheckinSuccessView.autoCloseDelay * 3);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notification-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('notification-later')));
      await tester.pumpAndSettle();
      await finishSuccess(tester);
      expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
    });

    testWidgets('a slow OS answer still schedules, without a ref error', (
      tester,
    ) async {
      final answer = Completer<bool>();
      final gateway = _SlowGateway(answer.future);
      await pump(
        tester,
        overrides: [notificationGatewayProvider.overrideWithValue(gateway)],
      );
      await tapPost(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('checkin-reminder-invite')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('notification-turn-on')));
      await tester.pumpAndSettle();
      expect(gateway.requests, 1);

      // The OS dialog is still up long after the success delay.
      await tester.pump(CheckinSuccessView.autoCloseDelay * 2);
      expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);

      answer.complete(true);
      await tester.pumpAndSettle();
      await finishSuccess(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
      expect(gateway.granted, isTrue);
    });
  });

  testWidgets('ordinary third day returns to capture with a save receipt', (
    tester,
  ) async {
    checkIns.existing.addAll([
      testCheckIn(const LocalDate(2026, 10, 14)),
      testCheckIn(const LocalDate(2026, 10, 15)),
    ]);
    await pump(tester);
    await tapPost(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
    expect(find.byType(CheckinSuccessView), findsNothing);
    expect(find.byKey(const ValueKey('checkin-save-receipt')), findsOneWidget);
    expect(find.text('Chỉ mình bạn xem được ảnh này.'), findsOneWidget);
  });

  testWidgets('return after a missed week receives an ordinary save receipt', (
    tester,
  ) async {
    checkIns.existing.add(testCheckIn(testToday.addDays(-9)));
    await pump(tester);
    await tapPost(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
    expect(find.byType(CheckinSuccessView), findsNothing);
    expect(find.byKey(const ValueKey('checkin-save-receipt')), findsOneWidget);
  });

  testWidgets(
    'pending ordinary group receipt keeps withdrawal reachable after returning',
    (tester) async {
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            kind: JourneyKind.group,
            visibility: JourneyVisibility.group,
          ),
        ],
      );
      checkIns.existing.add(testCheckIn(testToday.addDays(-1)));
      await pump(
        tester,
        config: testBackendConfig,
        locale: const Locale('en'),
        overrides: [
          currentUserIdProvider.overrideWithValue('me'),
          pendingGroupPhotoProvider('new-1')
              .overrideWith((_) => Stream.value(true)),
        ],
      );
      await tapPost(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 12));
      expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
      expect(find.byType(CheckinSuccessView), findsNothing);
      expect(find.textContaining('saved on this device'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Cancel sending'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Keep a private draft'), findsOneWidget);
    },
  );

  testWidgets(
    'upload acknowledgement retires the ordinary pending group receipt',
    (tester) async {
      final history = StreamController<List<CheckIn>>.broadcast();
      addTearDown(history.close);
      final prior = testCheckIn(testToday.addDays(-1));
      journeys = FakeJourneyRepository(
        journeys: [testJourney(kind: JourneyKind.group)],
      );
      await pump(
        tester,
        config: testBackendConfig,
        locale: const Locale('en'),
        overrides: [
          currentUserIdProvider.overrideWithValue('me'),
          myCheckInsProvider('j1').overrideWith((_) async* {
            yield [prior];
            yield* history.stream;
          }),
          pendingGroupPhotoProvider('new-1')
              .overrideWith((_) => Stream.value(true)),
        ],
      );
      await tapPost(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 12));
      expect(find.bySemanticsLabel('Cancel sending'), findsOneWidget);
      history.add([prior, testCheckIn(testToday, id: 'new-1', uploaded: true)]);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Cancel sending'), findsNothing);
      expect(find.text('Photo sent to your squad.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkin-save-receipt')), findsNothing);
    },
  );

  for (final earlierDays in [0, 6]) {
    testWidgets(
      'when-progress day ${earlierDays + 1} never shows a daily streak',
      (tester) async {
        journeys = FakeJourneyRepository(
          journeys: [
            testJourney().copyWith(dna: {'cadence': 'progress'}),
          ],
        );
        checkIns.existing.addAll([
          for (var i = 1; i <= earlierDays; i++)
            testCheckIn(testToday.addDays(-i)),
        ]);
        await pump(tester);
        await tapPost(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('checkin-streak')), findsNothing);
        expect(find.byKey(const ValueKey('checkin-milestone')), findsNothing);
        if (earlierDays == 0) {
          expect(find.text('Ảnh đầu tiên của bạn'), findsOneWidget);
          await finishSuccess(tester);
        } else {
          expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
          expect(
            find.byKey(const ValueKey('checkin-save-receipt')),
            findsOneWidget,
          );
        }
      },
    );
  }

  testWidgets('a later photo never interrupts capture to ask for reminders', (
    tester,
  ) async {
    final gateway = FakeNotificationGateway();
    checkIns.existing.add(testCheckIn(testToday.addDays(-1)));
    await pump(
      tester,
      overrides: [notificationGatewayProvider.overrideWithValue(gateway)],
    );
    await tapPost(tester);
    await tester.pumpAndSettle();
    expect(checkIns.submitted, hasLength(1));
    expect(find.byKey(const ValueKey('notification-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
    expect(find.byKey(const ValueKey('checkin-save-receipt')), findsOneWidget);
    expect(gateway.requests, 0);
  });

  testWidgets('Done skips the invitation without an OS prompt', (tester) async {
    final gateway = FakeNotificationGateway();
    await pump(
      tester,
      overrides: [notificationGatewayProvider.overrideWithValue(gateway)],
    );
    await tapPost(tester);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('checkin-reminder-invite')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('checkin-done')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-sheet')), findsNothing);
    expect(checkIns.submitted, hasLength(1));
    expect(gateway.requests, 0);
  });

  testWidgets(
    'a covering route survives a saved ordinary photo until dismissal',
    (tester) async {
      final pending = _PendingCompressor();
      compressor = pending;
      checkIns.existing.add(testCheckIn(testToday.addDays(-1)));
      await pump(tester);
      await tapPost(tester);
      final editor = tester.element(find.byKey(const ValueKey('checkin-post')));
      final overlay = showDialog<void>(
        context: editor,
        builder: (ctx) => AlertDialog(
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Dismiss overlay'),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      pending.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Dismiss overlay'), findsOneWidget);
      expect(checkIns.submitted, hasLength(1));
      await tester.tap(find.text('Dismiss overlay'));
      await tester.pumpAndSettle();
      await overlay;
      expect(checkIns.submitted, hasLength(1));
      expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('checkin-save-receipt')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'imported library entry today does not consume the live seventh day',
    (tester) async {
      final j = testJourney();
      journeys = FakeJourneyRepository(
        journeys: [
          Journey(
            id: j.id,
            ownerId: j.ownerId,
            kind: j.kind,
            templateId: j.templateId,
            title: j.title,
            emoji: j.emoji,
            startDate: testToday.addDays(-12),
            timezone: j.timezone,
            visibility: j.visibility,
            status: j.status,
            origin: JourneyOrigin.imported,
          ),
        ],
      );
      for (var i = 1; i <= 6; i++) {
        checkIns.existing.add(testCheckIn(testToday.addDays(-i)));
      }
      final a = testCheckIn(testToday);
      checkIns.existing.add(
        CheckIn(
          id: 'lib',
          journeyId: a.journeyId,
          userId: a.userId,
          localDate: a.localDate,
          capturedAt: a.capturedAt,
          photoPath: a.photoPath,
          thumbPath: a.thumbPath,
          fromLibrary: true,
        ),
      );
      await pump(tester, prefsValues: {ReminderPrefs.permissionAsked: true});
      await tapPost(tester);
      await tester.pumpAndSettle();
      expect(checkIns.submitted, hasLength(1));
      expect(
        find.byKey(const ValueKey('checkin-milestone')),
        findsOneWidget,
        reason: 'first streak-eligible entry today completes seventh day',
      );
      await tester.tap(find.byKey(const ValueKey('checkin-done')));
      await tester.pumpAndSettle();
      checkIns.existing.add(testCheckIn(testToday));
      await pump(tester, prefsValues: {ReminderPrefs.permissionAsked: true});
      await tapPost(tester);
      await tester.pumpAndSettle();
      expect(checkIns.submitted, hasLength(2));
      expect(find.byKey(const ValueKey('stub-capture')), findsOneWidget);
      expect(find.byType(CheckinSuccessView), findsNothing);
    },
  );

  testWidgets('empty caption is sent as null', (tester) async {
    await pump(tester);
    await tapPost(tester);
    expect(checkIns.submitted.single.caption, isNull);
    await finishSuccess(tester);
  });

  testWidgets('library photo shows the from-library label (FR-C3)', (
    tester,
  ) async {
    final gallery = FakeGalleryPicker('/tmp/lib-repicked.jpg');
    await pump(
      tester,
      extra: CapturedPhoto(
        journeyId: 'j1',
        path: '/tmp/lib.jpg',
        capturedAt: DateTime.utc(2026, 10, 14, 17, 5),
        fromLibrary: true,
        libraryOwner: 'local',
      ),
      overrides: [galleryPickerProvider.overrideWithValue(gallery)],
    );
    expect(find.byKey(const ValueKey('checkin-from-library')), findsOneWidget);
    expect(find.text('Chọn ảnh khác'), findsOneWidget);
    final material = MaterialLocalizations.of(
      tester.element(find.byKey(const ValueKey('checkin-screen'))),
    );
    final oldDay = material.formatShortDate(DateTime(2026, 10, 15));
    final newDay = material.formatShortDate(DateTime(2026, 10, 16));
    expect(find.textContaining(oldDay), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('checkin-retake')));
    await tester.pumpAndSettle();
    expect(gallery.calls, 1);
    expect(find.text('Đã thay ảnh'), findsOneWidget);
    expect(find.textContaining(oldDay), findsNothing);
    expect(find.textContaining(newDay), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'Check-in photo preview',
    );
    await tapPost(tester);
    expect(checkIns.submitted.single.fromLibrary, isTrue);
    expect(compressor.sources.single, '/tmp/lib-repicked.jpg');
    expect(checkIns.submitted.single.capturedAt, testNowUtc);
    await finishSuccess(tester);
  });

  group('library preview labels on compact phones', () {
    setUpAll(() async {
      final loader = FontLoader(UiFonts.body);
      for (final weight in ['Regular', 'SemiBold', 'Bold']) {
        loader.addFont(
          rootBundle.load('assets/fonts/BeVietnamPro-$weight.ttf'),
        );
      }
      await loader.load();
    });

    for (final locale in [const Locale('vi'), const Locale('en')]) {
      for (final scale in [1.0, 1.35, 2.0]) {
        testWidgets('renders complete labels at $scale ($locale)', (
          tester,
        ) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(320, 568)
            ..padding = const FakeViewPadding(top: 59, bottom: 34);
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pump(
            tester,
            locale: locale,
            extra: CapturedPhoto(
              journeyId: 'j1',
              path: '/tmp/library.jpg',
              capturedAt: testNowUtc,
              fromLibrary: true,
            ),
          );

          final clipped = <String>[];
          for (final key in ['checkin-from-library', 'checkin-retake']) {
            final label = find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(Text),
            );
            if (tester.renderObject<RenderParagraph>(label).didExceedMaxLines) {
              clipped.add(tester.widget<Text>(label).data!);
            }
          }
          expect(clipped, isEmpty);
          final source = find.byKey(const ValueKey('checkin-from-library'));
          final replace = find.byKey(const ValueKey('checkin-retake'));
          expect(
            tester.getBottomLeft(source).dy,
            lessThanOrEqualTo(tester.getTopLeft(replace).dy),
          );
          expect(replace.hitTestable(), findsOneWidget);
          final preview = find.descendant(
            of: find.byKey(const ValueKey('checkin-compose-idle')),
            matching: find.byType(Image),
          );
          final size = tester.getSize(preview);
          expect(size.width / size.height, closeTo(3 / 4, 0.001));
          final caption = find.byKey(const ValueKey('checkin-caption'));
          expect(tester.getTopLeft(caption).dy, lessThan(568 - 120));
          await tester.tapAt(tester.getTopLeft(caption) + const Offset(12, 8));
          tester.view.viewInsets = const FakeViewPadding(bottom: 240);
          await tester.pumpAndSettle();
          expect(tester.testTextInput.isVisible, isTrue);
          tester.testTextInput.enterText('Compact screen draft');
          await tester.pump();
          final post = find.byKey(const ValueKey('checkin-post'));
          expect(post.hitTestable(), findsOneWidget);
          expect(tester.getBottomLeft(post).dy, lessThanOrEqualTo(568 - 240));
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          expect(replace, findsOneWidget);
          await tester.tap(post);
          await tester.pumpAndSettle();
          expect(checkIns.submitted.single.caption, 'Compact screen draft');
          await finishSuccess(tester);
        });
      }
    }
  });

  for (final locale in [const Locale('vi'), const Locale('en')]) {
    testWidgets(
      'library day survives caption editing and a later post ($locale)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.75;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        // Oct 14 in UTC, Oct 15 in the journey, Oct 16 when posted.
        final pickedAt = DateTime.utc(2026, 10, 14, 17, 5);
        await pump(
          tester,
          locale: locale,
          extra: CapturedPhoto(
            journeyId: 'j1',
            path: '/tmp/library.jpg',
            fromLibrary: true,
            capturedAt: pickedAt,
          ),
          clock: _JourneyClock(),
        );
        final material = MaterialLocalizations.of(
          tester.element(find.byKey(const ValueKey('checkin-screen'))),
        );
        final date = material.formatShortDate(DateTime(2026, 10, 15));
        final importLabel = locale.languageCode == 'vi'
            ? 'Kể lại hành trình đã qua'
            : 'Retell a past journey';
        final notice = find.textContaining(date);
        expect(notice, findsOneWidget);
        final hint = find.textContaining(importLabel);
        expect(hint, findsOneWidget);
        expect(tester.getTopLeft(notice).dy, greaterThanOrEqualTo(0));
        expect(
          tester.getBottomLeft(notice).dy,
          lessThan(
            tester.getTopLeft(find.byKey(const ValueKey('checkin-post'))).dy,
          ),
        );
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(date))),
          findsOneWidget,
        );

        final caption = find.byKey(const ValueKey('checkin-caption'));
        await tester.ensureVisible(caption);
        await tester.enterText(caption, 'My old photo');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('checkin-photo-thumb')),
          findsOneWidget,
        );
        await tester.ensureVisible(hint);
        expect(
          tester.getBottomLeft(hint).dy,
          lessThanOrEqualTo(
            tester.getTopLeft(find.byKey(const ValueKey('checkin-post'))).dy,
          ),
        );
        await tester.ensureVisible(notice);
        final noticeBounds = tester.getRect(notice);
        expect(noticeBounds.top, greaterThanOrEqualTo(0));
        expect(
          noticeBounds.bottom,
          lessThanOrEqualTo(
            tester.getTopLeft(find.byKey(const ValueKey('checkin-post'))).dy,
          ),
        );
        expect(tester.takeException(), isNull);
        await tapPost(tester);
        final outcome = tester
            .widget<CheckinSuccessView>(find.byType(CheckinSuccessView))
            .outcome;
        expect(outcome.checkIn.localDate, const LocalDate(2026, 10, 15));
        expect(outcome.checkIn.capturedAt, pickedAt);
        expect(outcome.checkIn.caption, 'My old photo');
        await finishSuccess(tester);
      },
    );
  }

  testWidgets(
    'replacing a withdrawn library draft survives closing and reopening',
    (tester) async {
      final root = tempDir();
      final storage = CheckinDraftStorage(root, 'local');
      late FakeDraftFiles files;
      final seed = CheckinDrafts(FakeDraftFiles(), storage);
      addTearDown(seed.dispose);
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      );
      final source = File('${root.path}/source.png')..writeAsBytesSync(bytes);
      await tester.runAsync(
        () => seed.keepWithdrawnPhoto(
          CheckIn(
            id: 'offline-post',
            journeyId: 'j1',
            userId: 'local',
            localDate: testToday,
            capturedAt: testNowUtc,
            photoPath: 'photo.jpg',
            thumbPath: 'thumb.jpg',
            localPhotoFile: source.path,
            fromLibrary: true,
            caption: 'Kept privately',
            metricValue: 60,
          ),
        ),
      );
      final original = storage.read('j1')!;
      final replacementBytes = [...bytes, 1];
      final replacement = File('${root.path}/picked.png');
      await pump(
        tester,
        extra: original.photo,
        before: (c) => files = c.read(draftFilesProvider) as FakeDraftFiles,
        overrides: [
          checkinDraftStorageProvider.overrideWithValue(storage),
          galleryPickerProvider.overrideWithValue(
            FakeGalleryPicker(replacement.path),
          ),
        ],
      );
      final caption = find.byKey(const ValueKey('checkin-caption'));
      expect(
        tester.widget<TextField>(caption).controller!.text,
        'Kept privately',
      );
      Future<void> waitForPreview() async {
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (tester
              .widgetList<RawImage>(find.byType(RawImage))
              .any((w) => w.image != null)) {
            return;
          }
        }
        fail('Photo preview did not load');
      }

      await waitForPreview();
      await tester.enterText(caption, 'Updated private caption');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final repick = find.byKey(const ValueKey('checkin-retake'));
      Future<void> pickUntilReleased(String path) async {
        await tester.runAsync(() async {
          await tester.tap(repick);
          for (var i = 0; i < 100 && !files.discarded.contains(path); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await tester.pumpAndSettle();
        expect(files.discarded, contains(path));
      }

      await pickUntilReleased(replacement.path);
      expect(storage.read('j1')?.photo.path, original.photo.path);
      expect(files.discarded, isNot(contains(original.photo.path)));
      expect(
        tester.widget<TextField>(caption).controller!.text,
        'Updated private caption',
      );
      replacement.writeAsBytesSync(replacementBytes);
      await pickUntilReleased(original.photo.path);
      await waitForPreview();
      await tester.tap(find.byKey(const ValueKey('checkin-close')));
      await tester.pumpAndSettle();
      replacement.deleteSync();
      final reopened = CheckinDraftStorage(root, 'local');
      final restored = reopened.read('j1');
      expect(restored, isNotNull);
      expect(restored!.caption, 'Updated private caption');
      expect(restored.metric, original.metric);
      expect(restored.photo.fromLibrary, isTrue);
      expect(restored.photo.libraryOwner, 'local');
      expect(File(restored.photo.path).readAsBytesSync(), replacementBytes);
      expect(
        reopened.isWithdrawn(journeyId: 'j1', path: restored.photo.path),
        isTrue,
      );
      expect(CheckinDraftStorage(root, 'other').read('j1'), isNull);
      expect(checkIns.submitted, isEmpty);
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
    },
  );

  testWidgets(
    'F-40: library repick failure shows photo error toast and keeps existing photo',
    (tester) async {
      await pump(
        tester,
        extra: CapturedPhoto(
          journeyId: 'j1',
          path: '/tmp/lib.jpg',
          capturedAt: testNowUtc,
          fromLibrary: true,
        ),
        overrides: [
          galleryPickerProvider.overrideWithValue(_ThrowingGalleryPicker()),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('checkin-retake')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.text('Không xử lý được ảnh này. Thử ảnh khác nhé.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('caption field is a 48dp tap target (U5)', (tester) async {
    await pump(tester);
    final size = tester.getSize(find.byKey(const ValueKey('checkin-caption')));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('U21: weight-loss caption hint does not repeat the mood '
      'question', (tester) async {
    await pump(tester);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('checkin-caption')),
    );
    final hint = field.decoration!.hintText!;
    expect(hint, isNot(contains('cảm thấy')));
  });

  group('caption limit (FR-C4)', () {
    final counter = find.byKey(const ValueKey('checkin-caption-counter'));

    testWidgets('counter shows only from 120 characters', (tester) async {
      await pump(tester);
      expect(counter, findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'a' * 119,
      );
      await tester.pump();
      expect(counter, findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'a' * 120,
      );
      await tester.pump();
      expect(counter, findsOneWidget);
      expect(find.text('120/140'), findsOneWidget);
    });

    testWidgets('stops at 140 characters, counter turns to danger', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'a' * 150,
      );
      await tester.pump();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('checkin-caption')),
      );
      expect(field.controller!.text.length, 140);
      expect(find.text('140/140'), findsOneWidget);
      expect(tester.widget<Text>(counter).style!.color, OurneyUi.light.danger);
    });

    testWidgets('screen readers always get the count', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      final node = tester.getSemantics(
        find.byKey(const ValueKey('checkin-caption')),
      );
      expect(node.hint, contains('Đã nhập 0 trên 140 ký tự'));
      handle.dispose();
    });

    testWidgets('counts code points like the server (emoji = 1)', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        '💪' * 141,
      );
      await tester.pump();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('checkin-caption')),
      );
      expect(field.controller!.text.runes.length, 140);
      expect(find.text('140/140'), findsOneWidget);
    });
  });

  group('caption field style', () {
    testWidgets('rounded, filled, 1.5dp border, accent focus, no label', (
      tester,
    ) async {
      await pump(tester);
      final deco = tester
          .widget<TextField>(find.byKey(const ValueKey('checkin-caption')))
          .decoration!;
      final rest = deco.enabledBorder! as OutlineInputBorder;
      expect(rest.borderRadius, BorderRadius.circular(16));
      expect(rest.borderSide.width, 1.5);
      final ui = Theme.of(
        tester.element(find.byKey(const ValueKey('checkin-caption'))),
      ).extension<OurneyUi>()!;
      expect(deco.fillColor, ui.fill);
      final focus = deco.focusedBorder! as OutlineInputBorder;
      expect(focus.borderSide.width, 2);
      // The placeholder is the label: no text above the field.
      expect(find.text('Chú thích'), findsNothing);
      expect(deco.hintText, isNotEmpty);
    });
  });

  group('keyboard collapses the photo', () {
    testWidgets('photo becomes a 72x96 thumbnail beside the caption', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('checkin-photo-thumb')), findsNothing);
      final fullPhoto = tester.getSize(
        find.byKey(const ValueKey('checkin-retake')),
      );
      expect(fullPhoto.height, greaterThanOrEqualTo(48));
      await tester.tap(find.byKey(const ValueKey('checkin-caption')));
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'Hello',
      );

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final thumb = find.byKey(const ValueKey('checkin-photo-thumb'));
      expect(thumb, findsOneWidget);
      expect(tester.getSize(thumb), const Size(72, 96));
      expect(find.byKey(const ValueKey('checkin-retake')), findsNothing);
      // Caption keeps its text and sits to the right of the thumbnail.
      final caption = tester.widget<TextField>(
        find.byKey(const ValueKey('checkin-caption')),
      );
      expect(caption.controller!.text, 'Hello');
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('checkin-caption'))).dx,
        greaterThan(tester.getTopRight(thumb).dx),
      );
      // Post stays reachable on top of the keyboard.
      expect(find.byKey(const ValueKey('checkin-post')), findsOneWidget);

      // Keyboard closed by the system (Android back) while the caption keeps
      // focus: the focus is dropped and the full photo returns.
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkin-photo-thumb')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('checkin-caption')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(thumb, findsOneWidget);
      // Tapping the thumbnail takes the focus off the caption: full photo.
      await tester.tap(thumb);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('checkin-photo-thumb')), findsNothing);
      expect(find.byKey(const ValueKey('checkin-retake')), findsOneWidget);
    });
  });

  group('extra photos the same day (FR-C7/C8, bug #2)', () {
    testWidgets('posts at once, adds photo 2, does not count the day twice', (
      tester,
    ) async {
      checkIns.existing.add(testCheckIn(testToday));
      await pump(tester);
      await tapPost(tester);
      expect(
        find.byKey(const ValueKey('checkin-replace-dialog')),
        findsNothing,
      );
      await tester.pump();

      expect(checkIns.submitted, hasLength(1));
      expect(find.text('Đã thêm ảnh thứ 2'), findsOneWidget);
      expect(find.text('+1 ngày'), findsNothing);
      await finishSuccess(tester);
    });

    testWidgets('third photo of the day says photo 3', (tester) async {
      checkIns.existing
        ..add(testCheckIn(testToday))
        ..add(testCheckIn(testToday));
      await pump(tester);
      await tapPost(tester);
      await tester.pump();
      expect(checkIns.submitted, hasLength(1));
      expect(find.text('Đã thêm ảnh thứ 3'), findsOneWidget);
      await finishSuccess(tester);
    });

    testWidgets('a check-in yesterday is the first photo of today', (
      tester,
    ) async {
      checkIns.existing.add(testCheckIn(testToday.addDays(-1)));
      await pump(tester);
      await tapPost(tester);
      expect(checkIns.submitted, hasLength(1));
      expect(find.textContaining('Đã thêm ảnh thứ'), findsNothing);
      await finishSuccess(tester);
    });
  });

  group('metric', () {
    testWidgets('weight loss: metric is private by default (FR-B7)', (
      tester,
    ) async {
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            templateId: TemplateId.weightLoss,
            metricName: 'Cân nặng',
            metricUnit: 'kg',
            hideMetricDefault: true,
          ),
        ],
      );
      await pump(tester);
      expect(find.text('Cân nặng (kg)'), findsOneWidget);
      expect(find.text('Chỉ mình bạn thấy số này'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('checkin-metric')),
        '72,5',
      );
      await tapPost(tester);
      expect(checkIns.submitted.single.metricValue, 72.5);
      await finishSuccess(tester);
    });

    testWidgets('the last logged value is a hint, never prefilled text', (
      tester,
    ) async {
      journeys = FakeJourneyRepository(
        journeys: [
          testJourney(
            templateId: TemplateId.weightLoss,
            metricName: 'Cân nặng',
            metricUnit: 'kg',
          ),
        ],
      );
      await pump(
        tester,
        // What the camera passes: the last logged weight as a fallback.
        extra: CapturedPhoto(
          journeyId: 'j1',
          path: '/tmp/shot.jpg',
          capturedAt: testNowUtc,
          initialMetricValue: 65.2,
        ),
      );
      final field = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const ValueKey('checkin-metric')),
          matching: find.byType(EditableText),
          matchRoot: true,
        ),
      );
      expect(field.controller.text, isEmpty);
      expect(find.text('Lần trước: 65,2'), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('checkin-metric')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Hiện'));
      await tester.pump();
      expect(find.text('Lần trước: 65,2'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-metric')),
        '62',
      );
      await tapPost(tester);
      expect(checkIns.submitted.single.metricValue, 62);
      await finishSuccess(tester);
    });

    testWidgets('membership hideMetric=false overrides the default', (
      tester,
    ) async {
      journeys = FakeJourneyRepository(
        journeys: [testJourney(metricName: 'Minutes', hideMetricDefault: true)],
        membership: Membership(
          journeyId: 'j1',
          userId: 'me',
          role: MemberRole.owner,
          status: MemberStatus.active,
          joinedAt: DateTime.utc(2026, 10, 1),
        ),
      );
      await pump(tester);
      expect(find.byKey(const ValueKey('checkin-metric')), findsOneWidget);
      expect(find.text('Chỉ mình bạn thấy số này'), findsNothing);
    });

    testWidgets(
      'invalid value blocks posting and scrolls field into view (UX-17)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 460);
        addTearDown(tester.view.reset);
        journeys = FakeJourneyRepository(
          journeys: [testJourney(metricName: 'Phút')],
        );
        await pump(tester);
        await tester.enterText(
          find.byKey(const ValueKey('checkin-metric')),
          '1.2.3',
        );
        // Scroll back to the very top so the metric field at the bottom is off-screen.
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scrollable.position.jumpTo(0);
        await tester.pump();
        expect(scrollable.position.pixels, 0);

        await tester.tap(find.byKey(const ValueKey('checkin-post')));
        await tester.pumpAndSettle();
        expect(find.text('Nhập một số hợp lệ'), findsOneWidget);
        expect(scrollable.position.pixels, greaterThan(0));
        expect(checkIns.submitted, isEmpty);
      },
    );

    testWidgets('no metric field when the journey has none', (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('checkin-metric')), findsNothing);
    });
  });

  group('milestones (FR-C8)', () {
    testWidgets('7-day streak: milestone title and share offer', (
      tester,
    ) async {
      checkIns.existing.addAll([
        for (var i = 1; i <= 6; i++) testCheckIn(testToday.addDays(-i)),
      ]);
      await pump(tester);
      await tapPost(tester);

      expect(find.text('7 ngày liên tục!'), findsOneWidget);

      await tester.pump(CheckinSuccessView.autoCloseDelay);
      // A milestone does not auto-close.
      expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('checkin-share')));
      await tester.tap(find.byKey(const ValueKey('checkin-share')));
      // The success view is replaced by /share.
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stub-share')), findsOneWidget);
      expect(log.locations.last, '/share/j1');
    });

    testWidgets('finish line wins over the streak milestone', (tester) async {
      journeys = FakeJourneyRepository(
        journeys: [testJourney(start: testToday.addDays(-6), durationDays: 7)],
      );
      checkIns.existing.addAll([
        for (var i = 1; i <= 6; i++) testCheckIn(testToday.addDays(-i)),
      ]);
      await pump(tester);
      await tapPost(tester);
      expect(find.text('Về đích rồi!'), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-share')), findsOneWidget);
    });

    testWidgets('reduce motion: the milestone still shows', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      checkIns.existing.addAll([
        for (var i = 1; i <= 6; i++) testCheckIn(testToday.addDays(-i)),
      ]);
      await pump(tester);
      await tapPost(tester);
      expect(find.text('7 ngày liên tục!'), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-share')), findsOneWidget);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('haptics toggle off: the success view gets no haptic', (
    tester,
  ) async {
    await pump(tester, prefsValues: {HapticsEnabled.prefsKey: false});
    await tapPost(tester);
    final view = tester.widget<CheckinSuccessView>(
      find.byType(CheckinSuccessView),
    );
    expect(view.haptics, isFalse);
    await finishSuccess(tester);
  });

  group('errors', () {
    testWidgets(
      'ended rejection preserves the draft until confirmed and stops stale taps',
      (tester) async {
        checkIns.submitError = const OurneyException(OurneyErrorCode.ended);
        late ProviderContainer container;
        await pump(tester, before: (c) => container = c);
        final files = container.read(draftFilesProvider) as FakeDraftFiles;
        final caption = find.byKey(const ValueKey('checkin-caption'));
        await tester.enterText(caption, 'Một ngày đẹp');
        final stalePost = tester
            .widget<UiButton>(find.byKey(const ValueKey('checkin-post')))
            .onPressed!;
        await tapPost(tester);
        await tester.pumpAndSettle();
        stalePost();
        await tester.pumpAndSettle();
        expect(compressor.sources, [photo.path]);
        expect(find.byKey(const ValueKey('checkin-post')), findsNothing);
        expect(
          find.text('Hành trình đã kết thúc nên không check-in thêm được.'),
          findsOneWidget,
        );
        final view = find.byKey(const ValueKey('checkin-view-journey'));
        await tester.tap(view);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Ảnh vừa chụp chưa được lưu'),
          findsOneWidget,
        );
        await tester.tap(find.text('Ở lại'));
        await tester.pumpAndSettle();
        expect(find.text('Một ngày đẹp'), findsOneWidget);
        expect(files.discarded, isNot(contains(photo.path)));
        await tester.tap(view);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('checkin-ended-discard')));
        await tester.pumpAndSettle();
        expect(log.locations.last, '/journey/j1');
        expect(files.discarded, contains(photo.path));
        expect(container.read(checkinDraftsProvider).photoFor('j1'), isNull);
      },
    );

    testWidgets('temporary failure retries the same photo and caption', (
      tester,
    ) async {
      checkIns.submitError = StateError('temporary');
      await pump(tester);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'Giữ lời nhắn',
      );
      await tapPost(tester);
      await tester.pumpAndSettle();
      checkIns.submitError = null;
      await tapPost(tester);
      expect(checkIns.submitted.single.caption, 'Giữ lời nhắn');
      expect(compressor.sources, [photo.path, photo.path]);
      await finishSuccess(tester);
    });

    testWidgets(
      'camera original can be saved after an ended rejection and a save failure',
      (tester) async {
        final saver = FakeSaver()..error = StateError('permission denied');
        checkIns.submitError = const OurneyException(OurneyErrorCode.ended);
        await pump(
          tester,
          overrides: [shareCardSaverProvider.overrideWithValue(saver)],
        );
        await tapPost(tester);
        final save = find.byKey(const ValueKey('checkin-save-photo'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(saver.saved, isEmpty);
        saver.error = null;
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(saver.saved, [(path: photo.path, mimeType: 'image/jpeg')]);
        expect(tester.widget<UiButton>(save).onPressed, isNull);
        expect(compressor.sources, [photo.path]);
      },
    );

    testWidgets('compression failure shows a photo error', (tester) async {
      compressor.fail = true;
      await pump(tester);
      await tapPost(tester);
      await tester.pump();
      expect(
        find.text('Không xử lý được ảnh này. Thử ảnh khác nhé.'),
        findsOneWidget,
      );
      expect(checkIns.submitted, isEmpty);
    });

    testWidgets('opened without a photo shows a way back', (tester) async {
      await pump(tester, noPhoto: true);
      expect(find.byKey(const ValueKey('checkin-missing-photo')), findsOne);
    });

    testWidgets('unknown journey shows a way back and discards the draft', (
      tester,
    ) async {
      journeys.journeys.clear();
      late ProviderContainer container;
      await pump(tester, before: (c) => container = c);
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      expect(find.byKey(const ValueKey('checkin-missing-journey')), findsOne);

      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      expect(files.discarded, ['/tmp/shot.jpg']);
      expect(container.read(checkinDraftsProvider).photoFor('j1'), isNull);
    });

    testWidgets('Close while the journey is loading keeps the draft', (
      tester,
    ) async {
      final pending = Completer<Journey?>();
      late ProviderContainer container;
      await pump(
        tester,
        settle: false,
        before: (c) => container = c,
        overrides: [
          checkinJourneyProvider('j1')
              .overrideWith((ref) => Stream.fromFuture(pending.future)),
        ],
      );
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      expect(find.byType(UiSpinner), findsOneWidget);

      await tester.tap(find.byType(UiIconButton));
      await tester.pumpAndSettle();
      expect(files.discarded, isEmpty);
      expect(
        container.read(checkinDraftsProvider).photoFor('j1')?.path,
        '/tmp/shot.jpg',
      );
    });

    testWidgets('Close while the journey lookup is in error keeps the draft', (
      tester,
    ) async {
      late ProviderContainer container;
      await pump(
        tester,
        before: (c) => container = c,
        overrides: [
          checkinJourneyProvider('j1').overrideWith(
            (ref) => Stream<Journey?>.error(
              const OurneyException(OurneyErrorCode.unknown),
            ),
          ),
        ],
      );
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      expect(find.byKey(const ValueKey('checkin-journey-error')), findsOne);

      await tester.tap(find.byType(UiIconButton));
      await tester.pumpAndSettle();
      expect(files.discarded, isEmpty);
      expect(
        container.read(checkinDraftsProvider).photoFor('j1')?.path,
        '/tmp/shot.jpg',
      );
    });

    test('account switch, sign-out, and resetAccountLocalState discard draft files', () async {
      final prefs = await testPrefs();
      final auth = FakeAuthRepository(userId: 'u1');
      final container = ProviderContainer(
        overrides: [
          ...baseOverrides(prefs: prefs, config: testBackendConfig),
          authRepositoryProvider.overrideWithValue(auth),
        ],
      );
      addTearDown(container.dispose);
      final files = container.read(draftFilesProvider) as FakeDraftFiles;
      final sub = container.listen(currentUserIdProvider, (_, _) {});
      addTearDown(sub.close);

      const emptyExtras = (
        mood: null,
        minutes: null,
        customMinutes: false,
        hearts: null,
        cook: null,
        paceDigits: '',
        place: '',
        dish: '',
        km: '',
      );

      container.read(checkinDraftsProvider).save((
        photo: CapturedPhoto(
          journeyId: 'j1',
          path: '/tmp/u1-draft.jpg',
          capturedAt: testNowUtc,
        ),
        caption: 'u1',
        metric: '',
        extras: emptyExtras,
      ));
      expect(
        container.read(checkinDraftsProvider).photoFor('j1')?.path,
        '/tmp/u1-draft.jpg',
      );

      // Switching from u1 to u2 disposes u1's drafts and deletes its file.
      auth.emit('u2');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(checkinDraftsProvider).photoFor('j1'), isNull);
      expect(files.discarded, ['/tmp/u1-draft.jpg']);

      // Signing out (u2 -> null) also discards u2's draft file.
      container.read(checkinDraftsProvider).save((
        photo: CapturedPhoto(
          journeyId: 'j1',
          path: '/tmp/u2-draft.jpg',
          capturedAt: testNowUtc,
        ),
        caption: 'u2',
        metric: '',
        extras: emptyExtras,
      ));
      auth.emit(null);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(checkinDraftsProvider).photoFor('j1'), isNull);
      expect(files.discarded, ['/tmp/u1-draft.jpg', '/tmp/u2-draft.jpg']);

      // Local-only wipe (userId stays null) clears and invalidates drafts.
      container.read(checkinDraftsProvider).save((
        photo: CapturedPhoto(
          journeyId: 'j1',
          path: '/tmp/local-draft.jpg',
          capturedAt: testNowUtc,
        ),
        caption: 'local',
        metric: '',
        extras: emptyExtras,
      ));
      final resetRunner = Provider<Future<void>>(
        (ref) => resetAccountLocalState(ref),
      );
      await container.read(resetRunner);
      expect(container.read(checkinDraftsProvider).photoFor('j1'), isNull);
      expect(files.discarded, [
        '/tmp/u1-draft.jpg',
        '/tmp/u2-draft.jpg',
        '/tmp/local-draft.jpg',
      ]);
    });
  });

  group('compose + posted (kit UI)', () {
    for (final brightness in Brightness.values) {
      testWidgets('${brightness.name}: compose fits 320dp at 1.35x text', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester, brightness: brightness);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('checkin-retake')), findsOneWidget);
        expect(find.byKey(const ValueKey('checkin-post')), findsOneWidget);
        expect(find.text('Chỉ mình bạn'), findsOneWidget);
        for (final key in ['checkin-retake', 'checkin-post']) {
          final size = tester.getSize(find.byKey(ValueKey(key)));
          expect(size.height, greaterThanOrEqualTo(44), reason: key);
        }
      });

      testWidgets('${brightness.name}: posted fits 320dp at 1.35x text', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(tester, brightness: brightness);
        await tapPost(tester);
        expect(find.byKey(const ValueKey('checkin-success')), findsOneWidget);
        expect(find.byKey(const ValueKey('checkin-streak')), findsOneWidget);
        expect(find.textContaining('NGÀY '), findsOneWidget);
        expect(tester.takeException(), isNull);
        await finishSuccess(tester);
      });
    }

    testWidgets('an account switch during capture discards the late shot', (
      tester,
    ) async {
      final auth = FakeAuthRepository(userId: 'owner');
      final camera = _PendingShot();
      late ProviderContainer container;
      await pump(
        tester,
        config: testBackendConfig,
        before: (c) => container = c,
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          cameraSessionFactoryProvider.overrideWithValue(() => camera),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('checkin-retake')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('retake-shutter')));
      await tester.pump();
      auth.emit('other');
      await tester.pumpAndSettle();
      camera.result.complete('/tmp/late.jpg');
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('checkin-missing-photo')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('retake-accept')), findsNothing);
      expect(find.text('Đã thay ảnh'), findsNothing);
      expect(
        (container.read(draftFilesProvider) as FakeDraftFiles).discarded,
        contains('/tmp/late.jpg'),
      );
      expect(container.read(checkinDraftsProvider).photoFor('j1'), isNull);
      expect(checkIns.submitted, isEmpty);
    });

    testWidgets(
      'a late shutter from before pause leaves the next retake pending',
      (tester) async {
        final camera = _PendingShot();
        final interrupted = camera.result;
        late FakeDraftFiles files;
        await pump(
          tester,
          overrides: [
            cameraSessionFactoryProvider.overrideWithValue(() => camera),
          ],
          before: (c) => files = c.read(draftFilesProvider) as FakeDraftFiles,
        );
        final shutter = find.byKey(const ValueKey('retake-shutter'));
        await tester.tap(find.byKey(const ValueKey('checkin-retake')));
        await tester.pumpAndSettle();
        await tester.tap(shutter);
        await tester.pump(const Duration(seconds: 6));
        backgroundAndReturn(tester);
        await tester.pumpAndSettle();
        camera.result = Completer<String>();
        expect(tester.widget<UiShutter>(shutter).onPressed, isNotNull);
        await tester.tap(shutter);
        interrupted.complete('/tmp/interrupted.jpg');
        await tester.pump(const Duration(seconds: 5));
        expect(files.discarded, ['/tmp/interrupted.jpg']);
        expect(tester.widget<UiShutter>(shutter).onPressed, isNull);
        expect(find.byKey(const ValueKey('retake-accept')), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('checkin-post')), findsOneWidget);
        camera.result.complete(photo.path);
        await tester.pumpAndSettle();
        expect(files.discarded, ['/tmp/interrupted.jpg']);
        expect(checkIns.submitted, isEmpty);
      },
    );

    for (final result in [
      'cancel',
      'back',
      'start failure',
      'shutter failure',
      'shutter timeout',
      'accept',
    ]) {
      testWidgets('retake $result preserves all fields for a single post', (
        tester,
      ) async {
        final camera = switch (result) {
          'shutter failure' => _FailingShot(),
          'shutter timeout' => _PendingShot(),
          _ => FakeCameraSession(picturePath: '/tmp/replacement.jpg'),
        };
        journeys = FakeJourneyRepository(
          journeys: [
            testJourney(
              templateId: TemplateId.weightLoss,
              metricName: 'Cân nặng',
              metricUnit: 'kg',
            ),
          ],
        );
        late FakeDraftFiles files;
        await pump(
          tester,
          overrides: [
            cameraSessionFactoryProvider.overrideWithValue(() => camera),
          ],
          before: (c) => files = c.read(draftFilesProvider) as FakeDraftFiles,
        );
        final caption = find.byKey(const ValueKey('checkin-caption'));
        final metric = find.byKey(const ValueKey('checkin-metric'));
        final mood = find.byKey(const ValueKey('checkin-mood-light'));
        await tester.enterText(caption, 'Vẫn đi bộ mỗi sáng');
        await tester.ensureVisible(metric);
        await tester.enterText(metric, '64,5');
        await tester.ensureVisible(mood);
        await tester.tap(mood);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final retake = find.byKey(const ValueKey('checkin-retake'));
        await tester.ensureVisible(retake);
        if (result == 'start failure') {
          camera.failure = CameraFailure.unavailable;
        }
        await tester.tap(retake);
        await tester.pumpAndSettle();
        if (result != 'start failure') {
          expect(find.byKey(const ValueKey('checkin-post')), findsNothing);
          await tester.tap(find.byKey(const ValueKey('retake-shutter')));
          await tester.pumpAndSettle();
          expect(files.discarded, isEmpty);
          if (result == 'shutter timeout') {
            await tester.pump(const Duration(seconds: 10));
            await tester.pumpAndSettle();
            expect(find.byKey(const ValueKey('checkin-post')), findsOneWidget);
            expect(
              find.text('Chụp ảnh mất quá nhiều thời gian.'),
              findsOneWidget,
            );
            (camera as _PendingShot).result.complete('/tmp/replacement.jpg');
          } else if (result == 'back') {
            await tester.binding.handlePopRoute();
          } else if (result == 'accept' || result == 'cancel') {
            await tester.tap(find.byKey(ValueKey('retake-$result')));
          }
          await tester.pumpAndSettle();
        }
        final accepted = result == 'accept';
        expect(
          find.text('Đã thay ảnh'),
          accepted ? findsOneWidget : findsNothing,
        );
        if (result == 'start failure') {
          expect(find.text('Camera chưa mở được'), findsOneWidget);
        }
        if (result == 'shutter failure') {
          expect(find.text('Chụp chưa được. Thử lại nhé.'), findsOneWidget);
        }
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'Check-in photo preview',
        );
        expect(
          files.discarded,
          accepted
              ? [photo.path]
              : result.endsWith('failure')
              ? isEmpty
              : ['/tmp/replacement.jpg'],
        );
        expect(
          tester.widget<TextField>(caption).controller!.text,
          'Vẫn đi bộ mỗi sáng',
        );
        expect(tester.widget<UiChip>(mood).selected, isTrue);
        expect(checkIns.submitted, isEmpty);
        await tapPost(tester);
        final submitted = checkIns.submitted.single;
        expect(
          compressor.sources.single,
          accepted ? '/tmp/replacement.jpg' : photo.path,
        );
        expect(submitted.caption, 'Vẫn đi bộ mỗi sáng');
        expect(submitted.metricValue, 64.5);
        expect(submitted.extras.mood, 'light');
        expect(submitted.fromLibrary, isFalse);
        await finishSuccess(tester);
      });
    }
  });
}

class _JourneyClock extends TzCheckinClock {
  @override
  DateTime nowUtc() => testNowUtc;
}

class _AudienceStream extends FakeSharingRepository {
  _AudienceStream({super.viewers});

  final updates = StreamController<JourneyShareState>.broadcast();

  @override
  Stream<JourneyShareState> watchShareState(String journeyId) => updates.stream;
}

class _CheckInsWithUpdates extends FakeCheckInRepository {
  _CheckInsWithUpdates(this.updates);

  final Stream<List<CheckIn>> updates;

  @override
  Stream<List<CheckIn>> watchForJourney(String journeyId, {String? userId}) =>
      updates;
}

class _SlowGateway extends FakeNotificationGateway {
  _SlowGateway(this.answer);

  final Future<bool> answer;

  @override
  Future<bool> requestPermission() async {
    requests++;
    granted = await answer;
    return granted;
  }
}

class _ThrowingGalleryPicker extends FakeGalleryPicker {
  @override
  Future<String?> pickPhoto() async =>
      throw const OurneyException(OurneyErrorCode.unknown);
}

class _PendingShot extends FakeCameraSession {
  var result = Completer<String>();

  @override
  Future<String> takePicture() => result.future;
}

class _FailingShot extends FakeCameraSession {
  @override
  Future<String> takePicture() async =>
      throw const CameraStartException(CameraFailure.failed);
}
