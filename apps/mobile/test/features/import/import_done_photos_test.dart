import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/features/checkin/photo_compressor.dart';
import 'package:ourney/features/import/data/import_files.dart';
import 'package:ourney/features/import/data/import_job.dart';
import 'package:ourney/features/import/data/import_providers.dart';
import 'package:ourney/features/import/ui/import_parts.dart';
import 'package:ourney/features/journeys/data/journeys_providers.dart';
import 'package:ourney/features/journeys/ui/journey_photo.dart';
import 'package:ourney_core/ourney_core.dart';

import '../sharing/sharing_fakes.dart';
import 'import_fakes.dart';

class _CopyCompressor implements PhotoCompressor {
  @override
  Future<CompressedPhoto> compress(String sourcePath) async {
    await File(sourcePath).copy('$sourcePath.photo');
    await File(sourcePath).copy('$sourcePath.thumb');
    return CompressedPhoto(
      photoFile: '$sourcePath.photo',
      thumbFile: '$sourcePath.thumb',
    );
  }
}

/// Models the repository contract: submit copies media into persistent storage
/// before publishing the check-in. The runner may then delete its working files.
class _SavedPhotos extends FakeCheckInRepository implements MediaStore {
  _SavedPhotos(this.dir);
  final Directory dir;
  final photos = <CheckIn>[];
  final workingFiles = <String>[];
  final changes = StreamController<void>.broadcast();

  @override
  Stream<List<CheckIn>> watchForJourney(
    String journeyId, {
    String? userId,
  }) async* {
    List<CheckIn> current() =>
        photos.where((c) => c.journeyId == journeyId).toList();
    yield current();
    await for (final _ in changes.stream) {
      yield current();
    }
  }

  @override
  Future<CheckIn> submit(CheckInDraft draft) async {
    workingFiles.addAll([draft.photoFile, draft.thumbFile]);
    final photo = '${dir.path}/${draft.id}.photo';
    final thumb = '${dir.path}/${draft.id}.thumb';
    await File(draft.photoFile).copy(photo);
    await File(draft.thumbFile).copy(thumb);
    final c = CheckIn(
      id: draft.id!,
      journeyId: draft.journeyId,
      userId: 'u1',
      localDate: const LocalDate(2024, 2, 3),
      capturedAt: draft.capturedAt,
      caption: draft.caption,
      photoPath: photo,
      thumbPath: thumb,
      uploaded: true,
    );
    photos.add(c);
    changes.add(null);
    return c;
  }

