import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/data/media_store.dart';
import 'package:ourney/features/share_card/data/share_card_exporter.dart';
import 'package:ourney/features/share_card/data/share_card_providers.dart';
import 'package:ourney/features/share_card/ui/share_card.dart';
import 'package:ourney/features/share_card/ui/share_skin_chrome.dart';
import 'package:ourney/ui/ui.dart';
import 'package:ourney_core/ourney_core.dart';

import '../../data/data_test_helpers.dart' show FakeRemoteApi;
import 'share_card_fakes.dart';

Finder key(String name) => find.byKey(ValueKey('share-card-$name'));

Future<void> tap(WidgetTester tester, String name) async {
  final target = key(name);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

// File I/O and the engine codec finish on the real event loop.
Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue);
}

class _Media implements MediaStore {
  _Media(this.resolve);
  final Future<String> Function(String) resolve;
  @override
  Future<String> localFileFor(String path) => resolve(path);
}

void main() {
  testWidgets(
    'quiet direct actions wait for the selected day or explicit illustration',
    (tester) async {
      final journey = weightLossJourney();
      final days = streakCheckIns(journey.id, lastDay: 11);
      final pending = Completer<String>();
      final h = await pumpShare(
        tester,
        journey: journey,
        checkIns: days,
        locale: const Locale('en'),
        mediaStore: _Media((path) async {
          if (path == days.last.photoPath) return pending.future;
          throw StateError('offline');
        }),
      );
      final material = MaterialLocalizations.of(tester.element(key('screen')));
      final date = material.formatMediumDate(DateTime(2026, 10, 11));
      expect(
        find.text('Loading the original photo from $date…'),
        findsOneWidget,
      );
      expect(tester.widget<UiButton>(key('save')).onPressed, isNull);
      expect(tester.widget<ShareActionButton>(key('share')).onPressed, isNull);
      await tap(tester, 'format-4:5');
      await tap(tester, 'switch-photo');
      await tap(tester, 'photo-${days.first.id}');
      final otherDate = material.formatMediumDate(DateTime(2026, 10, 10));
      expect(
        find.text('Could not open the original photo from $otherDate.'),
        findsOneWidget,
      );
      pending.completeError(StateError('late result for a different day'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareCard), findsNothing);
      expect(h.exporter.exports, isEmpty);
      expect(h.saver.saved, isEmpty);
      expect(h.sharer.shared, isEmpty);
      await tap(tester, 'use-illustration');
      final card = tester.widget<ShareCard>(find.byType(ShareCard));
      expect(card.original, isNull);
      expect(card.gallery, isEmpty);
      expect(card.blur, isTrue);
      expect(key('preview-feed'), findsOneWidget);
      await tap(tester, 'save');
      await tap(tester, 'share');
      expect(h.saver.saved.single.path, endsWith('feed.png'));
      expect(h.sharer.shared.single.path, endsWith('feed.png'));
      await tap(tester, 'photo-${days.first.id}');
      expect(tester.widget<UiButton>(key('save')).onPressed, isNull);
    },
  );

  testWidgets(
    'an open export sheet closes when its original stops being ready',
    (tester) async {
      final journey = testJourney();
      final day = testCheckIn(journey.id, journey.startDate);
      final ShareCardPhotoSource source = (
        storagePath: day.photoPath,
        localFile: null,
      );
      var available = true;
      final h = await pumpShare(
        tester,
        journey: journey,
        checkIns: [day],
        overrides: [
          shareCardPhotoFileProvider(source).overrideWith((ref) async {
            if (!available) throw StateError('offline');
            return '/fixture';
          }),
        ],
      );
      for (final action in ['share', 'save']) {
        await tap(tester, 'share');
        expect(key('sheet-$action'), findsOneWidget);
        available = false;
        h.container.invalidate(shareCardPhotoFileProvider(source));
        await tester.pumpAndSettle();
        expect(key('sheet-title'), findsNothing);
        expect(key('original-retry'), findsOneWidget);
        expect(
          tester.widget<ShareActionButton>(key('share')).onPressed,
          isNull,
        );
        available = true;
        await tap(tester, 'original-retry');
      }
      expect(h.exporter.exports, isEmpty);
      expect(h.saver.saved, isEmpty);
      expect(h.sharer.shared, isEmpty);
    },
  );

  testWidgets(
    'retry decodes the repaired original and saves its pixels in the chosen format',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('ourney-original-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final j = testJourney();
      final c = testCheckIn(j.id, j.startDate);
      final files = MediaFiles(dir);
      final original = files.fileFor(c.photoPath);
      original.parent.createSync(recursive: true);
      original.writeAsBytesSync([0, 1, 2]);
      final thumb = files.fileFor(c.thumbPath);
      final remote = FakeRemoteApi();
      Future<void> writeColor(File file, Color color) async {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawColor(color, BlendMode.src);
        final picture = recorder.endRecording();
        final frame = await picture.toImage(8, 8);
        final png = await frame.toByteData(format: ui.ImageByteFormat.png);
        file.writeAsBytesSync(png!.buffer.asUint8List());
        frame.dispose();
        picture.dispose();
      }

      await tester.runAsync(() => writeColor(thumb, const Color(0xffff0000)));
      final h = await pumpShare(
        tester,
        journey: j,
        checkIns: [c],
        mediaStore: CachedMediaStore(files, remote: remote),
        fileExporter: ShareCardExporter(tempDirectory: () async => dir),
      );
      await waitFor(tester, () => key('original-retry').evaluate().isNotEmpty);
      expect(tester.widget<ShareActionButton>(key('share')).onPressed, isNull);
      expect(find.byType(ShareCard), findsNothing);
      expect(key('switch-photo'), findsNothing);
      await tap(tester, 'format-4:5');
      await tap(tester, 'blur');
      // The broken local file stays in place until a server copy is available.
      expect(original.readAsBytesSync(), [0, 1, 2]);
      final repaired = File('${dir.path}/remote.png');
      await tester.runAsync(
        () => writeColor(repaired, const Color(0xff00ff00)),
      );
      remote.storageObjects[c.photoPath] = repaired.readAsBytesSync();
      await tap(tester, 'original-retry');
      await waitFor(tester, () => key('photo').evaluate().isNotEmpty);
      expect(original.readAsBytesSync(), repaired.readAsBytesSync());
      expect(key('photo-blurred'), findsOneWidget);
      await tap(tester, 'share');
      await tap(tester, 'sheet-save');
      await waitFor(tester, () => h.saver.saved.isNotEmpty);
      final saved = h.saver.saved.single;
      expect(saved.mimeType, 'image/png');
      expect(saved.path, endsWith('feed.png'));
      await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          File(saved.path).readAsBytesSync(),
        );
        final image = (await codec.getNextFrame()).image;
        expect((image.width, image.height), (1080, 1350));
        // The middle of the workout poster is clear of the HUD and wordmark.
        final rgba = await image.toByteData();
        final offset =
            4 * ((image.height ~/ 2) * image.width + image.width ~/ 2);
        expect(rgba!.getUint32(offset), 0x00ff00ff);
        image.dispose();
        codec.dispose();
      });
    },
  );
}
