import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ourney/app/account_reset.dart' show accountSessionResetProvider;
import 'package:ourney/app/config.dart';
import 'package:ourney/app/gallery_recovery.dart';
import 'package:ourney/app/providers.dart';
import 'package:ourney/app/router.dart';
import 'package:ourney/features/checkin/checkin_screen.dart';
import 'package:ourney/features/import/data/import_draft.dart';
import 'package:ourney/features/import/data/import_job.dart';
import 'package:ourney/features/import/data/import_photo_picker.dart';
import 'package:ourney/features/import/data/import_types.dart';
import 'package:ourney/features/import/ui/import_parts.dart';
import 'package:ourney/ui/ui.dart' show UiButton;
import 'package:ourney_core/ourney_core.dart';

import '../../app/test_helpers.dart' show FakeAuthRepository;
import '../sharing/sharing_fakes.dart';
import 'import_fakes.dart';

const _second = Duration(seconds: 1);

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _tap(WidgetTester t, String k) async {
  await t.ensureVisible(_key(k));
  await t.pump();
  await t.tap(_key(k));
  await t.pumpAndSettle();
}

/// Check-ins that fail for the given capture instants (and record what
/// landed, by the id the import job gave each photo).
class FlakyCheckIns extends SubmittingCheckInRepository {
  /// Blocks the [gateAt]th attempt until [gate] completes.
  Completer<void>? gate;
  int gateAt = -1;
  final Set<DateTime> failAt = {};
  final Map<String, CheckInDraft> landed = {};
  int attempts = 0;

  @override
  Future<CheckIn> submit(CheckInDraft draft) async {
    attempts++;
    if (attempts == gateAt) await gate!.future;
    if (failAt.any((t) => draft.capturedAt.difference(t).abs() < _second)) {
      throw const OurneyException(OurneyErrorCode.offline);
    }
    landed.putIfAbsent(draft.id!, () => draft);
    return super.submit(draft);
  }
}

List<ImportPhoto> threePhotos() => [
  fakePhoto('b.jpg', taken: DateTime(2024, 2, 6, 9), size: 2),
  fakePhoto('a.jpg', taken: DateTime(2024, 2, 3, 9), size: 1),
  fakePhoto('c.jpg', taken: DateTime(2024, 2, 3, 15), size: 3),
];

bool _off(WidgetTester t, String k) =>
    t.widget<UiButton>(_key(k)).onPressed == null;

Future<void> _toDetails(WidgetTester t) async {
  await _tap(t, 'import-next');
  await _tap(t, 'import-to-details');
}

Future<void> _pr4Frames(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pr4Tap(WidgetTester tester, String key) async {
  final target = _key(key);
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await _pr4Frames(tester);
}

Future<void> _scrollTimelineTo(
  WidgetTester tester,
  String key,
  double scrollStep,
) async {
  await tester.scrollUntilVisible(
    _key(key),
    scrollStep,
    scrollable: find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    ),
    maxScrolls: 12,
  );
  await _pr4Frames(tester);
}

class _AppendPicker extends FakeImportPicker {
  _AppendPicker(super.photos);
  final append = Completer<List<XFile>>();
  @override
  Future<List<XFile>> pickFiles({required int limit}) =>
      picks == 0 ? super.pickFiles(limit: limit) : append.future;
}

class _DescribingPicker extends FakeImportPicker {
  _DescribingPicker(super.photos);

  final finishReading = Completer<void>();

  @override
  Future<List<ImportPhoto>> describePhotos(
    List<XFile> files, {
    void Function(int done, int total)? onProgress,
  }) async {
    onProgress?.call(0, photos.length);
    await finishReading.future;
    return photos;
  }
}

