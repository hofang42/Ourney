import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../sharing/sharing_fakes.dart';
import 'import_fakes.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await _frames(tester);
}

/// Actual flow at the owner's requested width and font scale. PNG export is
/// opt-in so the regular suite only checks layout and interaction.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, files) in [
      (
        'BeVietnamPro',
        [
          'BeVietnamPro-Regular.ttf',
          'BeVietnamPro-Medium.ttf',
          'BeVietnamPro-SemiBold.ttf',
          'BeVietnamPro-Bold.ttf',
        ],
      ),
      ('BricolageGrotesque', ['BricolageGrotesque-Variable.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load('assets/fonts/$file'));
      }
      await loader.load();
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('retell dates visual ${brightness.name} 360 at 1.35', (
      t,
    ) async {
      final samples = Directory('assets/samples/reading_10_pages')
          .absolute
          .path;
      final photos = [
        fakePhoto('$samples/01.webp', taken: DateTime(2024, 2, 3), size: 1),
        fakePhoto(
          '$samples/02.webp',
          name: 'Screenshot_20240320-120000.png',
          modified: DateTime(2024, 3, 20),
          likelyScreenshot: true,
          size: 2,
        ),
        fakePhoto('$samples/03.webp', modified: DateTime(1980), size: 3),
      ];
      // Start file reads in the real async zone before widgets resolve them.
      // This avoids waiting on IO futures created by the fake test clock.
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        final context = t.element(find.byType(SizedBox));
        await Future.wait([
          for (final photo in photos)
            for (final width in [300, 360])
              precacheImage(
                ResizeImage(FileImage(File(photo.path)), width: width),
                context,
              ),
        ]).timeout(const Duration(seconds: 10));
      });
      await pumpSharing(
        t,
        location: '/import',
        locale: const Locale('vi'),
        size: const Size(360, 1000),
        textScale: 1.35,
        brightness: brightness,
        picker: FakeImportPicker(photos),
      );
      await _frames(t);
      expect(_key('import-thumb-broken'), findsNothing);

      Future<void> capture(String name) async {
        await _frames(t);
        expect(t.takeException(), isNull);
        if (const bool.fromEnvironment('RETELL_MOCKS')) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              Uri.file(
                'E:/Ourney/agy-work/tmp/retell-pr4/$name-${brightness.name}-360-1.35.png',
              ),
            ),
          );
        }
      }

      expect(_key('import-screenshot-chip'), findsOneWidget);
      final screenshotText = find.descendant(
        of: _key('import-screenshot-chip'),
        matching: find.byType(RichText),
      );
      expect(screenshotText, findsOneWidget);
      expect(
        t.renderObject<RenderParagraph>(screenshotText).didExceedMaxLines,
        isFalse,
      );

      await capture('step1-screenshot');
      await _tap(t, 'import-next');
      expect(_key('import-uncertain-notice'), findsOneWidget);
      expect(_key('import-range-stretch-last'), findsOneWidget);
      final rangeLabel = t
          .widget<Text>(
            find.descendant(
              of: _key('import-range-stretch-last'),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(rangeLabel.startsWith('·'), isFalse);
      await capture('step2-uncertain-range');
      await _tap(t, 'import-uncertain-ok');
      expect(_key('import-uncertain-notice'), findsNothing);
      await t.ensureVisible(_key('import-undated-remove'));
      await _frames(t);
      await capture('step2-undated-remove');
      await _tap(t, 'import-undated-remove');
      await _tap(t, 'import-row-1');
      expect(_key('import-cover-set'), findsOneWidget);
      await _tap(t, 'import-cover-set');
      expect(_key('import-cover-label'), findsOneWidget);
      await capture('caption-cover');
    }, timeout: const Timeout(Duration(seconds: 60)));
  }
}
