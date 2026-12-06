import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/data/data_providers.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/reminders/data/notification_gateway.dart';
import 'package:ourney/features/safety/data/safety_providers.dart';
import 'package:ourney/features/share_card/data/share_card_exporter.dart';
import 'package:ourney/features/share_card/data/share_card_providers.dart';
import 'package:ourney_core/ourney_core.dart';

import '../app/test_helpers.dart';
import '../data/data_test_helpers.dart';
import '../features/reminders/reminders_fakes.dart'
    show FakeNotificationGateway;
import '../features/share_card/share_card_fakes.dart' show FakeSharer;

// Substitute only the native gallery destination. The engine renders and
// encodes the very same boundary the user saw.
class _Gallery implements ShareCardSaver {
  _Gallery(this.file);
  final File file;
  @override
  Future<String> saveImage({
    required String path,
    required String mimeType,
  }) async {
    await File(path).copy(file.path);
    return file.path;
  }
}

void main() {
  testOurneyFlow('Journeys → private preview, save, skip, restart and reopen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ourney-first-week-');
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } on PathAccessException catch (e) {
        // flutter_tester on Windows may keep a decoded fixture mapped until exit.
        if (!Platform.isWindows || e.osError?.errorCode != 32) rethrow;
      }
    });
    final db = memoryDb();
    final saved = File('${dir.path}/gallery.png');
    final sharer = FakeSharer();
    final now = DateTime.now().toUtc();
    final overrides = [
      journeysClockProvider.overrideWithValue(Clock.fixed(now)),
      notificationGatewayProvider.overrideWithValue(
        FakeNotificationGateway(granted: false),
      ),
      ...dataOverrides(
        DataEnvironment(
          db: db,
          mediaRoot: Directory('${dir.path}/media'),
          listenLifecycle: false,
          autoSync: false,
        ),
      ),
      shareCardExporterProvider.overrideWithValue(
        ShareCardExporter(tempDirectory: () async => dir),
      ),
      shareCardSaverProvider.overrideWithValue(_Gallery(saved)),
      shareCardSharerProvider.overrideWithValue(sharer),
    ];
    Future<void> waitFor(bool Function() ready, [String? reason]) async {
      for (var i = 0; i < 140 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 16)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ready(), isTrue, reason: reason);
    }

    // Drift transactions and file I/O need both real time and widget frames.
    Future<T> finish<T>(Future<T> work) async {
      var done = false;
      final result = work.whenComplete(() => done = true);
      await waitFor(() => done, 'repository operation did not finish');
      return result;
    }

    var app = await pumpOurneyApp(tester, overrides: overrides);
    final today = localDateOf(now, vnOffset);
    final start = today.addDays(-8);
    final journeys = app.read(journeyRepositoryProvider);
    final journey = await finish(journeys.create(soloDraft(start: start)));
    final source = File('${dir.path}/source.png')
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        ),
      );
    Future<CheckIn> add(int day, {int hour = 1}) async {
      final date = start.addDays(day - 1);
      return finish(
        app
            .read(checkInRepositoryProvider)
            .submit(
              CheckInDraft(
                journeyId: journey.id,
                capturedAt: DateTime.utc(date.year, date.month, date.day, hour),
                photoFile: source.path,
                thumbFile: source.path,
                metricValue: 72.35,
                caption: 'Private caption with 72.35 kg',
              ),
            ),
      );
    }

    final first = await add(1);
    final duplicate = await add(1, hour: 2);
    final second = await add(3);
    final later = await add(8);
    await finish(journeys.updateMyMembership(journey.id, blurMedia: true));

    Finder key(String value) => find.byKey(ValueKey(value));
    Future<void> tap(Finder target) async {
      await waitFor(() => target.evaluate().isNotEmpty, target.toString());
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    Future<void> openJourney() async {
      await tap(key('dock-journeys'));
      expect(app.read(routerProvider).state.uri.path, AppRoutes.journeys);
      await waitFor(() => key('journeys-list').evaluate().isNotEmpty);
      final row = key('journey-card-${journey.id}');
      await waitFor(
        () => key('hub-state-content').evaluate().isNotEmpty,
        'Hub list: ${app.read(journeysListProvider)}',
      );
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find
            .descendant(
              of: key('journeys-list'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tap(key('journey-card-${journey.id}'));
      await waitFor(() => key('journey-timeline').evaluate().isNotEmpty);
      expect(
        app.read(routerProvider).state.uri.path,
        AppRoutes.journey(journey.id),
      );
    }

    await openJourney();
    final invitation = key('first-week-invitation');
    expect(invitation, findsNothing);
    final third = await add(7);
    await tap(invitation);
    final sheet = key('first-week-preview');
    final save = key('first-week-save');
    await waitFor(() => save.evaluate().isNotEmpty);
    for (final photo in [first, second, third]) {
      expect(key('recap-photo-${photo.id}'), findsOneWidget);
    }
    for (final photo in [duplicate, later]) {
      expect(key('recap-photo-${photo.id}'), findsNothing);
    }
    expect(
      find.descendant(of: sheet, matching: find.byType(ImageFiltered)),
      findsNWidgets(3),
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('72.35')),
      findsNothing,
    );
    expect(saved.existsSync(), isFalse);
    await tap(save);
    await waitFor(() => find.text('Đã lưu thẻ.').evaluate().isNotEmpty);
    // Check the PNG signature and IHDR dimensions of the actual saved file.
    final bytes = saved.readAsBytesSync();
    expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final header = ByteData.sublistView(bytes);
    expect((header.getUint32(16), header.getUint32(20)), (1080, 1350));
    expect(sharer.shared, isEmpty);
    await tap(find.text('Đóng').last);
    await tap(key('first-week-skip'));
    expect(invitation, findsNothing);
    final prefs = app.read(sharedPreferencesProvider);
    final prefKey = firstWeekSkipKey(journey.ownerId, journey.id);
    expect(prefs.getBool(prefKey), isTrue);
    expect(isPerJourneyAccountPrefKey(prefKey), isTrue);
    expect(prefs.get(firstWeekSkipKey('other-account', journey.id)), isNull);
    expect(
      prefs.get(firstWeekSkipKey(journey.ownerId, 'other-journey')),
      isNull,
    );
    final stored = {for (final k in prefs.keys) k: prefs.get(k)!};
    await tester.pumpWidget(const SizedBox());
    app.dispose();
    app = await pumpOurneyApp(
      tester,
      overrides: overrides,
      initialPrefs: stored,
    );
    await openJourney();
    expect(invitation, findsNothing);
    await tap(key('journey-more'));
    await tap(key('journey-action-firstWeek'));
    await waitFor(() => save.evaluate().isNotEmpty);
    // Hiding the only eligible day-seven photo revokes the open preview.
    app.read(hiddenCheckInIdsProvider.notifier).hide(third.id);
    await waitFor(() => save.evaluate().isEmpty);
    expect(
      find.descendant(of: sheet, matching: find.byType(RawImage)),
      findsNothing,
    );
    await tap(find.text('Đóng').last);
    await tap(key('journey-more'));
    expect(key('journey-action-firstWeek'), findsNothing);
    expect(sharer.shared, isEmpty);
    await tester.pumpWidget(const SizedBox());
    app.dispose();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await tester.pump(const Duration(milliseconds: 50));
  });
}
