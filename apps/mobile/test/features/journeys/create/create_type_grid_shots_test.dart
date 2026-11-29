// Set OURNEY_SHOTS_DIR to render the create picker into PNG files.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ourney/app/app_routes.dart';

import '../journeys_fakes.dart';

final _shotsDir = Platform.environment['OURNEY_SHOTS_DIR']?.trim();

Future<void> _loadFonts() async {
  const families = {
    'BeVietnamPro': [
      'BeVietnamPro-Regular.ttf',
      'BeVietnamPro-Medium.ttf',
      'BeVietnamPro-SemiBold.ttf',
      'BeVietnamPro-Bold.ttf',
    ],
    'BricolageGrotesque': ['BricolageGrotesque-Variable.ttf'],
    'SpaceGrotesk': ['SpaceGrotesk-Variable.ttf'],
    'SpaceMono': ['SpaceMono-Regular.ttf', 'SpaceMono-Bold.ttf'],
  };
  for (final MapEntry(key: family, value: files) in families.entries) {
    final loader = FontLoader(family);
    for (final name in files) {
      final bytes = File('assets/fonts/$name').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final dir = Directory(_shotsDir!)..createSync(recursive: true);
    File('${dir.path}/flutter-picker-$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settlePhotos(WidgetTester tester) async {
  // Asset decoding uses the real event loop. Pump between waits so image
  // stream callbacks can also finish in the test's fake clock zone.
  for (var frame = 0; frame < 4; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  final dir = _shotsDir;
  final enabled = dir != null && dir.isNotEmpty;
  if (enabled) setUpAll(_loadFonts);

  for (final size in const [Size(390, 844), Size(360, 780)]) {
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 1.35]) {
        final variant = '${size.width.toInt()}-${brightness.name}-x$scale';
        testWidgets('picker $variant', skip: !enabled, (tester) async {
          tester.platformDispatcher
            ..platformBrightnessTestValue = brightness
            ..textScaleFactorTestValue = scale;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await pumpJourneys(tester, location: AppRoutes.journeyNew);
          await _settlePhotos(tester);
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          await _save(tester, variant);

          if (size.width == 390 && scale == 1.0) {
            // Expand the viewport long enough to tap the last row. Capture it
            // from the top at the same normal viewport as the default state.
            tester.view.physicalSize = const Size(390, 1200);
            await tester.pumpAndSettle();
            await _save(tester, '$variant-full');
            await tester.tap(find.byKey(const ValueKey('template-couple')));
            await tester.pumpAndSettle();
            tester.view.physicalSize = size;
            await tester.pumpAndSettle();
            expect(find.text('Chọn Cặp đôi'), findsOneWidget);
            await _save(tester, '$variant-couple');
          }
        });
      }
    }
  }
}