  @override
  Future<String> localFileFor(String storagePath) async => storagePath;
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(ready(), isTrue, reason: 'bounded wait for import/image IO');
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.pump(const Duration(milliseconds: 200));
  await tester.ensureVisible(_key(key));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(_key(key));
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  for (final partial in [false, true]) {
    testWidgets('saved media survives discard (partial: $partial)', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('retell_done');
      final source = '${dir.path}/picked.webp';
      final media = Directory('${dir.path}/media')..createSync();
      final repo = _SavedPhotos(media);
      addTearDown(() async {
        await repo.changes.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      await tester.runAsync(
        () => File('assets/samples/workout_30/01.webp').copy(source),
      );
      const caption = 'Morning by the river';
      final third = '${dir.path}/third.webp';
      if (partial) {
        await tester.runAsync(
          () => File('assets/samples/weight_loss/02.webp').copy(third),
        );
      }
      final picker = FakeImportPicker([
        fakePhoto(source, taken: DateTime(2024, 2, 3, 9)),
        if (partial) ...[
          fakePhoto(
            '${dir.path}/missing.webp',
            taken: DateTime(2024, 2, 4, 10),
          ),
          fakePhoto(third, taken: DateTime(2024, 2, 5)),
        ],
      ]);
      final store = InMemoryImportJobStore();
      final h = await pumpSharing(
        tester,
        location: '/import',
        brightness: partial ? Brightness.dark : Brightness.light,
        checkIns: repo,
        mediaStore: repo,
        compressor: _CopyCompressor(),
        draftFiles: LocalDraftFiles(rootsOf: () async => [dir.path]),
        importStore: store,
        importFiles: LocalImportFiles(
          rootOf: () async => Directory('${dir.path}/jobs'),
          tempOf: () async => dir,
        ),
        picker: picker,
        extraOverrides: [
          journeyByIdProvider.overrideWith(
            (ref, id) => Stream.value(
              Journey(
                id: id,
                ownerId: 'u1',
                kind: JourneyKind.solo,
                templateId: TemplateId.travel,
                title: 'Old photos',
                emoji: '',
                startDate: const LocalDate(2024, 2, 3),
                durationDays: 1,
                timezone: testTz,
                visibility: JourneyVisibility.private,
                status: JourneyStatus.ended,
              ),
            ),
          ),
        ],
      );
      await _until(tester, () => _key('import-photo-0').evaluate().isNotEmpty);
      await _tap(tester, 'import-next');
      if (partial) {
        await _tap(tester, 'import-row-1');
        await tester.enterText(_key('import-caption-field'), caption);
        await _tap(tester, 'import-caption-done');
      }
      await _tap(tester, 'import-to-details');
      await tester.enterText(_key('import-title'), 'Old photos');
      await _tap(tester, 'import-save');
      await _until(tester, () => _key('import-open').evaluate().isNotEmpty);
      expect(
        find.textContaining(partial ? '2 photos saved' : '1 photo saved'),
        findsOneWidget,
      );
      final job = store.jobs.values.single;
      final saved = job.photos.firstWhere(
        (p) => p.state == ImportPhotoState.saved,
      );
      expect(saved.sourcePath, isNull);
      expect(saved.photoFile, isNull);
      expect(saved.thumbFile, isNull);
      await _until(
        tester,
        () => repo.workingFiles.every((p) => !File(p).existsSync()),
      );
      expect(
        File(source).existsSync(),
        isFalse,
      ); // picker copy was moved, then discarded
      expect(File(repo.photos.first.thumbPath).existsSync(), isTrue);

      Future<void> expectRealPhoto() async {
        final row = find.byKey(ValueKey('import-job-photo-${saved.id}'));
        expect(
          find.descendant(of: row, matching: find.byType(JourneyPhoto)),
          findsOneWidget,
        );
        await _until(
          tester,
          () => tester
              .widgetList<RawImage>(
                find.descendant(of: row, matching: find.byType(RawImage)),
              )
              .any((image) => image.image != null),
        );
      }

      await expectRealPhoto();
      // A cold image cache and a new flow must also work: no decoded picker
      // image or in-memory draft path can hide deletion bugs.
      if (partial) {
        final failed = job.photos.singleWhere((p) => p.needsReplacement);
        final replace = 'import-replace-${failed.id}';
        expect(_key('import-retry-failed'), findsNothing);
        expect(
          find.bySemanticsLabel(
            RegExp(
              r'Photo 2.*The file cannot be read any more.*Choose another photo',
            ),
          ),
          findsOneWidget,
        );
        picker.photos = [];
        await _tap(tester, replace);
        expect(store.jobs[job.id]!.failed, 1);
        expect(repo.photos, hasLength(2));
        final replacement = '${dir.path}/replacement.webp';
        Future<void> choose() async {
          await tester.runAsync(
            () => File('assets/samples/travel_dalat/02.webp').copy(replacement),
          );
          picker.photos = [fakePhoto(replacement, taken: DateTime(2020))];
          await _tap(tester, replace);
          await _until(
            tester,
            () => _key('import-replace-confirm').evaluate().isNotEmpty,
          );
          expect(find.text('Photo 2 · Feb 4, 2024'), findsOneWidget);
          expect(find.text(caption), findsOneWidget);
          await _until(
            tester,
            () => tester
                .widgetList<RawImage>(find.byType(RawImage))
                .any((image) => image.image != null),
          );
        }

        await choose();
        await _tap(tester, 'import-replace-cancel');
        await _until(tester, () => !File(replacement).existsSync());
        expect(store.jobs[job.id]!.photos[1].sourcePath, failed.sourcePath);
        await h.go(tester, '/journeys');
        PaintingBinding.instance.imageCache
          ..clear()
          ..clearLiveImages();
        await h.go(tester, '/import');
        await _until(
          tester,
          () => find.byType(ImportJobPhotoRow).evaluate().isNotEmpty,
        );
        await expectRealPhoto();
        await choose();
        await _tap(tester, 'import-replace-confirm');
        await _until(
          tester,
          () => find.text('3/3 photos saved').evaluate().isNotEmpty,
        );
        expect(repo.photos.map((c) => c.id), [
          job.photos.first.id,
          job.photos.last.id,
          failed.id,
        ]);
        expect(repo.photos.last.caption, caption);
        expect(
          repo.photos.last.capturedAt,
          DateTime.utc(2024, 2, 4, 3, 0, 0, 1),
        );
        expect(
          File(repo.photos.last.photoPath).readAsBytesSync(),
          File('assets/samples/travel_dalat/02.webp').readAsBytesSync(),
        );
        expect(picker.replacementPicks, 3);
        expect(picker.picks, 1);
        expect(store.jobs[job.id]!.photos[1].caption, caption);
        expect(store.jobs[job.id]!.photos[1].date, failed.date);
      } else {
        expect(find.text('Done.'), findsOneWidget);
      }

      // The exact renderer used by the journey resolves the same persisted media.
      expect(
        h.container.read(importJobRunnerProvider).isRunning(job.id),
        isFalse,
      );
      await _tap(tester, 'import-open');
      await _until(tester, () => h.location == '/journey/${job.id}');
      expect(h.location, '/journey/${job.id}');
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      await _until(
        tester,
        () => tester
            .widgetList<RawImage>(
              find.descendant(
                of: find.byType(JourneyPhoto),
                matching: find.byType(RawImage),
              ),
            )
            .any((image) => image.image != null),
      );
      expect(find.byType(JourneyPhoto), findsWidgets);
      expect(tester.takeException(), isNull);
    }, timeout: const Timeout(Duration(seconds: 30)));
  }
}
