import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ourney/app/config.dart';
import 'package:ourney/app/gallery_recovery.dart';
import 'package:ourney/app/localization.dart';
import 'package:ourney/app/navigator_keys.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/app/theme/app_theme.dart';
import 'package:ourney/features/camera/camera_providers.dart';
import 'package:ourney/features/checkin/captured_photo.dart';
import 'package:ourney/features/checkin/checkin_drafts.dart';
import 'package:ourney/features/checkin/checkin_screen.dart';
import 'package:ourney/features/checkin/dev_image_share.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/checkin/routes.dart';

import '../../app/test_helpers.dart';
import 'fakes.dart';

/// Releases the result of a real file copy at a deterministic widget frame.
class _CopyGate extends CheckinDraftStorage {
  _CopyGate(super.root, super.userId, {super.libraryOwner});

  final result = Completer<String>();
  String? requested;

  @override
  Future<String> copyPhoto(String sourcePath) {
    requested = sourcePath;
    return result.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ourney/dev_image_share');
  const source = '/synthetic/tmp/one-image.png';
  const target = ValueKey('journey-picker-j1');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late FakeCheckInRepository posts;
  late FakeDraftFiles files;
  late int? offer;
  late int reads;
  late String? image;
  late ProviderContainer container;
  late GoRouter router;
  Completer<String?>? delayed;

  setUp(() {
    posts = FakeCheckInRepository();
    files = FakeDraftFiles();
    offer = 1;
    reads = 0;
    image = source;
    delayed = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'peek':
          return offer == null
              ? null
              : {'id': offer, 'received': testNowUtc.millisecondsSinceEpoch};
        case 'read':
          reads++;
          return delayed == null ? image : await delayed!.future;
        case 'release':
          if (offer == call.arguments) offer = null;
          return null;
        default:
          throw MissingPluginException();
      }
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> start(
    WidgetTester tester, {
    FakeAuthRepository? auth,
    bool draft = false,
    Completer<List<XFile>>? recovery,
    CheckinDraftStorage? storage,
  }) async {
    final prefs = await testPrefs({OnboardingComplete.prefsKey: true});
    final journeys = FakeJourneyRepository(
      journeys: [testJourney(durationDays: null)],
    );
    final localRouter = recovery == null
        ? GoRouter(
            navigatorKey: rootNavigatorKey,
            initialLocation: AppRoutes.journeys,
            routes: [
              GoRoute(
                path: AppRoutes.journeys,
                builder: (_, _) => const Scaffold(body: Text('journeys')),
              ),
              ...checkinRoutes,
              GoRoute(
                path: '/journey/:id',
                builder: (_, _) => const Scaffold(body: Text('detail')),
              ),
            ],
          )
        : null;
    container = ProviderContainer(
      overrides: [
        ...baseOverrides(
          prefs: prefs,
          journeys: journeys,
          checkIns: posts,
          draftFiles: files,
          config: auth == null
              ? const AppConfig.localOnly()
              : testBackendConfig,
        ),
        if (auth != null) authRepositoryProvider.overrideWithValue(auth),
        if (localRouter != null) routerProvider.overrideWithValue(localRouter),
        if (storage != null)
          checkinDraftStorageProvider.overrideWithValue(storage),
        if (recovery != null)
          lostGalleryFilesProvider.overrideWithValue(() => recovery.future),
        captureJourneysProvider.overrideWith(
          (_) => Stream.value(journeys.journeys),
        ),
        photoCompressorProvider.overrideWithValue(FakePhotoCompressor()),
      ],
    );
    router = container.read(routerProvider);
    if (draft) {
      container.read(checkinDraftsProvider).save((
        photo: CapturedPhoto(
          journeyId: 'j1',
          path: '/synthetic/existing',
          capturedAt: testNowUtc,
        ),
        caption: 'đang viết',
        metric: '',
        extras: (
          mood: null,
          minutes: null,
          customMinutes: false,
          hearts: null,
          cook: null,
          paceDigits: '',
          place: '',
          dish: '',
          km: '',
        ),
      ));
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: DevImageShareHost(
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: ourneyLocalizationsDelegates,
            supportedLocales: ourneySupportedLocales,
            locale: const Locale('vi'),
            theme: buildAppTheme(Brightness.light),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      localRouter?.dispose();
      container.dispose();
    });
    await tester.pumpAndSettle();
  }

  Future<void> notify(WidgetTester tester) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('available'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'cold SEND waits for initial gallery recovery in the production router',
    (tester) async {
      final recovery = Completer<List<XFile>>();
      await start(tester, recovery: recovery);
      expect(router.routerDelegate.currentConfiguration.isEmpty, isTrue);
      expect(offer, 1);
      expect(reads, 0);
      recovery.complete([]);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.byKey(target), findsOneWidget);
      expect(reads, 0);
      expect(posts.submitted, isEmpty);
      rootNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'warm share from a journey detail preserves the underlying page on cancel',
    (tester) async {
      offer = null;
      await start(tester);
      unawaited(router.push<void>('/journey/j1'));
      await tester.pumpAndSettle();
      offer = 2;
      await notify(tester);
      expect(find.byKey(target), findsOneWidget);
      rootNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('detail'), findsOneWidget);
      expect(posts.submitted, isEmpty);
    },
  );

  testWidgets(
    'cold share requires explicit journey and Post, repeat and resume do not post twice',
    (tester) async {
      await start(tester);
      expect(find.byKey(target), findsOneWidget);
      expect(reads, 0);
      expect(posts.submitted, isEmpty);
      await tester.tap(find.byKey(target));
      await tester.pumpAndSettle();
      final photo = tester
          .widget<CheckinScreen>(find.byType(CheckinScreen))
          .photo!;
      expect(
        (photo.journeyId, photo.path, photo.libraryOwner, photo.fromLibrary),
        ('j1', source, 'local', true),
      );
      expect(photo.capturedAt, testNowUtc);
      await notify(tester);
      expect(reads, 1);
      expect(posts.submitted, isEmpty);
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'ảnh thử',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('checkin-post')));
      await tester.tap(find.byKey(const ValueKey('checkin-post')));
      await tester.pump();
      await tester.pump();
      expect(posts.submitted.single.caption, 'ảnh thử');
      expect(posts.submitted.single.journeyId, 'j1');
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      await notify(tester);
      expect(posts.submitted, hasLength(1));
      expect(reads, 1);
    },
  );

  testWidgets(
    'warm offer can cancel before copying; unreadable image leaves current page',
    (tester) async {
      offer = null;
      await start(tester);
      offer = 2;
      await notify(tester);
      expect(find.byKey(target), findsOneWidget);
      rootNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(offer, isNull);
      expect(reads, 0);
      offer = 3;
      image = null;
      await notify(tester);
      await tester.tap(find.byKey(target));
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(router.state.uri.path, AppRoutes.journeys);
      expect(posts.submitted, isEmpty);
      await tester.pump(const Duration(seconds: 6));
    },
  );

  testWidgets('existing draft and caption survive an incoming image', (
    tester,
  ) async {
    await start(tester, draft: true);
    expect(find.byKey(target), findsNothing);
    expect(reads, 0);
    expect(offer, isNull);
    final drafts = container.read(checkinDraftsProvider);
    final old = drafts.photoFor('j1')!;
    expect(old.path, '/synthetic/existing');
    expect(drafts.takeFor(old)!.caption, 'đang viết');
    expect(files.discarded, isEmpty);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets(
    'shared photo and exact caption are available to its owner after pause and restart',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('shared-photo-');
      addTearDown(() => root.deleteSync(recursive: true));
      final sourceFile = File('${root.path}/incoming.jpg')
        ..writeAsBytesSync([7, 12, 9]);
      image = sourceFile.path;
      const account = '2f79b456-1cec-4c5a-a2be-85ca46aec123';
      final gate = _CopyGate(root, account, libraryOwner: 'local');
      final disk = CheckinDraftStorage(root, account, libraryOwner: 'local');
      await start(tester, storage: gate);
      await tester.tap(find.byKey(target));
      await tester.pumpAndSettle();
      expect(gate.requested, sourceFile.path);
      expect(find.byType(CheckinScreen), findsNothing);
      final retained = (await tester.runAsync(
        () => disk.copyPhoto(sourceFile.path),
      ))!;
      gate.result.complete(retained);
      await tester.pumpAndSettle();
      expect(
        tester.widget<CheckinScreen>(find.byType(CheckinScreen)).photo!.path,
        retained,
      );
      await tester.enterText(
        find.byKey(const ValueKey('checkin-caption')),
        'Đúng chữ đầu 489',
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      final restarted = CheckinDrafts(
        files,
        CheckinDraftStorage(root, account, libraryOwner: 'local'),
      );
      addTearDown(restarted.dispose);
      final offered = restarted.photoFor('j1')!;
      expect(offered.libraryOwner, 'local');
      expect(offered.fromLibrary, isTrue);
      expect(offered.capturedAt, testNowUtc);
      expect(File(offered.path).readAsBytesSync(), [7, 12, 9]);
      expect(restarted.takeFor(offered)!.caption, 'Đúng chữ đầu 489');
      expect(CheckinDraftStorage(root, 'another-account').read('j1'), isNull);
      expect(posts.submitted, isEmpty);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
    },
  );

  testWidgets(
    'account switch while retaining shared image releases the unclaimed private copy',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('shared-session-');
      addTearDown(() => root.deleteSync(recursive: true));
      final auth = FakeAuthRepository(userId: 'a');
      final gate = _CopyGate(root, 'a');
      await start(tester, auth: auth, storage: gate);
      await tester.tap(find.byKey(target));
      await tester.pumpAndSettle();
      expect(gate.requested, source);
      auth.emit('b');
      await tester.pump();
      final leftover = '${root.path}/unclaimed.jpg';
      gate.result.complete(leftover);
      await tester.pumpAndSettle();
      expect(files.discarded, containsAll([source, leftover]));
      expect(find.byType(CheckinScreen), findsNothing);
      expect(posts.submitted, isEmpty);
    },
  );

  testWidgets('signed-out receiver consumes the offer without reading it', (
    tester,
  ) async {
    await start(tester, auth: FakeAuthRepository());
    expect(offer, isNull);
    expect(reads, 0);
    expect(find.byKey(target), findsNothing);
    expect(posts.submitted, isEmpty);
  });

  testWidgets(
    'account replacement while reading discards only the temporary copy',
    (tester) async {
      final auth = FakeAuthRepository(userId: 'a');
      await start(tester, auth: auth);
      delayed = Completer<String?>();
      await tester.tap(find.byKey(target));
      await tester.pumpAndSettle();
      auth.emit('b');
      await tester.pump();
      delayed!.complete(source);
      await tester.pumpAndSettle();
      expect(offer, isNull);
      expect(files.discarded, [source]);
      expect(find.byType(CheckinScreen), findsNothing);
      expect(posts.submitted, isEmpty);
    },
  );
}