void main() {
  testWidgets('Undo after repicking the removed image submits it only once', (
    tester,
  ) async {
    final first = fakePhoto(
      'a.jpg',
      taken: DateTime(2024, 2, 3),
      fingerprint: 'A',
    );
    final second = fakePhoto(
      'b.jpg',
      taken: DateTime(2024, 2, 4),
      fingerprint: 'B',
    );
    final picker = FakeImportPicker([first, second]);
    final checkIns = SubmittingCheckInRepository();
    await pumpSharing(
      tester,
      location: '/import',
      picker: picker,
      checkIns: checkIns,
    );
    await _tap(tester, 'import-next');
    await _tap(tester, 'import-select-mode');
    await tester.tap(_key('import-row-0'));
    await tester.tap(_key('import-row-1'));
    await tester.pumpAndSettle();
    await _tap(tester, 'import-bulk-remove');
    picker.photos = [second];
    await _tap(tester, 'import-pick');
    await _tap(tester, 'ui-toast-action');
    final photos = tester
        .widgetList<ImportTimelineTile>(find.byType(ImportTimelineTile))
        .map((row) => row.photo)
        .toList();
    expect(
      photos.map((p) => p.dedupeKey),
      unorderedEquals([first.dedupeKey, second.dedupeKey]),
    );
    expect(photos.map((p) => p.order).toSet(), hasLength(2));
    await _tap(tester, 'import-to-details');
    await tester.enterText(_key('import-title'), 'Trip');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(
      checkIns.submitted.map((p) => p.id),
      unorderedEquals(photos.map((p) => p.id)),
    );
  });
  testWidgets(
    'opening import first restores a check-in only to its original account and journey',
    (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = '/import';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final picker = FakeImportPicker([]);
      final h = await pumpSharing(
        tester,
        location: null,
        picker: picker,
        journeys: FakeJourneyRepository(
          journeys: [
            testJourney(id: 'a'),
            testJourney(id: 'b'),
          ],
        ),
        initialPrefs: {
          ActiveJourneyId.prefsKey: 'b',
          GalleryRecovery.prefsKey:
              '{"owner":"u1","flow":"checkin","journey":"a"}',
        },
        extraOverrides: [
          lostGalleryFilesProvider.overrideWithValue(
            () async => [XFile('private.jpg')],
          ),
        ],
      );
      await tester.pumpAndSettle();
      final photo = tester
          .widget<CheckinScreen>(find.byType(CheckinScreen))
          .photo!;
      expect(
        (photo.journeyId, photo.path, photo.libraryOwner),
        ('a', 'private.jpg', 'u1'),
      );
      expect(picker.picks, 0);
      (h.container.read(authRepositoryProvider) as FakeAuthRepository).emit(
        'u2',
      );
      await tester.pumpAndSettle();
      for (final editor in tester.widgetList<CheckinScreen>(
        find.byType(CheckinScreen),
      )) {
        expect(editor.photo, isNull);
      }
      await h.go(tester, '/import');
      expect(picker.picks, 1);
      expect(_key('import-photo-0'), findsNothing);
    },
  );

  testWidgets(
    'restored replacement previews only its original row and clears on sign-out',
    (tester) async {
      final store = InMemoryImportJobStore();
      for (final id in ['older', 'target']) {
        await _seedJob(store, id, phase: ImportPhase.done);
        await store.updatePhoto(
          id,
          '$id-ph0',
          state: ImportPhotoState.failed,
          failure: ImportFailure.unreadable,
        );
      }
      final checkIns = FlakyCheckIns();
      final picker = FakeImportPicker([]);
      final h = await pumpSharing(
        tester,
        location: null,
        importStore: store,
        picker: picker,
        checkIns: checkIns,
        initialPrefs: {
          GalleryRecovery.prefsKey: '{"flow":"importReplacement","owner":"u1","journey":"target","photo":"target-ph0"}',
        },
        extraOverrides: [
          lostGalleryFilesProvider.overrideWithValue(
            () async => [XFile('replacement.jpg')],
          ),
        ],
      );
      expect(h.location, '/import');
      expect(find.text('Preview replacement photo'), findsOneWidget);
      expect(checkIns.attempts, 0);
      expect(picker.picks, 0);
      await _tap(tester, 'import-replace-cancel');
      expect(_key('import-replace-target-ph0'), findsOneWidget);
      expect(_key('import-replace-older-ph0'), findsNothing);
      picker.photos = [fakePhoto('another.jpg')];
      await _tap(tester, 'import-replace-target-ph0');
      expect(_key('import-replace-confirm'), findsOneWidget);
      (h.container.read(authRepositoryProvider) as FakeAuthRepository).emit(
        null,
      );
      await tester.pumpAndSettle();
      expect(_key('import-replace-confirm'), findsNothing);
      expect(_key('import-replace-target-ph0'), findsNothing);
      expect(checkIns.attempts, 0);
    },
  );

  for (final (failure, alreadySaved) in [
    (ImportFailure.unreadable, true),
    (ImportFailure.badDate, true),
    (ImportFailure.unreadable, false),
    (ImportFailure.badDate, false),
  ]) {
    testWidgets(
      'owner reviews and can cancel legacy range repair for ${failure.wire} '
      'with ${alreadySaved ? 1 : 0} saved',
      (tester) async {
        const day = LocalDate(2024, 2, 4);
        const old = (first: day, last: day);
        final sharing = FakeSharingRepository()..importedRange = old;
        final store = InMemoryImportJobStore();
        final job = buildImportJob(
          id: 'legacy',
          ownerId: 'u1',
          title: 'Trip',
          type: importTypes.first,
          layout: 'memory',
          continues: false,
          timezone: testTz,
          now: testNow,
          photos: [
            for (var i = 0; i < 3; i++)
              DraftPhoto(
                id: 'p$i',
                path: 'original$i',
                dedupeKey: 'key$i',
                order: i,
                date: day.addDays((i - 1) * 2),
              )..caption = 'Photo caption $i',
          ],
        );
        await store.create(job);
        await store.setPhase(job.id, ImportPhase.done);
        await store.updatePhoto(
          job.id,
          'p0',
          state: ImportPhotoState.failed,
          failure: failure,
          photoFile: failure == ImportFailure.badDate ? 'prepared' : null,
          thumbFile: failure == ImportFailure.badDate ? 'thumb' : null,
        );
        await store.updatePhoto(
          job.id,
          'p1',
          state: alreadySaved
              ? ImportPhotoState.saved
              : ImportPhotoState.failed,
          failure: alreadySaved ? null : ImportFailure.offline,
        );
        await store.updatePhoto(
          job.id,
          'p2',
          state: ImportPhotoState.failed,
          failure: ImportFailure.offline,
        );
        final picker = FakeImportPicker([
          fakePhoto('replacement.jpg', taken: DateTime(2000)),
        ]);
        final checkIns = FlakyCheckIns();
        await pumpSharing(
          tester,
          location: '/import',
          importStore: store,
          sharing: sharing,
          picker: picker,
          checkIns: checkIns,
        );
        Future<void> review() async {
          if (failure == ImportFailure.unreadable) {
            await _tap(tester, 'import-replace-p0');
            await _tap(tester, 'import-replace-confirm');
          } else {
            expect(_key('import-review-date-p0'), findsOneWidget);
            await _tap(tester, 'import-review-date-p0');
          }
          expect(
            find.textContaining(
              'Current album dates: Feb 4, 2024 – Feb 4, 2024',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('Proposed dates: Feb 2, 2024 – Feb 4, 2024'),
            findsOneWidget,
          );
        }

        await review();
        await _tap(tester, 'import-expand-cancel');
        expect(sharing.importedRange, old);
        expect(checkIns.attempts, 0);
        expect((await store.get(job.id))!.photos.first.failure, failure);
        await review();
        await _tap(tester, 'import-expand-confirm');
        expect(sharing.importedRange, (first: day.addDays(-2), last: day));
        expect(sharing.calls.where((c) => c.startsWith('expand:')), [
          'expand:legacy',
        ]);
        expect(checkIns.landed.keys, ['p0']);
        expect(checkIns.landed['p0']!.caption, 'Photo caption 0');
        final repaired = (await store.get(job.id))!;
        expect(repaired.saved, alreadySaved ? 2 : 1);
        expect(repaired.photos.last.failure, ImportFailure.offline);
        expect(
          picker.replacementPicks,
          failure == ImportFailure.unreadable ? 2 : 0,
        );
      },
    );
  }

  for (final result in ['append', 'cancel', 'error']) {
    final cancel = result != 'append';
    testWidgets('cold append restores edited album ($result)', (tester) async {
      final picker = _AppendPicker(threePhotos().take(2).toList());
      final h = await pumpSharing(tester, location: '/import', picker: picker);
      await _tap(tester, 'import-next');
      await _tap(tester, 'import-row-0');
      await tester.enterText(_key('import-caption-field'), 'First caption');
      await _tap(tester, 'import-caption-done');
      await _tap(tester, 'import-calendar-0');
      await tester.drag(
        find.byWidgetPredicate((w) => '${w.key}'.contains('import-date-day')),
        const Offset(0, -48),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'import-date-confirm');
      await _tap(tester, 'import-row-1');
      await tester.enterText(_key('import-caption-field'), 'Second caption');
      await _tap(tester, 'import-caption-done');
      await _tap(tester, 'import-calendar-1');
      await tester.drag(
        find.byWidgetPredicate((w) => '${w.key}'.contains('import-date-day')),
        const Offset(0, -48),
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'import-date-confirm');
      await _tap(tester, 'import-back');
      final second = tester
          .widget<ImportPhotoTile>(_key('import-photo-1'))
          .photo;
      final before = tester
          .widget<ImportPhotoTile>(_key('import-photo-0'))
          .photo;
      await _pr4Tap(tester, 'import-pick');
      final prefs = h.container.read(sharedPreferencesProvider);
      final snapshot = {for (final k in prefs.keys) k: prefs.get(k)!};
      await tester.pumpWidget(const SizedBox.shrink());
      final third = fakePhoto('third.jpg', taken: DateTime(2024, 2, 9));
      final next = await pumpSharing(
        tester,
        location: null,
        picker: FakeImportPicker([third]),
        initialPrefs: snapshot,
        extraOverrides: [
          lostGalleryFilesProvider.overrideWithValue(() async {
            if (result == 'error') throw StateError('picker unavailable');
            return cancel ? [] : [XFile(third.path), XFile(third.path)];
          }),
        ],
      );
      expect(next.location, '/import');
      final photos = tester
          .widgetList<ImportPhotoTile>(find.byType(ImportPhotoTile))
          .map((w) => w.photo)
          .toList();
      expect(photos.map((p) => p.path), [
        'b.jpg',
        'a.jpg',
        if (!cancel) 'third.jpg',
      ]);
      expect(photos.first.id, before.id);
      expect(photos.first.dateState, before.dateState);
      expect(photos.first.caption, 'First caption');
      expect(photos[1].dateState, second.dateState);
      expect(photos[1].caption, 'Second caption');
      expect(
        find.text(cancel ? '2 of 2 selected' : '3 of 3 selected'),
        findsOneWidget,
      );
      picker.append.complete([]);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('cold start routes recovered multi-select to import only once', (
    tester,
  ) async {
    final picker = FakeImportPicker([fakePhoto('fresh.jpg')]);
    var reads = 0;
    final h = await pumpSharing(
      tester,
      location: null,
      initialPrefs: {
        GalleryRecovery.prefsKey: '{"owner":"u1","flow":"importAlbum"}',
      },
      picker: picker,
      extraOverrides: [
        lostGalleryFilesProvider.overrideWithValue(() async {
          reads++;
          return [XFile('recovered-a.jpg'), XFile('recovered-b.jpg')];
        }),
      ],
    );
    expect(find.text('2 of 2 selected'), findsOneWidget);
    expect(picker.picks, 0);
    expect(reads, 1);
    expect(h.location, '/import');
    expect(
      h.container
          .read(sharedPreferencesProvider)
          .containsKey(GalleryRecovery.prefsKey),
      isFalse,
    );
    await h.go(tester, '/journeys');
    await h.go(tester, '/import');
    expect(find.text('1 of 1 selected'), findsOneWidget);
    expect(picker.picks, 1);
    expect(reads, 1);
  });

  testWidgets('shows date reading progress and keeps a screenshot selected', (
    tester,
  ) async {
    final picker = _DescribingPicker([
      fakePhoto('map.png', likelyScreenshot: true),
      fakePhoto('walk.jpg', taken: DateTime(2024, 2, 3)),
    ]);
    final h = await pumpSharing(
      tester,
      location: '/journeys',
      picker: picker,
      size: const Size(360, 800),
      textScale: 1.35,
    );
    h.container.read(routerProvider).go('/import');
    await _pr4Frames(tester);

    expect(find.text('Reading photo dates… 0/2'), findsOneWidget);
    expect(
      h.container
          .read(sharedPreferencesProvider)
          .containsKey(GalleryRecovery.prefsKey),
      isFalse,
      reason: 'Native selection finished before the slower metadata reads',
    );
    expect(tester.widget<UiButton>(_key('import-pick')).loading, isTrue);
    expect(_off(tester, 'import-next'), isTrue);
    picker.finishReading.complete();
    await _pr4Frames(tester);

    expect(find.text('Reading photo dates… 0/2'), findsNothing);
    expect(find.text('2 of 2 selected'), findsOneWidget);
    expect(_key('import-screenshot-chip'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));

  for (final brightness in Brightness.values) {
    testWidgets('uncertain notice reviews and dismisses dates ($brightness)', (
      tester,
    ) async {
      await pumpSharing(
        tester,
        location: '/import',
        picker: FakeImportPicker([
          fakePhoto('walk.jpg', taken: DateTime(2024, 2, 3)),
          fakePhoto('rail.jpg', name: 'IMG-20240204-WA0001.jpg'),
          fakePhoto('hotel.jpg', modified: DateTime(2024, 2, 5)),
        ]),
        size: const Size(360, 1000),
        textScale: 1.35,
        brightness: brightness,
      );
      await _pr4Tap(tester, 'import-next');
      expect(find.text('2 photos may have the wrong date'), findsOneWidget);
      expect(
        find.text(
          'Photos sent through chat apps often lose their date. '
          'These dates come from the file name or the day the photo was saved.',
        ),
        findsOneWidget,
      );
      expect(_off(tester, 'import-to-details'), isFalse);
      await _pr4Tap(tester, 'import-uncertain-review');
      expect(find.text('Set date · 2'), findsOneWidget);
      await _scrollTimelineTo(tester, 'import-row-0', 220);
      expect(
        tester.widget<ImportTimelineTile>(_key('import-row-0')).selected,
        isFalse,
      );
      await _scrollTimelineTo(tester, 'import-row-1', 220);
      expect(
        tester.widget<ImportTimelineTile>(_key('import-row-1')).selected,
        isTrue,
      );
      expect(find.text('Date from file name').hitTestable(), findsOneWidget);
      await _scrollTimelineTo(tester, 'import-row-2', 220);
      expect(
        tester.widget<ImportTimelineTile>(_key('import-row-2')).selected,
        isTrue,
      );
      expect(find.text('File date').hitTestable(), findsOneWidget);

      await _scrollTimelineTo(tester, 'import-select-mode', -260);
      await _pr4Tap(tester, 'import-select-mode');
      await _pr4Tap(tester, 'import-uncertain-ok');
      expect(_key('import-uncertain-notice'), findsNothing);
      await _pr4Tap(tester, 'import-back');
      await _pr4Tap(tester, 'import-next');
      expect(_key('import-uncertain-notice'), findsNothing);
      expect(tester.takeException(), isNull);
    }, timeout: const Timeout(Duration(seconds: 30)));
  }

  testWidgets('range hints reach the first and last uncertain photos', (
    tester,
  ) async {
    await pumpSharing(
      tester,
      location: '/import',
      size: const Size(360, 850),
      textScale: 1.35,
      picker: FakeImportPicker([
        for (var i = 0; i < 24; i++)
          fakePhoto('undated-$i.jpg', modified: DateTime(1970)),
        fakePhoto('first.jpg', modified: DateTime(2024, 2, 1)),
        for (var i = 0; i < 24; i++)
          fakePhoto('trip-$i.jpg', taken: DateTime(2024, 2, 4, 9, i), size: i),
        fakePhoto('last.jpg', name: 'IMG-20240301-WA0001.jpg'),
      ]),
    );
    await _pr4Tap(tester, 'import-next');
    expect(_key('import-row-24').hitTestable(), findsNothing);
    await _pr4Tap(tester, 'import-range-stretch-first');
    expect(_key('import-row-24').hitTestable(), findsOneWidget);
    expect(_key('import-row-49').hitTestable(), findsNothing);
    await _scrollTimelineTo(tester, 'import-range-stretch-last', -500);
    await _pr4Tap(tester, 'import-range-stretch-last');
    expect(_key('import-row-49').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('range at three times photo days has no stretch hint', (
    tester,
  ) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker([
        fakePhoto('first.jpg', modified: DateTime(2024, 2, 1)),
        fakePhoto('last.jpg', modified: DateTime(2024, 2, 6)),
      ]),
    );
    await _pr4Tap(tester, 'import-next');
    expect(_key('import-range-stretch-first'), findsNothing);
    expect(_key('import-range-stretch-last'), findsNothing);
    expect(_key('import-uncertain-notice'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('leaving out undated photos offers a single undo', (
    tester,
  ) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker([
        fakePhoto('dated.jpg', taken: DateTime(2024, 2, 3)),
        fakePhoto('undated-1.jpg', modified: DateTime(1970)),
        fakePhoto('undated-2.jpg', modified: DateTime(1970)),
      ]),
    );
    await _pr4Tap(tester, 'import-next');
    expect(_off(tester, 'import-to-details'), isTrue);
    await _pr4Tap(tester, 'import-undated-remove');
    expect(_key('import-undated'), findsNothing);
    expect(_off(tester, 'import-to-details'), isFalse);
    expect(find.text('Removed 2 photos.'), findsOneWidget);
    expect(_key('ui-toast-action'), findsOneWidget);
    await _pr4Tap(tester, 'ui-toast-action');
    expect(_key('import-row-1'), findsOneWidget);
    expect(_key('import-row-2'), findsOneWidget);
    expect(_off(tester, 'import-to-details'), isTrue);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'type follows account preference and manual layout stays selected',
    (tester) async {
      final sharing = FakeSharingRepository();
      final h = await pumpSharing(
        tester,
        location: '/journeys',
        picker: FakeImportPicker(threePhotos()),
        sharing: sharing,
        checkIns: FlakyCheckIns(),
      );
      final prefs = h.container.read(sharedPreferencesProvider);
      await prefs.setString('import.lastType.other-account', 'study');
      h.container.read(routerProvider).go('/import');
      await _pr4Frames(tester);
      await _pr4Tap(tester, 'import-next');
      await _pr4Tap(tester, 'import-to-details');

      bool selectedType(String id) =>
          tester.widget<ImportTypeButton>(_key('import-type-$id')).selected;
      bool selectedLayout(String id) =>
          tester.widget<ImportLayoutButton>(_key('import-layout-$id')).selected;

      expect(selectedType('trip'), isTrue);
      expect(selectedLayout('memory'), isTrue);
      await _pr4Tap(tester, 'import-type-weight');
      expect(selectedLayout('quiet'), isTrue);
      await _pr4Tap(tester, 'import-type-workout');
      expect(selectedLayout('flexer'), isTrue);
      await _pr4Tap(tester, 'import-layout-minimal');
      await _pr4Tap(tester, 'import-type-weight');
      expect(selectedLayout('minimal'), isTrue);
      expect(selectedLayout('quiet'), isFalse);

      await tester.enterText(_key('import-title'), 'Photo story');
      await _pr4Tap(tester, 'import-save');
      expect(prefs.getString('import.lastType.u1'), 'weight');
      expect(prefs.getString('import.lastType.other-account'), 'study');
      expect(sharing.importedDraft!.layout, PersonaSkinId.minimalistHabit);
      await _pr4Tap(tester, 'import-open');
      h.container.read(routerProvider).go('/import');
      await _pr4Frames(tester);
      await _pr4Tap(tester, 'import-next');
      await _pr4Tap(tester, 'import-to-details');
      expect(selectedType('weight'), isTrue);
      expect(selectedLayout('quiet'), isTrue);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('foreign manual layout falls back to the new type default', (
    tester,
  ) async {
    final sharing = FakeSharingRepository();
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker(threePhotos()),
      sharing: sharing,
      checkIns: FlakyCheckIns(),
    );
    await _pr4Tap(tester, 'import-next');
    await _pr4Tap(tester, 'import-to-details');
    await _pr4Tap(tester, 'import-type-workout');
    await _pr4Tap(tester, 'import-layout-flexer');
    await _pr4Tap(tester, 'import-type-weight');
    expect(_key('import-layout-flexer'), findsNothing);
    expect(
      tester.widget<ImportLayoutButton>(_key('import-layout-quiet')).selected,
      isTrue,
    );
    await tester.enterText(_key('import-title'), 'Photo story');
    await _pr4Tap(tester, 'import-save');
    expect(sharing.importedDraft!.layout, PersonaSkinId.quietTransformer);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('reopened job drops a layout its stored type cannot use', (
    tester,
  ) async {
    final store = InMemoryImportJobStore();
    await store.create(
      buildImportJob(
        id: 'old-layout',
        ownerId: 'u1',
        title: 'Photo story',
        type: importTypes.firstWhere((t) => t.id == 'weight'),
        layout: 'flexer',
        continues: false,
        timezone: testTz,
        now: testNow,
        photos: [
          DraftPhoto(
            id: 'p',
            path: 'p.jpg',
            dedupeKey: 'p',
            order: 0,
            date: const LocalDate(2024, 2, 3),
          ),
        ],
      ),
    );
    await store.setPhase('old-layout', ImportPhase.creating);
    await store.setCreateFailure('old-layout', ImportFailure.invalid);
    await store.setPaused('old-layout', paused: true);
    await pumpSharing(tester, location: '/import', importStore: store);
    await _pr4Tap(tester, 'import-edit-details');
    expect(_key('import-layout-flexer'), findsNothing);
    expect(
      tester.widget<ImportLayoutButton>(_key('import-layout-quiet')).selected,
      isTrue,
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('done write action opens Day 1 with the caption editor request', (
    tester,
  ) async {
    Future<void> step(String action) async {
      await tester.pump();
      await tester.ensureVisible(_key(action));
      await tester.tap(_key(action));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    final sharing = FakeSharingRepository();
    final h = await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: FlakyCheckIns(),
      picker: FakeImportPicker(threePhotos()),
    );
    await step('import-next');
    await step('import-to-details');
    await tester.enterText(_key('import-title'), 'Hoi An');
    await step('import-save');
    expect(_key('import-done-write'), findsOneWidget);
    expect(find.text('Add a few words to the journey'), findsOneWidget);
    await step('import-done-write');
    expect(
      h.location,
      '/journey/${sharing.importedDraft!.id}/day/2024-02-03?caption=edit',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'caption row opens sheet, date control stays separate, discard warns',
    (tester) async {
      await pumpSharing(
        tester,
        location: '/import',
        picker: FakeImportPicker(threePhotos()),
      );
      await _tap(tester, 'import-next');
      await _tap(tester, 'import-row-1');
      expect(_key('import-caption-sheet'), findsOneWidget);
      expect(_key('import-date-confirm'), findsNothing);
      await tester.enterText(_key('import-caption-field'), 'Một ngày ở Hội An');
      await _tap(tester, 'import-caption-done');
      expect(find.text('Một ngày ở Hội An'), findsOneWidget);
      await _tap(tester, 'import-calendar-1');
      expect(_key('import-date-confirm'), findsOneWidget);
      await _tap(tester, 'import-date-cancel');
      await _tap(tester, 'import-back');
      await _tap(tester, 'import-back');
      expect(
        find.textContaining('Captions you wrote will be lost too.'),
        findsOneWidget,
      );
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('caption entered on timeline reaches the saved check-in', (
    tester,
  ) async {
    final checkIns = FlakyCheckIns();
    await pumpSharing(
      tester,
      location: '/import',
      checkIns: checkIns,
      picker: FakeImportPicker(threePhotos()),
    );
    await _tap(tester, 'import-next');
    await _tap(tester, 'import-row-1');
    await tester.enterText(
      _key('import-caption-field'),
      '  Hội An ngày ấy 😀  ',
    );
    await _tap(tester, 'import-caption-done');
    await _tap(tester, 'import-to-details');
    await tester.enterText(_key('import-title'), 'Hội An');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(
      checkIns.landed.values.where((d) => d.caption != null).single.caption,
      'Hội An ngày ấy 😀',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('opens the picker at once, then timeline, details, save', (
    tester,
  ) async {
    final sharing = FakeSharingRepository();
    final checkIns = FlakyCheckIns();
    final picker = FakeImportPicker(threePhotos());
    final h = await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: checkIns,
      picker: picker,
    );
    expect(picker.picks, 1);
    expect(_key('import-photo-0'), findsOneWidget);
    expect(find.text('3 of 3 selected'), findsOneWidget);

    await _tap(tester, 'import-next');
    // The range follows the EXIF dates: 3 - 6 Feb 2024, two photos on day 1.
    expect(find.textContaining('Feb 3, 2024'), findsWidgets);
    expect(_key('import-range'), findsOneWidget);
    expect(_key('import-gap-2'), findsOneWidget);
    await _tap(tester, 'import-to-details');

    await tester.enterText(_key('import-title'), 'Hoi An');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-type-weight');
    expect(_key('import-layout-quiet'), findsOneWidget);
    await _tap(tester, 'import-layout-quiet');
    await _tap(tester, 'import-continue');
    await _tap(tester, 'import-save');

    final draft = sharing.importedDraft!;
    expect(draft.title, 'Hoi An');
    expect(draft.firstDate, const LocalDate(2024, 2, 3));
    expect(draft.lastDate, const LocalDate(2024, 2, 6));
    expect(draft.templateId, TemplateId.weightLoss);
    expect(draft.layout, PersonaSkinId.quietTransformer);
    expect(draft.continues, isTrue);
    expect(draft.timezone, testTz);
    // The check-in ids are the job's photo ids, in timeline order, with the
    // EXIF times of day (09:00 and 15:00 on the 3rd, local).
    expect(checkIns.landed, hasLength(3));
    final ordered = checkIns.submitted.map((d) => d.capturedAt).toList();
    // (a position offset of a few milliseconds keeps same-day order stable)
    for (final (i, want) in [
      DateTime.utc(2024, 2, 3, 2),
      DateTime.utc(2024, 2, 3, 8),
      DateTime.utc(2024, 2, 6, 2),
    ].indexed) {
      expect(ordered[i].difference(want).abs() < _second, isTrue);
    }
    expect(ordered[0].isBefore(ordered[1]), isTrue);
    expect(checkIns.submitted.every((d) => d.fromLibrary), isTrue);
    expect(_key('import-open'), findsOneWidget);
    expect(find.text('3/3 photos saved'), findsOneWidget);
    await _tap(tester, 'import-open');
    expect(h.location, '/journey/${sharing.importedDraft!.id}');
  });

  testWidgets('select all and none, and the broken-image state', (
    tester,
  ) async {
    // Earlier tests used the same fake paths: start with a cold image cache.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker(threePhotos()),
    );
    // The fake paths are not files: a broken-image state, not fake art.
    // The file read is real IO: wait for it (longer when the suite is busy).
    for (
      var i = 0;
      i < 60 && _key('import-thumb-broken').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_key('import-thumb-broken'), findsWidgets);
    await _tap(tester, 'import-select-none');
    expect(find.text('0 of 3 selected'), findsOneWidget);
    expect(_off(tester, 'import-next'), isTrue);
    await _tap(tester, 'import-select-all');
    expect(find.text('3 of 3 selected'), findsOneWidget);
    await _tap(tester, 'import-photo-1');
    expect(find.text('2 of 3 selected'), findsOneWidget);
  });

  testWidgets('duplicates are skipped and the count is told', (tester) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker([
        fakePhoto('a.jpg', taken: DateTime(2024, 2, 3, 9), size: 1),
        fakePhoto('a-copy.jpg', taken: DateTime(2024, 2, 3, 9), size: 1),
      ]),
    );
    expect(find.text('1 of 1 selected'), findsOneWidget);
    expect(find.text('1 duplicate photo was skipped'), findsOneWidget);
  });

  testWidgets('an undated photo blocks Next until it gets a date', (
    tester,
  ) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker([
        fakePhoto('a.jpg', taken: DateTime(2026, 10, 10, 9), size: 1),
        // No EXIF and a zeroed file time: nothing dates it.
        fakePhoto('x.jpg', modified: DateTime(1970), size: 2),
      ]),
    );
    await _tap(tester, 'import-next');
    expect(_key('import-undated'), findsOneWidget);
    expect(_off(tester, 'import-to-details'), isTrue);
    expect(find.text('Set a date for all'), findsOneWidget);
    // Date it (the picker starts on today); Next opens up.
    await tester.tap(_key('import-row-1'));
    await tester.pumpAndSettle();
    await tester.tap(_key('import-date-confirm'));
    await tester.pumpAndSettle();
    expect(_key('import-undated'), findsNothing);
    expect(_off(tester, 'import-to-details'), isFalse);
  });

  testWidgets('confirming the displayed photo date keeps its capture instant', (
    tester,
  ) async {
    final checkIns = SubmittingCheckInRepository();
    await pumpSharing(
      tester,
      location: '/import',
      timezone: Future.value('Asia/Ho_Chi_Minh'),
      checkIns: checkIns,
      picker: FakeImportPicker([
        fakePhoto(
          'morning.jpg',
          taken: DateTime(2024, 2, 3, 9, 21),
          offsetMinutes: 420,
        ),
      ]),
    );
    await _tap(tester, 'import-next');
    final original = tester
        .widget<ImportTimelineTile>(_key('import-row-0'))
        .photo
        .dateState;
    await _tap(tester, 'import-calendar-0');
    await _tap(tester, 'import-date-confirm');
    final confirmed = tester
        .widget<ImportTimelineTile>(_key('import-row-0'))
        .photo
        .dateState;
    await _tap(tester, 'import-to-details');
    await tester.enterText(_key('import-title'), 'Morning walk');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(
      checkIns.submitted.single.capturedAt,
      DateTime.utc(2024, 2, 3, 2, 21),
    );
    expect(confirmed, original);
  });

  testWidgets('one photo date can be edited, many can be set at once', (
    tester,
  ) async {
    final sharing = FakeSharingRepository();
    await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: FlakyCheckIns(),
      picker: FakeImportPicker(threePhotos()),
    );
    await _tap(tester, 'import-next');
    // Edit a.jpg (order 1): the picker opens on its date; OK keeps it.
    await tester.tap(_key('import-calendar-1'));
    await tester.pumpAndSettle();
    expect(_key('import-date-confirm'), findsOneWidget);
    // The wheels move the date: one step up on the day wheel is the 4th.
    await tester.drag(
      find.byWidgetPredicate((w) => '${w.key}'.contains('import-date-day')),
      const Offset(0, -48),
    );
    await tester.pumpAndSettle();
    await tester.tap(_key('import-date-confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Feb 4, 2024'), findsWidgets);

    // Cancel leaves the date alone.
    await tester.tap(_key('import-calendar-1'));
    await tester.pumpAndSettle();
    await tester.tap(_key('import-date-cancel'));
    await tester.pumpAndSettle();
    expect(_key('import-date-confirm'), findsNothing);
    expect(find.textContaining('Feb 4, 2024'), findsWidgets);
    expect(find.textContaining('Date taken'), findsWidgets);
    expect(find.textContaining('Set by you'), findsWidgets);

    // Bulk: select b.jpg and c.jpg, set one date for both.
    await _tap(tester, 'import-select-mode');
    await tester.tap(_key('import-row-0'));
    await tester.tap(_key('import-row-2'));
    await tester.pumpAndSettle();
    expect(find.text('Set date · 2'), findsOneWidget);
    await _tap(tester, 'import-bulk-date');
    await _tap(tester, 'import-choose-bulk-date');
    await _tap(tester, 'import-date-confirm');
    await tester.tap(_key('import-apply-bulk-date'));
    await tester.pumpAndSettle();
    // b and c now share the sheet's default (their own first date).
    expect(find.textContaining('Set by you'), findsNWidgets(2));
    await _tap(tester, 'import-to-details');
    await tester.enterText(_key('import-title'), 'Trip');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(sharing.importedDraft!.firstDate, const LocalDate(2024, 2, 4));
  });

  testWidgets(
    'shift across New Year preserves times and undo restores metadata',
    (tester) async {
      await pumpSharing(
        tester,
        location: '/import',
        size: const Size(460, 1300),
        picker: FakeImportPicker([
          fakePhoto(
            'first.jpg',
            taken: DateTime(2024, 12, 31, 9, 21),
            offsetMinutes: 420,
          ),
          fakePhoto('second.jpg', name: 'IMG-20250102-WA0001.jpg'),
        ]),
      );
      await _tap(tester, 'import-next');
      DraftPhoto photo(int i) =>
          tester.widget<ImportTimelineTile>(_key('import-row-$i')).photo;
      final original = [photo(0).dateState, photo(1).dateState];
      Future<void> selectBoth() async {
        await _tap(tester, 'import-select-mode');
        await _tap(tester, 'import-row-0');
        await _tap(tester, 'import-row-1');
        await _tap(tester, 'import-bulk-date');
      }

      await selectBoth();
      await _tap(tester, 'import-shift-mode');
      expect(find.text('Dec 31, 2024 → Jan 1, 2025'), findsOneWidget);
      await tester.enterText(_key('import-shift-days'), '99999');
      await tester.pumpAndSettle();
      expect(_off(tester, 'import-apply-bulk-date'), isTrue);
      await tester.enterText(_key('import-shift-days'), '-1');
      await tester.pumpAndSettle();
      expect(find.text('Dec 31, 2024 → Dec 30, 2024'), findsOneWidget);
      await _tap(tester, 'import-cancel-bulk-date');
      expect(photo(0).dateState, original[0]);
      await _tap(tester, 'import-bulk-date');
      await _tap(tester, 'import-shift-mode');
      await _tap(tester, 'import-apply-bulk-date');
      expect(photo(0).date, const LocalDate(2025, 1, 1));
      expect(photo(1).date, const LocalDate(2025, 1, 3));
      expect(photo(0).secondsOfDay, original[0].seconds);
      expect(photo(0).offsetMinutes, 420);
      await _tap(tester, 'import-calendar-0');
      await _tap(tester, 'import-date-confirm');
      await _tap(tester, 'import-undo-dates');
      expect([photo(0).dateState, photo(1).dateState], original);
      await selectBoth();
      await _tap(tester, 'import-apply-bulk-date');
      expect(photo(0).date, photo(1).date);
      expect(photo(0).dateState, original[0]);
      await _tap(tester, 'import-undo-dates');
      expect([photo(0).dateState, photo(1).dateState], original);
    },
  );

  testWidgets(
    'an undated selection identifies the missing photo before a shift',
    (tester) async {
      await pumpSharing(
        tester,
        location: '/import',
        size: const Size(460, 1300),
        picker: FakeImportPicker([
          fakePhoto('before.jpg', taken: DateTime(2025, 2, 28)),
          fakePhoto('missing.jpg', modified: DateTime(1970)),
          fakePhoto('other.jpg', modified: DateTime(1970)),
        ]),
      );
      await _tap(tester, 'import-next');
      final missing = find.descendant(
        of: _key('import-row-1'),
        matching: find.textContaining('missing.jpg'),
      );
      expect(missing, findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('missing[.]jpg')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('other[.]jpg')), findsOneWidget);
      await _tap(tester, 'import-select-mode');
      await _tap(tester, 'import-row-0');
      await _tap(tester, 'import-row-1');
      await _tap(tester, 'import-bulk-date');
      await _tap(tester, 'import-shift-mode');
      expect(find.text('Set a date for missing.jpg first.'), findsOneWidget);
      expect(_off(tester, 'import-apply-bulk-date'), isTrue);
      await _tap(tester, 'import-assign-mode');
      await _tap(tester, 'import-apply-bulk-date');
      DraftPhoto photo(int i) =>
          tester.widget<ImportTimelineTile>(_key('import-row-$i')).photo;
      expect(photo(1).date, const LocalDate(2025, 2, 28));
      expect(photo(2).date, isNull);
      await _tap(tester, 'import-undo-dates');
      expect(_key('import-undated'), findsOneWidget);
    },
  );

  testWidgets('a photo can be removed from the timeline and undone (UX-22)', (
    tester,
  ) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker(threePhotos()),
    );
    await _tap(tester, 'import-next');
    await _tap(tester, 'import-remove-0');
    expect(_key('import-row-0'), findsNothing);
    expect(find.text('Day 1 · Feb 3, 2024 · 2 photos'), findsOneWidget);
    expect(find.text('Removed 1 photo.'), findsOneWidget);
    await tester.tap(_key('ui-toast-action'));
    await tester.pumpAndSettle();
    expect(_key('import-row-0'), findsOneWidget);

    // Removing the last photo kicks back to Step 1; Undo restores both the
    // photo and Step 2 (_Stage.timeline).
    await _tap(tester, 'import-select-mode');
    await tester.tap(_key('import-row-0'));
    await tester.tap(_key('import-row-1'));
    await tester.tap(_key('import-row-2'));
    await tester.pumpAndSettle();
    await _tap(tester, 'import-bulk-remove');
    expect(_key('import-empty'), findsOneWidget);
    await tester.tap(_key('ui-toast-action'));
    await tester.pumpAndSettle();
    expect(_key('import-to-details'), findsOneWidget);
    expect(_key('import-row-0'), findsOneWidget);
  });

  testWidgets('back goes one step; leaving with photos asks first', (
    tester,
  ) async {
    final h = await pumpSharing(
      tester,
      location: '/journeys',
      picker: FakeImportPicker(threePhotos()),
    );
    unawaited(h.container.read(routerProvider).push('/import'));
    await tester.pumpAndSettle();
    await _toDetails(tester);
    expect(_key('import-title'), findsOneWidget);
    await _tap(tester, 'import-back');
    expect(_key('import-to-details'), findsOneWidget);
    await _tap(tester, 'import-back');
    expect(_key('import-next'), findsOneWidget);
    expect(find.text('Leave without saving?'), findsNothing);

    await _tap(tester, 'import-back');
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Keep going'));
    await tester.pumpAndSettle();
    expect(_key('import-next'), findsOneWidget);
    await _tap(tester, 'import-back');
    await _tap(tester, 'import-discard-confirm');
    expect(_key('import-next'), findsNothing);
    expect(h.location, '/journeys');
  });

  testWidgets('the system back gesture asks as well', (tester) async {
    final h = await pumpSharing(
      tester,
      location: '/journeys',
      picker: FakeImportPicker(threePhotos()),
    );
    unawaited(h.container.read(routerProvider).push('/import'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
  });

  testWidgets('the name is checked inline, with a counter and a cap', (
    tester,
  ) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker(threePhotos()),
    );
    await _toDetails(tester);
    // Save is off, and no error shows before the person touched the field.
    expect(_off(tester, 'import-save'), isTrue);
    expect(_key('import-title-error'), findsNothing);
    expect(find.text('0/$journeyTitleMax'), findsOneWidget);

    await tester.enterText(_key('import-title'), '  ');
    await tester.pumpAndSettle();
    expect(_key('import-title-error'), findsOneWidget);
    expect(_off(tester, 'import-save'), isTrue);

    await tester.enterText(_key('import-title'), 'x' * 80);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(_key('import-title'));
    expect(field.controller!.text.length, journeyTitleMax);
    expect(_key('import-title-error'), findsNothing);
    expect(_off(tester, 'import-save'), isFalse);
    // The privacy note says only what is true.
    expect(
      find.textContaining('Only you can see this journey until you share it'),
      findsOneWidget,
    );
    // No couple type: it would need the couple skin and both names.
    expect(_key('import-type-couple'), findsNothing);
  });

  testWidgets('a failed photo is named, and retry sends only that one', (
    tester,
  ) async {
    final checkIns = FlakyCheckIns()
      // c.jpg: 15:00 on the 3rd in Ho Chi Minh City.
      ..failAt.add(DateTime.utc(2024, 2, 3, 8));
    await pumpSharing(
      tester,
      location: '/import',
      checkIns: checkIns,
      picker: FakeImportPicker(threePhotos()),
    );
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Trip');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(find.text('2 photos saved · 1 photo not saved'), findsOneWidget);
    // Not "Done." while a photo is left out.
    expect(find.text('Some photos are not saved.'), findsOneWidget);
    expect(find.text('Done.'), findsNothing);
    expect(find.text('No connection'), findsOneWidget);
    expect(checkIns.landed, hasLength(2));

    checkIns.failAt.clear();
    final before = checkIns.attempts;
    await _tap(tester, 'import-retry-failed');
    expect(checkIns.attempts, before + 1);
    expect(checkIns.landed, hasLength(3));
    expect(find.text('3/3 photos saved'), findsOneWidget);
    expect(_key('import-open'), findsOneWidget);
  });

  testWidgets('a kill mid-import resumes on reopening, with no new journey', (
    tester,
  ) async {
    final store = InMemoryImportJobStore();
    final job = buildImportJob(
      id: 'jobA',
      ownerId: 'u1',
      title: 'Hoi An',
      type: importTypes.first,
      layout: 'memory',
      continues: false,
      timezone: testTz,
      now: testNow,
      photos: [
        for (var i = 0; i < 3; i++)
          DraftPhoto(
            id: 'ph$i',
            path: 's$i.jpg',
            dedupeKey: 'k$i',
            order: i,
            date: LocalDate(2024, 2, 1 + i),
          ),
      ],
    );
    await store.create(job);
    await store.setPhase('jobA', ImportPhase.uploading);
    for (var i = 0; i < 3; i++) {
      await store.updatePhoto(
        'jobA',
        'ph$i',
        photoFile: 's$i.c',
        thumbFile: 's$i.t',
      );
    }
    await store.updatePhoto(
      'jobA',
      'ph0',
      state: ImportPhotoState.saved,
      clearFiles: true,
      clearSource: true,
    );
    final sharing = FakeSharingRepository();
    final checkIns = FlakyCheckIns();
    final picker = FakeImportPicker(threePhotos());
    final h = await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: checkIns,
      picker: picker,
      importStore: store,
    );
    // The launch resume finished the job on its own: the same journey, only
    // the photos that were not saved yet, nothing created twice.
    expect(checkIns.landed.keys, ['ph1', 'ph2']);
    expect(sharing.importedDraft, isNull);
    // Opening the flow now finds nothing left, so it starts fresh.
    expect(await store.get('jobA'), isNull);
    expect(picker.picks, 1);
    expect(h.location, '/import');
  });

  testWidgets('failures kept on exit come back on reopening', (tester) async {
    final store = InMemoryImportJobStore();
    await store.create(
      buildImportJob(
        id: 'jobC',
        ownerId: 'u1',
        title: 'Hoi An',
        type: importTypes.first,
        layout: 'memory',
        continues: false,
        timezone: testTz,
        now: testNow,
        photos: [
          for (var i = 0; i < 2; i++)
            DraftPhoto(
              id: 'ph$i',
              path: 's$i.jpg',
              dedupeKey: 'k$i',
              order: i,
              date: LocalDate(2024, 2, 1 + i),
            ),
        ],
      ),
    );
    await store.setPhase('jobC', ImportPhase.done);
    await store.updatePhoto('jobC', 'ph0', state: ImportPhotoState.saved);
    await store.updatePhoto(
      'jobC',
      'ph1',
      state: ImportPhotoState.failed,
      failure: ImportFailure.offline,
      photoFile: 'a',
      thumbFile: 'b',
    );
    final checkIns = FlakyCheckIns();
    final picker = FakeImportPicker(threePhotos());
    await pumpSharing(
      tester,
      location: '/import',
      checkIns: checkIns,
      picker: picker,
      importStore: store,
    );
    expect(picker.picks, 0);
    expect(find.text('1 photo saved · 1 photo not saved'), findsOneWidget);
    expect(find.text('No connection'), findsOneWidget);
    await _tap(tester, 'import-retry-failed');
    expect(checkIns.landed.keys, ['ph1']);
    expect(find.text('2/2 photos saved'), findsOneWidget);
  });

  testWidgets('a job killed before the journey exists creates it once', (
    tester,
  ) async {
    final store = InMemoryImportJobStore();
    await store.create(
      buildImportJob(
        id: 'jobB',
        ownerId: 'u1',
        title: 'Hoi An',
        type: importTypes.first,
        layout: 'memory',
        continues: false,
        timezone: testTz,
        now: testNow,
        photos: [
          DraftPhoto(
            id: 'ph0',
            path: 's0.jpg',
            dedupeKey: 'k0',
            order: 0,
            date: const LocalDate(2024, 2, 1),
          ),
        ],
      ),
    );
    await store.updatePhoto('jobB', 'ph0', photoFile: 'a', thumbFile: 'b');
    await store.setPhase('jobB', ImportPhase.creating);
    final sharing = FakeSharingRepository();
    final checkIns = FlakyCheckIns();
    await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: checkIns,
      importStore: store,
    );
    expect(sharing.importedDraft!.id, 'jobB');
    expect(sharing.calls.where((c) => c == 'imported'), hasLength(1));
    expect(checkIns.landed.keys, ['ph0']);
  });

  testWidgets('200 photos build lazily', (tester) async {
    await pumpSharing(
      tester,
      location: '/import',
      picker: FakeImportPicker([
        for (var i = 0; i < 200; i++)
          fakePhoto(
            'p$i.jpg',
            taken: DateTime(2024, 1, 1 + i % 28, 9, i % 60, i ~/ 60),
            size: 1000 + i,
          ),
      ]),
    );
    expect(find.text('200 of 200 selected'), findsOneWidget);
    final tiles = find.byType(ImportPhotoTile).evaluate().length;
    expect(tiles, greaterThan(0));
    expect(tiles, lessThan(60));
    await _tap(tester, 'import-next');
    final rows = find.byType(ImportTimelineTile).evaluate().length;
    expect(rows, greaterThan(0));
    expect(rows, lessThan(60));
  });

  group('entry points', () {
    final ended = testJourney(id: 'e1', status: JourneyStatus.ended);

    testWidgets('the Hub shelf tile opens the flow', (tester) async {
      final h = await pumpSharing(
        tester,
        location: '/journeys',
        journeys: FakeJourneyRepository(
          journeys: [ended],
          memberships: {ended.id: testMembership(ended)},
        ),
      );
      await _tap(tester, 'hub-segment-shelf');
      await _tap(tester, 'journeys-retell');
      expect(h.location, '/import');
      expect(_key('import-empty'), findsOneWidget);
    });

    testWidgets('the Hub menu opens the flow', (tester) async {
      final j = testJourney();
      final h = await pumpSharing(
        tester,
        location: '/journeys',
        journeys: FakeJourneyRepository(
          journeys: [j],
          memberships: {j.id: testMembership(j)},
        ),
      );
      await _tap(tester, 'journeys-new');
      await _tap(tester, 'journeys-menu-retell');
      expect(h.location, '/import');
    });

    testWidgets('the create wizard link opens the flow', (tester) async {
      final h = await pumpSharing(tester, location: '/journeys/new');
      await _tap(tester, 'create-import-link');
      expect(h.location, '/import');
    });

    testWidgets('the old /retell path redirects', (tester) async {
      final h = await pumpSharing(tester, location: '/retell');
      expect(h.location, '/import');
    });
  });

  testWidgets('a double tap on Save makes one job', (tester) async {
    final sharing = FakeSharingRepository();
    final store = InMemoryImportJobStore();
    await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: FlakyCheckIns(),
      picker: FakeImportPicker(threePhotos()),
      importStore: store,
    );
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Trip');
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('import-save'));
    await tester.pump();
    await tester.tap(_key('import-save'));
    await tester.tap(_key('import-save'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(sharing.calls.where((c) => c == 'imported'), hasLength(1));
    expect(store.jobs, hasLength(1));
  });

  testWidgets('edit details after a refused create reuses the journey id', (
    tester,
  ) async {
    final sharing = _FailOnceSharing(
      error: const OurneyException(OurneyErrorCode.invalid),
    );
    final store = InMemoryImportJobStore();
    final files = FakeImportFiles();
    final checkIns = FlakyCheckIns();
    await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      checkIns: checkIns,
      picker: FakeImportPicker([
        fakePhoto('b.jpg', taken: DateTime(2024, 2, 6, 9), size: 2),
        fakePhoto('a.jpg', name: 'IMG_20240203_090000.jpg'),
        fakePhoto('c.jpg', taken: DateTime(2024, 2, 3, 15), size: 3),
      ]),
      importStore: store,
      importFiles: files,
    );
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Hoi An');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(_key('import-create-failed'), findsOneWidget);
    expect(_key('import-maybe-landed'), findsNothing);
    final firstId = sharing.ids.single;

    await _tap(tester, 'import-edit-details');
    // Back on the details with what the person had typed and picked.
    expect(
      tester.widget<TextField>(_key('import-title')).controller!.text,
      'Hoi An',
    );
    expect(store.jobs, isEmpty);
    expect(
      files.deletedJobs,
      isNot(contains(firstId)),
      reason: 'the kept originals stay for the next Save',
    );
    // The restored photos are still recognised: picking them again adds none.
    await _tap(tester, 'import-back');
    expect(find.text('1 photo may have the wrong date'), findsOneWidget);
    expect(find.text('Date from file name'), findsOneWidget);
    await _tap(tester, 'import-back');
    await _tap(tester, 'import-pick');
    expect(find.text('3 duplicate photos were skipped'), findsOneWidget);
    // Let the toast leave: it sits over the Next button.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Hoi An 2');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    // The same id: if the first create reached the server it is deduplicated.
    expect(sharing.ids, [firstId, firstId]);
    expect(sharing.importedDraft!.title, 'Hoi An 2');
    expect(checkIns.landed, hasLength(3));
    expect(_key('import-open'), findsOneWidget);
  });

  testWidgets('after an offline create failure the details are not editable', (
    tester,
  ) async {
    final sharing = _FailOnceSharing();
    await pumpSharing(
      tester,
      location: '/import',
      sharing: sharing,
      picker: FakeImportPicker(threePhotos()),
    );
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Hoi An');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    // The journey may exist already: say so, offer Try again, not Edit.
    expect(_key('import-maybe-landed'), findsOneWidget);
    expect(_key('import-edit-details'), findsNothing);
    await _tap(tester, 'import-retry');
    expect(sharing.ids, hasLength(2));
    expect(sharing.ids.first, sharing.ids.last);
    expect(_key('import-open'), findsNothing); // photos fail on the fake
    expect(_key('import-done-write'), findsNothing);
  });

  testWidgets('a create that keeps failing can be discarded', (tester) async {
    final store = InMemoryImportJobStore();
    final h = await pumpSharing(
      tester,
      location: '/import',
      sharing: _FailOnceSharing(failures: 99),
      picker: FakeImportPicker(threePhotos()),
      importStore: store,
    );
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Hoi An');
    await tester.pumpAndSettle();
    await _tap(tester, 'import-save');
    expect(_key('import-create-failed'), findsOneWidget);
    await _tap(tester, 'import-abandon');
    // The sheet says what is lost; Keep going leaves everything as it is.
    expect(
      find.textContaining('may still appear in your list'),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep going'));
    await tester.pumpAndSettle();
    expect(store.jobs, hasLength(1));
    await _tap(tester, 'import-abandon');
    await _tap(tester, 'import-abandon-confirm');
    expect(store.jobs, isEmpty);
    expect(h.location, '/journeys');
  });

  testWidgets('a create that fails in the launch resume reaches the screen', (
    tester,
  ) async {
    final store = InMemoryImportJobStore();
    await _seedJob(store, 'jobD', phase: ImportPhase.creating);
    await pumpSharing(
      tester,
      location: '/import',
      sharing: _FailOnceSharing(failures: 99),
      importStore: store,
    );
    // The launch resume ran the job and failed; the screen shows that, it
    // does not wait for a result of its own.
    expect(_key('import-create-failed'), findsOneWidget);
    expect((await store.get('jobD'))!.createFailure, ImportFailure.offline);
  });

  testWidgets('pause stops saving and Continue finishes it', (tester) async {
    final store = InMemoryImportJobStore();
    final checkIns = FlakyCheckIns()
      ..gate = Completer<void>()
      ..gateAt = 2;
    await pumpSharing(
      tester,
      location: '/import',
      checkIns: checkIns,
      picker: FakeImportPicker(threePhotos()),
      importStore: store,
    );
    await _toDetails(tester);
    await tester.enterText(_key('import-title'), 'Trip');
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('import-save'));
    await tester.pump();
    await tester.tap(_key('import-save'));
    await tester.pumpAndSettle();
    expect(_key('import-pause-hint'), findsOneWidget);
    await _tap(tester, 'import-pause');
    checkIns.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Paused.'), findsOneWidget);
    expect(find.text('Done.'), findsNothing);
    expect(_key('import-resume'), findsOneWidget);
    expect(store.jobs.values.single.paused, isTrue);
    expect(checkIns.landed, hasLength(2));

    await _tap(tester, 'import-resume');
    expect(checkIns.landed, hasLength(3));
    expect(find.text('Done.'), findsOneWidget);
    expect(_key('import-open'), findsOneWidget);
  });

  testWidgets('a job left by another account is dropped, not shown', (
    tester,
  ) async {
    final store = InMemoryImportJobStore();
    await _seedJob(store, 'theirs', owner: 'someone-else');
    final checkIns = FlakyCheckIns();
    final picker = FakeImportPicker(threePhotos());
    await pumpSharing(
      tester,
      location: '/import',
      checkIns: checkIns,
      picker: picker,
      importStore: store,
    );
    expect(checkIns.landed, isEmpty);
    expect(await store.get('theirs'), isNull);
    expect(picker.picks, 1, reason: 'a fresh flow opens the picker');
  });

  testWidgets('local-only needs server', (tester) async {
    await pumpSharing(
      tester,
      location: '/import',
      config: const AppConfig.localOnly(),
    );
    expect(_key('needs-server'), findsOneWidget);
  });

  testWidgets(
    'paused job in local-only mode drops foreign jobs, shows Resume, and completes without Signed out (DE-05)',
    (tester) async {
      final store = InMemoryImportJobStore();
      await _seedJob(store, 'foreign-job', owner: 'u1');
      await _seedJob(store, 'local-job', owner: 'local');
      await store.setPaused('local-job', paused: true);
      final checkIns = SubmittingCheckInRepository();
      await pumpSharing(
        tester,
        location: '/import',
        config: const AppConfig.localOnly(),
        checkIns: checkIns,
        importStore: store,
      );
      expect(await store.get('foreign-job'), isNull);
      expect(find.text('Signed out.'), findsNothing);
      expect(find.text('Paused.'), findsOneWidget);
      expect(_key('import-resume'), findsOneWidget);

      await _tap(tester, 'import-resume');
      expect(find.text('Done.'), findsOneWidget);
      expect(_key('import-open'), findsOneWidget);
    },
  );

  testWidgets(
    'signed out during a job in backend mode offers Sign in CTA (DE-05)',
    (tester) async {
      final store = InMemoryImportJobStore();
      await _seedJob(store, 'job-1', owner: 'u1');
      await store.setPaused('job-1', paused: true);
      final h = await pumpSharing(
        tester,
        location: '/import',
        importStore: store,
        extraOverrides: [
          authStatusProvider.overrideWith((ref) => AuthStatus.signedIn),
          accountSessionResetProvider.overrideWith((ref) {}),
        ],
      );
      expect(find.text('Paused.'), findsOneWidget);
      await h.container.read(authRepositoryProvider).signOut();
      await tester.pumpAndSettle();
      expect(find.text('Signed out.'), findsOneWidget);
      expect(_key('import-sign-in'), findsOneWidget);
    },
  );

  for (final b in Brightness.values) {
    testWidgets('320dp 1.35x $b vi no overflow on every step', (tester) async {
      await pumpSharing(
        tester,
        location: '/import',
        locale: const Locale('vi'),
        size: const Size(320, 640),
        textScale: 1.35,
        brightness: b,
        picker: FakeImportPicker([
          fakePhoto('a.jpg', taken: DateTime(2026, 10, 10, 9), size: 1),
          fakePhoto('b.jpg', taken: DateTime(2026, 10, 12, 9), size: 2),
          fakePhoto('x.jpg', modified: DateTime(1970), size: 9),
        ]),
      );
      expect(tester.takeException(), isNull, reason: 'photos step');
      await _tap(tester, 'import-next');
      expect(tester.takeException(), isNull, reason: 'timeline step');
      // Dated by hand, then on to the details and the saving screen.
      for (
        var i = 0;
        i < 10 && _key('import-undated-all').evaluate().isEmpty;
        i++
      ) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(_key('import-undated-all'));
      await tester.pumpAndSettle();
      await tester.tap(_key('import-undated-all'));
      await tester.pumpAndSettle();
      await tester.tap(_key('import-apply-bulk-date'));
      await tester.pumpAndSettle();
      await _tap(tester, 'import-to-details');
      expect(tester.takeException(), isNull, reason: 'details step');
      for (var i = 0; i < 10 && _key('import-title').evaluate().isEmpty; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(_key('import-title'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('import-title'), 'Hội An ệ ữ ấ');
      await tester.pumpAndSettle();
      await _tap(tester, 'import-save');
      expect(tester.takeException(), isNull, reason: 'saving step');
    });
  }
}

/// A sharing repository whose first create fails (the answer is lost).
class _FailOnceSharing extends FakeSharingRepository {
  _FailOnceSharing({
    this.failures = 1,
    this.error = const OurneyException(OurneyErrorCode.offline),
  });

  final OurneyException error;

  /// How many creates fail before one works.
  int failures;
  final List<String> ids = [];

  @override
  Future<Journey> createImported(ImportedJourneyDraft draft) async {
    ids.add(draft.id);
    if (failures > 0) {
      failures--;
      throw error;
    }
    return super.createImported(draft);
  }
}

Future<void> _seedJob(
  InMemoryImportJobStore store,
  String id, {
  ImportPhase phase = ImportPhase.uploading,
  String owner = 'u1',
}) async {
  await store.create(
    buildImportJob(
      id: id,
      ownerId: owner,
      title: 'Hoi An',
      type: importTypes.first,
      layout: 'memory',
      continues: false,
      timezone: testTz,
      now: testNow,
      photos: [
        DraftPhoto(
          id: '$id-ph0',
          path: 's0.jpg',
          dedupeKey: 'k0',
          order: 0,
          date: const LocalDate(2024, 2, 1),
        ),
      ],
    ),
  );
  await store.updatePhoto(id, '$id-ph0', photoFile: 'a', thumbFile: 'b');
  await store.setPhase(id, phase);
}
